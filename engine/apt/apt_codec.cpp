// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "apt/apt_codec.h"

#include <algorithm>
#include <cmath>
#include <utility>

namespace apt {
namespace {

constexpr double kSamplesPerWord = kSampleRate / kWordsPerSecond;
constexpr double kSamplesPerLine = kLineWords * kSamplesPerWord;

// The parts of a line, the same for both channels.
constexpr int kChannelWords = kLineWords / 2;
constexpr int kSyncWords = 39;
constexpr int kSpaceWords = 47;
constexpr int kVideoStart = kSyncWords + kSpaceWords;
constexpr int kTelemetryStart = kVideoStart + kChannelWidth;
constexpr int kChromaWidth = kChannelWidth / 2;

constexpr uint8_t kSyncLow = 11;
constexpr uint8_t kSyncHigh = 244;
constexpr uint8_t kColorSpace = 128;

// Leaves room for the overshoot at sharp edges.
constexpr double kAmplitude = 0.7;
constexpr int kInterpolationWords = 8;  // on each side

// The filter for SSB radios lets the lower sideband and a little of the upper
// one through, so that the carrier passes unchanged.
constexpr int kSsbTaps = 301;
constexpr double kSsbCutoffHz = 2540;
// Both carriers repeat after this many samples.
constexpr int kCarrierPeriod = 441;

constexpr float kSearchSmoothing = 0.25;
constexpr float kFoundMatch = 0.45;
constexpr float kGoodMatch = 0.3;
constexpr int kLinesToBegin = 4;
constexpr int kMaxMissedLines = 10;

// Seven cycles of 1040 Hz for channel A, seven pulses of 832 Hz for channel B.
bool IsSyncHigh(int word, bool channel_b) {
  return channel_b ? word >= 4 && (word - 4) % 5 < 3
                   : word >= 4 && word < 32 && (word - 4) % 4 < 2;
}

uint8_t Clamp(double value) {
  return static_cast<uint8_t>(std::min(255.0, std::max(0.0, value + 0.5)));
}

double Luma(const uint8_t* rgb) {
  return 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2];
}

double Sinc(double x) {
  return std::abs(x) < 1e-9 ? 1 : std::sin(M_PI * x) / (M_PI * x);
}

// The calibration steps that the satellites send, each for eight lines. The
// last ones stand for temperatures and the number of the channel.
uint8_t Telemetry(int line, bool channel_b) {
  constexpr uint8_t kWedges[] = {31, 63,  95,  127, 159, 191, 223, 255,
                                 0,  105, 105, 105, 105, 120, 150};
  const int wedge = line / 8 % 16;
  if (wedge < 15) return kWedges[wedge];
  return channel_b ? 127 : 31;
}

/// The mean of the space after the sync pulses, without its edges.
float SpaceLevel(const std::vector<float>& words, bool channel_b) {
  constexpr int kEdge = 8;
  const int first = (channel_b ? kChannelWords : 0) + kSyncWords;
  float sum = 0;
  for (int i = kEdge; i < kSpaceWords - kEdge; ++i) sum += words[first + i];
  return sum / (kSpaceWords - 2 * kEdge);
}

}  // namespace

void Transmitter::Start(std::vector<uint8_t> rgb, bool color, bool ssb) {
  rgb_ = std::move(rgb);
  color_ = color;
  rows_ = static_cast<int>(rgb_.size() / (3 * kChannelWidth));
  words_.assign(3 * kLineWords, 0);
  first_line_ = -1;
  for (int i = 0; i < 3; ++i) MakeLine(i - 1, &words_[i * kLineWords]);
  sample_ = 0;
  sample_count_ =
      std::llround((kLeadLines + rows_ + kTailLines) * kSamplesPerLine);
  taps_.clear();
  if (!ssb) return;
  double sum = 0;
  for (int i = 0; i < kSsbTaps; ++i) {
    const double x = i - (kSsbTaps - 1) / 2;
    const double window = 0.54 + 0.46 * std::cos(2 * M_PI * x / (kSsbTaps - 1));
    taps_.push_back(Sinc(2 * kSsbCutoffHz / kSampleRate * x) * window);
    sum += taps_.back();
  }
  for (float& tap : taps_) tap /= sum;
  past_.assign(kSsbTaps - 1, 0);
  sample_count_ += (kSsbTaps - 1) / 2;  // the delay of the filter
}

void Transmitter::MakeLine(int line, uint8_t* words) const {
  if (line < 0 || line >= kLeadLines + rows_ + kTailLines) {
    std::fill(words, words + kLineWords, 0);
    return;
  }
  const int row = line - kLeadLines;
  const uint8_t* pixels =
      row < 0 || row >= rows_ ? nullptr : &rgb_[3 * kChannelWidth * row];
  // Two black and two white lines mark each minute.
  const int minute = line % 120;
  for (const bool channel_b : {false, true}) {
    uint8_t* part = words + (channel_b ? kChannelWords : 0);
    for (int i = 0; i < kSyncWords; ++i) {
      part[i] = IsSyncHigh(i, channel_b) ? kSyncHigh : kSyncLow;
    }
    uint8_t space = channel_b ? 255 : 0;
    if (line >= 120 && minute < 4) space = minute < 2 ? 0 : 255;
    if (channel_b && color_) space = kColorSpace;
    std::fill(part + kSyncWords, part + kVideoStart, space);

    uint8_t* video = part + kVideoStart;
    if (channel_b && color_) {
      video[kChannelWidth - 1] = kColorSpace;
      for (int x = 0; x < kChromaWidth; ++x) {
        double cb = 0;
        double cr = 0;
        if (pixels != nullptr) {
          for (const uint8_t* p : {pixels + 6 * x, pixels + 6 * x + 3}) {
            const double luma = Luma(p);
            cb += 0.5 * 0.564 * (p[2] - luma);
            cr += 0.5 * 0.713 * (p[0] - luma);
          }
        }
        video[x] = Clamp(128 + cb);
        video[x + kChromaWidth] = Clamp(128 + cr);
      }
    } else {
      for (int x = 0; x < kChannelWidth; ++x) {
        video[x] = pixels == nullptr ? 0 : Clamp(Luma(pixels + 3 * x));
      }
    }
    std::fill(part + kTelemetryStart, part + kChannelWords,
              Telemetry(line, channel_b));
  }
}

int Transmitter::Read(double* samples, int count) {
  count = static_cast<int>(std::min<int64_t>(count, sample_count_ - sample_));
  const double carrier = taps_.empty() ? kCarrierHz : kSsbCarrierHz;
  for (int i = 0; i < count; ++i, ++sample_) {
    // The middle of a word is where its value is exact.
    const double word = sample_ / kSamplesPerWord - 0.5;
    const int line = static_cast<int>(std::floor(word / kLineWords));
    while (first_line_ + 1 < line) {
      std::copy(words_.begin() + kLineWords, words_.end(), words_.begin());
      ++first_line_;
      MakeLine(first_line_ + 2, &words_[2 * kLineWords]);
    }
    const double position =
        word - static_cast<double>(first_line_) * kLineWords;
    const int nearest = static_cast<int>(std::floor(position));
    double level = 0;
    for (int k = nearest - kInterpolationWords + 1;
         k <= nearest + kInterpolationWords; ++k) {
      if (k < 0 || k >= static_cast<int>(words_.size())) continue;
      const double x = position - k;
      const double window = std::cos(M_PI * x / (2 * kInterpolationWords));
      level += words_[k] * Sinc(x) * window * window;
    }
    samples[i] =
        kAmplitude * level / 255 *
        std::sin(2 * M_PI * carrier / kSampleRate * (sample_ % kCarrierPeriod));
  }
  if (taps_.empty()) return count;
  past_.insert(past_.end(), samples, samples + count);
  for (int i = 0; i < count; ++i) {
    samples[i] = dsp::DotProduct(&past_[i], taps_.data(), kSsbTaps);
  }
  past_.erase(past_.begin(), past_.begin() + count);
  return count;
}

double Transmitter::progress() const {
  return sample_count_ == 0 ? 0 : static_cast<double>(sample_) / sample_count_;
}

double Transmitter::scan() const {
  const double line = sample_ / kSamplesPerLine - kLeadLines;
  return line < 0 || rows_ == 0 ? -1 : std::min(1.0, line / rows_);
}

Receiver::Receiver(Sink* sink) : sink_(sink) { Reset(); }

void Receiver::Reset() {
  if (begun_) End();
  demodulator_.Reset();
  level_.clear();
  level_start_ = 0;
  search_ = 2;
  matches_.assign(static_cast<size_t>(kSamplesPerLine) + 8, 0);
  best_match_ = 0;
  locked_ = false;
  waiting_.clear();
  quality_ = 0;
}

void Receiver::Process(const double* samples, int count) {
  demodulator_.Process(samples, count, &level_);
  if (!locked_) Search();
  while (locked_ && level_start_ + static_cast<int64_t>(level_.size()) >
                        line_start_ + line_samples_ * 1.02) {
    FollowLine();
  }
  // Before the current line only what the search and interpolation need.
  const int64_t needed =
      static_cast<int64_t>(locked_ ? line_start_ : search_ - kSamplesPerLine) -
      16;
  if (needed - level_start_ > 2048) {
    level_.erase(level_.begin(), level_.begin() + (needed - level_start_));
    level_start_ = needed;
  }
}

float Receiver::At(double position) const {
  const double index = position - level_start_;
  const int64_t i = static_cast<int64_t>(std::floor(index));
  if (i < 1 || i + 2 >= static_cast<int64_t>(level_.size())) return 0;
  // A cubic curve through four samples.
  const float x = index - i;
  const float a = level_[i - 1];
  const float b = level_[i];
  const float c = level_[i + 1];
  const float d = level_[i + 2];
  return b + 0.5f * x *
                 (c - a +
                  x * (2 * a - 5 * b + 4 * c - d + x * (3 * (b - c) + d - a)));
}

float Receiver::MatchSync(double position, bool channel_b) const {
  float words[kSyncWords];
  float mean = 0;
  for (int i = 0; i < kSyncWords; ++i) {
    words[i] = At(position + (i + 0.5) * kSamplesPerWord);
    mean += words[i] / kSyncWords;
  }
  // The number of words that are high.
  const float pattern_mean = (channel_b ? 21.0f : 14.0f) / kSyncWords;
  float sum = 0;
  float energy = 0;
  float pattern_energy = 0;
  for (int i = 0; i < kSyncWords; ++i) {
    const float pattern = IsSyncHigh(i, channel_b) - pattern_mean;
    const float word = words[i] - mean;
    sum += pattern * word;
    energy += word * word;
    pattern_energy += pattern * pattern;
  }
  return sum / std::sqrt(energy * pattern_energy + 1e-20f);
}

float Receiver::MatchLine(double start, double samples) const {
  return 0.5f *
         (MatchSync(start, false) + MatchSync(start + samples / 2, true));
}

void Receiver::Search() {
  const int64_t end =
      level_start_ + static_cast<int64_t>(level_.size()) -
      static_cast<int64_t>(kSamplesPerLine / 2 + kSyncWords * kSamplesPerWord) -
      4;
  for (; search_ < end; ++search_) {
    // Echoes and noise hide the patterns of one line, but not of many.
    const int place = static_cast<int>(
        search_ - std::floor(search_ / kSamplesPerLine) * kSamplesPerLine);
    float& average = matches_[place];
    average +=
        kSearchSmoothing * (MatchLine(search_, kSamplesPerLine) - average);
    if (average > kFoundMatch && average > best_match_) {
      best_match_ = average;
      best_start_ = search_;
    } else if (best_match_ > 0 && search_ > best_start_ + 40) {
      // The pattern also fits a little when it is one of its cycles early.
      Lock(best_start_);
      return;
    }
  }
}

void Receiver::Lock(double start) {
  locked_ = true;
  line_start_ = start;
  line_samples_ = kSamplesPerLine;
  missed_ = good_ = 0;
  fits_ = false;
  black_ = white_ = 0;
  best_match_ = 0;
}

void Receiver::FollowLine() {
  double best = line_start_;
  float best_match = -1;
  for (double shift = -5; shift <= 5; shift += 0.25) {
    const float match = MatchLine(line_start_ + shift, line_samples_);
    if (match > best_match) {
      best_match = match;
      best = line_start_ + shift;
    }
  }
  quality_ += 0.2 * (std::max(0.0f, best_match) - quality_);
  // Noise sometimes fits too, but rarely twice in a row.
  const bool fitted = fits_;
  fits_ = best_match > kGoodMatch;
  missed_ = fits_ && (fitted || good_ == 0) ? 0 : missed_ + 1;
  if (fits_) {
    ++good_;
    // The first lines may be off by a few samples; later ones only drift.
    const double error = best - line_start_;
    line_start_ += (good_ < 4 ? 0.7 : 0.25) * error;
    line_samples_ += 0.01 * error;
  }
  DecodeLine(line_start_);
  line_start_ += line_samples_;
  const bool false_alarm = !begun_ && missed_ > 4;
  if (missed_ > kMaxMissedLines || false_alarm) {
    if (begun_) End();
    waiting_.clear();
    locked_ = false;
    quality_ = 0;
    search_ = static_cast<int64_t>(line_start_);
    std::fill(matches_.begin(), matches_.end(), 0);
  }
}

void Receiver::DecodeLine(double start) {
  std::vector<float> words(kLineWords);
  const double word_samples = line_samples_ / kLineWords;
  for (int i = 0; i < kLineWords; ++i) {
    words[i] = At(start + (i + 0.5) * word_samples);
  }
  if (fits_) {
    // Echoes and filters weaken the short pulses, but neither their mean nor
    // the space after them, which is black, or white for infrared pictures.
    float sync = 0;
    for (int i = 0; i < kSyncWords; ++i) sync += words[i] / kSyncWords;
    const float space = SpaceLevel(words, false);
    constexpr float kSyncMean =
        (14 * kSyncHigh + (kSyncWords - 14) * kSyncLow) / kSyncWords;
    const float unit = space < sync ? (sync - space) / kSyncMean
                                    : (space - sync) / (255 - kSyncMean);
    const float weight = good_ < 8 ? 1.0f / good_ : 0.12f;
    black_ += weight * (sync - kSyncMean * unit - black_);
    white_ += weight * (sync + (255 - kSyncMean) * unit - white_);
  }
  const float scale = 255 / std::max(1e-9f, white_ - black_);
  for (float& word : words) word = (word - black_) * scale;
  if (begun_) {
    Emit(words);
    return;
  }
  waiting_.push_back(std::move(words));
  if (good_ < kLinesToBegin) return;
  // The space beside channel B is grey only in color pictures.
  int grey = 0;
  for (const std::vector<float>& line : waiting_) {
    const float space = SpaceLevel(line, true);
    grey += space > 80 && space < 176;
  }
  color_ = 2 * grey > static_cast<int>(waiting_.size());
  begun_ = true;
  row_ = 0;
  sink_->PictureBegin(color_ ? kChannelWidth : 2 * kChannelWidth);
  for (const std::vector<float>& line : waiting_) Emit(line);
  waiting_.clear();
}

void Receiver::Emit(const std::vector<float>& words) {
  const float* a = &words[kVideoStart];
  const float* b = &words[kChannelWords + kVideoStart];
  std::vector<uint8_t> rgb;
  if (color_) {
    // The eye notices the smallest tint of what should be grey.
    const float space = SpaceLevel(words, true);
    grey_ += (row_ < 8 ? 1.0f / (row_ + 1) : 0.12f) * (space - grey_);
    rgb.resize(3 * kChannelWidth);
    for (int x = 0; x < kChannelWidth; ++x) {
      // The middle of color sample i is between the pixels 2i and 2i + 1.
      const float at =
          std::min(kChromaWidth - 1.0f, std::max(0.0f, (x - 0.5f) / 2));
      const int i = std::min(kChromaWidth - 2, static_cast<int>(at));
      const float part = at - i;
      const float cb = b[i] + part * (b[i + 1] - b[i]) - grey_;
      const float* right = b + kChromaWidth;
      const float cr = right[i] + part * (right[i + 1] - right[i]) - grey_;
      rgb[3 * x] = Clamp(a[x] + 1.402 * cr);
      rgb[3 * x + 1] = Clamp(a[x] - 0.344 * cb - 0.714 * cr);
      rgb[3 * x + 2] = Clamp(a[x] + 1.773 * cb);
    }
  } else {
    rgb.resize(6 * kChannelWidth);
    for (int x = 0; x < 2 * kChannelWidth; ++x) {
      const float value = x < kChannelWidth ? a[x] : b[x - kChannelWidth];
      std::fill_n(&rgb[3 * x], 3, Clamp(value));
    }
  }
  sink_->PictureRow(row_++, rgb);
}

void Receiver::End() {
  begun_ = false;
  // The last lines were noise after the end.
  sink_->PictureEnd(std::max(0, row_ - missed_));
}

}  // namespace apt
