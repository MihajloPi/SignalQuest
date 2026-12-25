// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// AAudio sound card for the headless engine. Half duplex: the microphone is
// closed while transmitting. Used only on the engine thread.
#ifndef FLDIGI_HEADLESS_ANDROID_AUDIO_H_
#define FLDIGI_HEADLESS_ANDROID_AUDIO_H_

#include <aaudio/AAudio.h>
#include <samplerate.h>

#include <atomic>
#include <string>
#include <vector>

#include "headless/engine.h"

class AndroidAudio : public headless::AudioIO {
 public:
  AndroidAudio();
  ~AndroidAudio();

  /// Android device ids, 0 = system default, -1 = the chosen device is not
  /// connected. A change of input applies at once, of output on the next
  /// transmission.
  std::atomic<int> input_device, output_device;
  /// True while the open stream is delivering samples.
  std::atomic<bool> input_ok, output_ok;

  size_t Read(float *buf, size_t n, int samplerate);
  void Write(const float *buf, size_t n, int samplerate);
  void BeginRx();
  void BeginTx();
  void EndTx();
  void Close();

 private:
  AAudioStream *Open(aaudio_direction_t dir);
  static void Close(AAudioStream *&s);

  AAudioStream *in_, *out_;
  int in_opened_id_;
  SRC_STATE *in_src_, *out_src_;
  std::vector<float> in_raw_, pending_, out_buf_;
  size_t pending_pos_;
};

#endif  // FLDIGI_HEADLESS_ANDROID_AUDIO_H_
