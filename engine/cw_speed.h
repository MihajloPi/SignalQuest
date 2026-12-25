// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Decides whether the speed measured by the CW decoder can be trusted. The
// decoder's own tracker also follows noise and single stray pulses.
#ifndef FLDIGI_HEADLESS_CW_SPEED_H_
#define FLDIGI_HEADLESS_CW_SPEED_H_

#include <algorithm>
#include <cstring>
#include <deque>
#include <vector>

class CwSpeed {
 public:
  /// Takes a decoded character and the tracked speed at that moment.
  /// Returns the other station's speed in WPM, or 0 while it is not certain.
  int Add(char c, double wpm) {
    if (c == ' ' || c == '\n' || c == '\r') return speed_;
    last_.push_back({c, wpm + 0.5});  // the decoder rounds down
    if (last_.size() > kWindow) last_.pop_front();
    if (last_.size() < kWindow) return speed_;

    std::vector<double> v;
    int bad = 0, trivial = 0;
    for (const Item &i : last_) {
      v.push_back(i.wpm);
      if (i.c == '*' || i.c == '_')
        bad++;
      else if (strchr("ETIANMeitanm", i.c))
        trivial++;  // what noise decodes to
    }
    std::sort(v.begin(), v.end());
    const double mid = (v[kWindow / 2 - 1] + v[kWindow / 2]) / 2;
    const bool steady = v.back() - v.front() <= std::max(2.0, 0.12 * mid);
    if (steady && bad <= 1 && bad + trivial <= kWindow * 6 / 10 &&
        mid >= kMin && mid <= kMax) {
      // One WPM of jitter is not a change of speed
      if (!speed_ || mid > speed_ + 0.8 || mid < speed_ - 0.8)
        speed_ = (int)(mid + 0.5);
    }
    return speed_;
  }
  void Reset() {
    last_.clear();
    speed_ = 0;
  }

  static const int kMin = 5, kMax = 60;

 private:
  static const int kWindow = 10;
  struct Item {
    char c;
    double wpm;
  };
  std::deque<Item> last_;
  int speed_ = 0;
};

#endif  // FLDIGI_HEADLESS_CW_SPEED_H_
