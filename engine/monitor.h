// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Shows a developer what the phone receives. While the system property
// debug.fldigi.monitor is 1, which only adb can set, the text and small copies
// of the pictures go to the Android log:
//
//   adb shell setprop debug.fldigi.monitor 1
//   adb logcat -v raw -s fldigi_mon
//
// Lines:
//   S <state>|<frequency>|<SNR>|<mode>         the state, each second
//   T <r or t> <text>                          \n and \\ stand for LF and "\"
//   P <number> <width> <height> <thumbnail width> <thumbnail height> <done>
//   D <number> <part> <parts> <base64 of the RGB thumbnail>
#ifndef FLDIGI_HEADLESS_MONITOR_H_
#define FLDIGI_HEADLESS_MONITOR_H_

#ifdef __ANDROID__
#include <android/log.h>
#include <sys/system_properties.h>
#endif

#include <time.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

class Monitor {
 public:
  /// The property is read once a second.
  bool enabled() {
#ifdef __ANDROID__
    const time_t now = time(0);
    if (now != checked_) {
      checked_ = now;
      char value[PROP_VALUE_MAX] = "";
      __system_property_get("debug.fldigi.monitor", value);
      enabled_ = value[0] == '1';
    }
#endif
    return enabled_;
  }

  /// kind is 'r' for received or 't' for sent text.
  void AddText(char kind, const std::string &s) {
    if (kind != kind_ || text_.size() > 1000) FlushText();
    kind_ = kind;
    for (char c : s) {
      if (c == '\n') {
        text_ += "\\n";
      } else if (c == '\\') {
        text_ += "\\\\";
      } else if (c != '\r' && c != '\0') {
        text_ += c;
      }
    }
  }

  void FlushText() {
    if (!text_.empty()) Log(std::string("T ") + kind_ + " " + text_);
    text_.clear();
  }

  void Status(int state, double frequency, double snr, const char *mode) {
    const time_t now = time(0);
    if (now == reported_) return;
    reported_ = now;
    char line[120];
    snprintf(line, sizeof(line), "S %d|%.0f|%.0f|%s", state, frequency, snr,
             mode);
    Log(line);
  }

  void Picture(int number, int width, int height,
               const std::vector<uint8_t> &rgb, bool done) {
    if (width <= 0 || height <= 0) return;
    const time_t now = time(0);
    if (!done && now == drawn_) return;
    drawn_ = now;
    const double scale =
        std::min(1.0, kThumbnail / double(std::max(width, height)));
    const int w = std::max(1, int(width * scale));
    const int h = std::max(1, int(height * scale));
    std::string pixels;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        const size_t i =
            3 * (size_t(y * height / h) * width + size_t(x * width / w));
        for (int c = 0; c < 3; c++)
          pixels += i + c < rgb.size() ? char(rgb[i + c]) : '\0';
      }
    }
    char line[120];
    snprintf(line, sizeof(line), "P %d %d %d %d %d %d", number, width, height,
             w, h, done);
    Log(line);
    const int parts = (pixels.size() + kPart - 1) / kPart;
    for (int i = 0; i < parts; i++) {
      snprintf(line, sizeof(line), "D %d %d %d ", number, i, parts);
      Log(line + Base64(pixels.substr(i * kPart, kPart)));
    }
  }

 private:
  static const int kThumbnail = 72;
  static const int kPart = 2400;  // A log line holds about 4000 characters.

  static std::string Base64(const std::string &s) {
    static const char kDigits[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    for (size_t i = 0; i < s.size(); i += 3) {
      uint32_t v = 0;
      for (size_t k = 0; k < 3; k++)
        v = v << 8 | (i + k < s.size() ? uint8_t(s[i + k]) : 0);
      for (size_t k = 0; k < 4; k++)
        out += i + k <= s.size() ? kDigits[v >> (18 - 6 * k) & 63] : '=';
    }
    return out;
  }

  static void Log(const std::string &line) {
#ifdef __ANDROID__
    __android_log_write(ANDROID_LOG_INFO, "fldigi_mon", line.c_str());
#else
    (void)line;
#endif
  }

  bool enabled_ = false;
  time_t checked_ = 0, reported_ = 0, drawn_ = 0;
  char kind_ = 'r';
  std::string text_;
};

#endif  // FLDIGI_HEADLESS_MONITOR_H_
