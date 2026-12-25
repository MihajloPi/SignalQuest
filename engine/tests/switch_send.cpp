// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Changes the mode and sends in one step, as the Files page of the app does,
// and stops in the middle of the text.
//   switch_send <first mode id> <second mode id> [rsid]
// Exits 0 if the text is sent in the second mode and Stop ends it soon. With
// rsid, every mode except CW must begin with an RSID, which takes 1.4 s.
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <string>

#include "configuration.h"
#include "globals.h"
#include "headless/engine.h"

using namespace headless;

namespace {

const double kSendSeconds = 12;
const double kMaxSeconds = 60;

// The engine plays one more second, after the block that is being played.
const double kMaxStopSeconds = 1.5;

struct Radio : AudioIO, Listener {
  int second = 0;
  int mode = -1;
  int sent_in = -1;
  bool requested = false;
  bool stopped = false;
  double received = 0, sent = 0, sent_after_stop = 0;
  double before_text = -1;
  std::string echo;

  size_t Read(float *buf, size_t n, int rate) override {
    std::fill(buf, buf + n, 0.f);
    received += static_cast<double>(n) / rate;
    if (!requested && received > 0.5) {
      requested = true;
      // Both must reach the engine together.
      Post([this] {
        SetMode(second);
        Transmit(std::string(20000, 'e'), true);
      });
    }
    if (sent > 0 || received > 5) Quit();
    return n;
  }
  void Write(const float *, size_t n, int rate) override {
    const double seconds = static_cast<double>(n) / rate;
    if (sent == 0) sent_in = mode;
    sent += seconds;
    if (stopped) sent_after_stop += seconds;
    if (!stopped && sent > kSendSeconds) {
      stopped = true;
      Receive(true);
    }
    if (sent > kMaxSeconds) Quit();
  }
  void OnMode(int id) override { mode = id; }
  void OnText(Text kind, const std::string &) override {
    if (kind == Text::kTx && before_text < 0) before_text = sent;
  }
};

}  // namespace

int main(int argc, char **argv) {
  if (argc < 3) return 2;
  const bool rsid = argc > 3;
  Radio radio;
  radio.second = atoi(argv[2]);
  SetAudio(&radio);
  SetListener(&radio);
  Post([=] { progdefaults.TransmitRSid = rsid; });
  SetMode(atoi(argv[1]));
  Run();
  const bool announced = radio.before_text > 1.3;
  const bool ok = (!rsid || announced == (radio.second != MODE_CW)) &&
                  radio.sent > 0 && radio.sent_in == radio.second &&
                  radio.stopped && radio.sent_after_stop < kMaxStopSeconds;
  printf(
      "%s from %s to %s: sent %.1f s, in mode %d, %.1f s after Stop, text "
      "after %.1f s\n",
      ok ? "PASS" : "FAIL", argv[1], argv[2], radio.sent, radio.sent_in,
      radio.sent_after_stop, radio.before_text);
  return !ok;
}
