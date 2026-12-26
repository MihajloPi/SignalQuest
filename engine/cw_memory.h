// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Remembers the last seconds of received Morse code. The decoder needs some
// characters to learn the pitch, the speed and the level of a station. After
// that, the remembered sound is decoded again to get the lost beginning.
#ifndef FLDIGI_HEADLESS_CW_MEMORY_H_
#define FLDIGI_HEADLESS_CW_MEMORY_H_

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstring>
#include <deque>

#include "dsp/kernels.h"

class CwMemory {
 public:
  static const int kSeconds = 10;

  /// Forgets everything, because the sound does not go on from here.
  void Reset() {
    end_ = block_ = good_ = steady_at_ = 0;
    steady_ = 0;
    ForgetText();
  }

  /// The text so far belongs to another station; the sound may not.
  void ForgetText() {
    chars_.clear();
    last_.clear();
    LearnAgain();
  }

  /// Something has changed, so the last text may be wrong.
  void LearnAgain() {
    unsteady_ = kUnsteady;
    due_ = false;
  }

  void AddSamples(const double *samples, size_t size, int rate) {
    if (size_t(rate * kSeconds) != ring_.size()) {
      ring_.assign(rate * kSeconds, 0);
      rate_ = rate;
      Reset();
    }
    block_ = end_;
    for (size_t done = 0; done < size;) {
      const size_t at = end_ % ring_.size();
      const size_t n = std::min(size - done, ring_.size() - at);
      std::copy_n(samples + done, n, ring_.begin() + at);
      done += n;
      end_ += n;
    }
  }

  /// Takes a byte of received text and the speed the decoder follows.
  void AddText(unsigned char c, bool plain, double wpm) {
    Remember(c, plain);
    while (!chars_.empty() && chars_.front().at < Oldest()) chars_.pop_front();
    if (!plain || Continues(c) || c == ' ') return;
    last_.push_back({wpm, Score(c, plain)});
    if (last_.size() > kWindow) last_.pop_front();
    if (!Steady()) {
      unsteady_++;
    } else {
      // A long pause ends a message. What was received well before it stays.
      if (block_ - steady_at_ >
          rate_ * std::max(2.5, 30 / std::max(1.0, wpm))) {
        if (steady_ >= kGood) good_ = steady_at_;
        steady_ = 0;
      }
      steady_++;
      steady_at_ = block_;
      if (unsteady_ >= kUnsteady) due_ = true;
      unsteady_ = 0;
    }
  }

  /// Whether the decoder has just learned the speed. True only once.
  bool TakeDue() {
    const bool due = due_;
    due_ = false;
    return due;
  }

  /// Calls decode(samples, size) with the remembered sound in blocks. Meanwhile
  /// AddAgain() takes the text. Returns how many of the last characters it
  /// should replace, or -1 to keep them because they look better.
  template <typename Decode>
  int Replay(size_t block, Decode decode) {
    const uint64_t end = end_;
    uint64_t from = Oldest();
    while (good_ > 0 && !chars_.empty() && chars_.front().at <= good_)
      chars_.pop_front();
    from = std::max(from, good_);
    // Begin between two words or characters, if there was text before.
    if (from > 0 && from != good_ && !chars_.empty() &&
        chars_.front().at < from + 2 * rate_) {
      from = chars_.front().at;
      chars_.pop_front();
    }
    while (from > 0 && !chars_.empty() && chars_.front().c == ' ') {
      from = chars_.front().at;
      chars_.pop_front();
    }
    std::deque<Char> old;
    old.swap(chars_);
    dsp::Buffer part(block);
    for (uint64_t at = from; at < end;) {
      const size_t n = std::min<uint64_t>(block, end - at);
      for (size_t i = 0; i < n; i++) part[i] = ring_[(at + i) % ring_.size()];
      block_ = at;
      decode(part.data(), n);
      at += n;
    }
    // The decoder goes on where the new text ends, so prefer that.
    if (Score(chars_) >= Score(old)) return old.size();
    chars_.swap(old);
    return -1;
  }

  void AddAgain(unsigned char c, bool plain) { Remember(c, plain); }

 private:
  static const int kUnsteady = 3;   // characters
  static const int kGood = 8;       // steady characters
  static const size_t kWindow = 5;  // characters

  struct Char {
    uint64_t at;  // the block that completed it
    unsigned char c;
    bool plain;
  };
  struct Speed {
    double wpm;
    int score;
  };

  static bool Continues(unsigned char c) {
    return (c & 0xC0) == 0x80;
  }  // UTF-8

  void Remember(unsigned char c, bool plain) {
    if (!Continues(c) && c >= 32) chars_.push_back({block_, c, plain});
  }

  /// How much text looks like a message.
  static int Score(const std::deque<Char> &text) {
    int score = 0;
    for (const Char &c : text) score += Score(c.c, c.plain);
    return score;
  }
  static int Score(unsigned char c, bool plain) {
    if (!plain) return 0;
    if (c == '*' || c == '_') return -1;
    // Noise becomes short characters.
    return isalnum(c) && !strchr("ETIANMetianm", c) ? 1 : 0;
  }

  // Less strict than CwSpeed: a mistake only costs some work, because worse
  // text is not taken.
  bool Steady() const {
    if (last_.size() < kWindow) return false;
    double low = 1e9, high = 0;
    int score = 0;
    for (const Speed &s : last_) {
      low = std::min(low, s.wpm);
      high = std::max(high, s.wpm);
      score += s.score;
    }
    return high - low <= std::max(2.0, 0.15 * high) && score >= 2;
  }

  uint64_t Oldest() const {
    return end_ > ring_.size() ? end_ - ring_.size() : 0;
  }

  dsp::Buffer ring_;
  int rate_ = 1;
  uint64_t end_ = 0, block_ = 0;  // in samples
  uint64_t good_ = 0;             // the end of text that must stay
  uint64_t steady_at_ = 0;        // the last steady character
  std::deque<Char> chars_;
  std::deque<Speed> last_;
  int unsteady_ = kUnsteady, steady_ = 0;
  bool due_ = false;
};

#endif  // FLDIGI_HEADLESS_CW_MEMORY_H_
