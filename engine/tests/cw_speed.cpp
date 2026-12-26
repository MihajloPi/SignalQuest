// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Receives generated Morse code and checks the reported speed.
//   cw_speed <wpm, 0 = noise only> <own wpm> [noise rms / tone peak = 0.05]
//   [match = 1] [second wpm, 0 = none] [level = 0.3]
//   [offset from the tuned frequency in Hz = 0]
//   [1 = the text has to be complete from the start]
// With match the own speed follows the reported one, as in the app.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>

#include "cw_afc.h"
#include "globals.h"
#include "headless/engine.h"
#include "status.h"

using namespace headless;

static const char *Code(char c) {
  static const char *const letters[] = {
      ".-",   "-...", "-.-.", "-..",  ".",   "..-.", "--.",  "....", "..",
      ".---", "-.-",  ".-..", "--",   "-.",  "---",  ".--.", "--.-", ".-.",
      "...",  "-",    "..-",  "...-", ".--", "-..-", "-.--", "--.."};
  static const char *const digits[] = {"-----", ".----", "..---", "...--",
                                       "....-", ".....", "-....", "--...",
                                       "---..", "----."};
  return c >= 'A' ? letters[c - 'A'] : digits[c - '0'];
}

static const int kRate = 8000;
static std::vector<float> sig;
static double level = 0.3, tone = 1500;

static void Key(double seconds, bool on) {
  const int n = seconds * kRate, edge = kRate / 200;
  for (int i = 0; i < n; i++) {
    double a = on ? level : 0;
    const int d = std::min(i, n - i);
    if (d < edge) a *= 0.5 * (1 - cos(M_PI * d / edge));
    sig.push_back(a * sin(2 * M_PI * tone * sig.size() / kRate));
  }
}

static void Send(const char *text, double wpm) {
  const double dot = 1.2 / wpm;
  for (; *text; text++) {
    if (*text == ' ') {
      Key(4 * dot, false);
      continue;
    }
    for (const char *e = Code(*text); *e; e++) {
      Key(*e == '.' ? dot : 3 * dot, true);
      Key(dot, false);
    }
    Key(2 * dot, false);
  }
}

struct Test : AudioIO, Listener {
  size_t pos = 0;
  double noise = 0.05;
  bool match = true;
  int speed = 0, reports = 0, width = 0;
  std::string rx, log;
  std::mt19937 gen{7};
  std::normal_distribution<float> dist{0, 1};

  size_t Read(float *b, size_t n, int) {
    if (pos >= sig.size()) {
      Quit();
      return 0;
    }
    for (size_t i = 0; i < n; i++, pos++)
      b[i] = (pos < sig.size() ? sig[pos] : 0) + level * noise * dist(gen);
    return n;
  }
  void Write(const float *, size_t, int) {}
  void OnText(Text k, const std::string &s) {
    if (k == Text::kRx || k == Text::kCtrl) rx += s;
  }
  void OnTextUndo(int n) {
    for (; n > 0 && !rx.empty(); n--) {
      while (((unsigned char)rx.back() & 0xC0) == 0x80) rx.pop_back();
      rx.pop_back();
    }
  }
  void OnBandwidth(int w) { width = w; }
  void OnCwSpeed(int w) {
    speed = w;
    char s[40];
    snprintf(s, sizeof s, " %d@%.0fs", w, pos / (double)kRate);
    log += s;
    if (!w) return;
    reports++;
    if (match) Post([w] { progdefaults.CWspeed = w; });
  }
};

int main(int argc, char **argv) {
  if (argc < 3) return 2;
  const double wpm = atof(argv[1]), own = atof(argv[2]);
  Test t;
  if (argc > 3) t.noise = atof(argv[3]);
  if (argc > 4) t.match = atoi(argv[4]) != 0;
  const double second = argc > 5 ? atof(argv[5]) : 0;
  if (argc > 6) level = atof(argv[6]);
  if (argc > 7) tone += atof(argv[7]);

  const bool complete = argc > 8 && atoi(argv[8]);

  Key(2, false);
  if (!wpm)
    Key(600, false);
  else
    Send(
        "CQ CQ CQ DE N0CALL N0CALL PSE K UR RST 599 599 NAME BOB QTH NEW YORK ",
        wpm);
  if (second) {
    Key(3, false);
    Send("N0CALL DE N1TST TNX FER CALL UR RST 579 579 NAME JOE QTH BOSTON ",
         second);
  }
  Key(3, false);

  Post([=] {
    progStatus.sqlonoff = true;
    progStatus.sldrSquelchValue = 5;
    progdefaults.CWspeed = own;
  });
  SetAudio(&t);
  SetListener(&t);
  SetMode(MODE_CW, 1500);
  Run();

  const double want = second ? second : wpm;
  // The app draws the width of the filter.
  const bool fits = t.width == CwFilterWidth(progdefaults.CWspeed);
  const bool ok =
      fits &&
      (!complete || (t.rx.find("CQ CQ CQ DE N0CALL") < 3 &&
                     t.rx.find("QTH NEW YORK") != std::string::npos)) &&
      (want ? fabs(t.speed - want) <= (want < 40 ? 1 : 0.1 * want)
            : t.reports == 0);
  printf(
      "%s sent %g%s%s own %g noise %g match %d level %g tone %g width %d "
      "->%s\n     "
      "%.100s\n",
      ok ? "PASS" : "FAIL", wpm, second ? "," : "", second ? argv[5] : "", own,
      t.noise, t.match, level, tone, t.width,
      t.log.empty() ? " none" : t.log.c_str(), t.rx.c_str());
  fflush(stdout);
  _Exit(!ok);
}
