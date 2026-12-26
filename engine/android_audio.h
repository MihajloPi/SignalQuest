// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// AAudio sound card for the headless engine. Half duplex: the microphone is
// closed while transmitting. Used only on the engine thread.
#ifndef FLDIGI_HEADLESS_ANDROID_AUDIO_H_
#define FLDIGI_HEADLESS_ANDROID_AUDIO_H_

#include <aaudio/AAudio.h>
#include <samplerate.h>

#include <atomic>
#include <functional>
#include <string>
#include <vector>

#include "dsp/channel_picker.h"
#include "headless/engine.h"

class AndroidAudio : public headless::AudioIO {
 public:
  AndroidAudio();
  ~AndroidAudio();

  /// Android device ids, 0 = system default, -1 = the chosen device is not
  /// connected. A change of input applies at once, of output on the next
  /// transmission.
  std::atomic<int> input_device, output_device;
  /// Play on the left side only. The sounds of several loudspeakers cancel each
  /// other at some places, and a carrier can disappear there.
  std::atomic<bool> one_side{false};
  /// Whether the phone has a source without processing. Asked for it, others
  /// give the normal microphone, which may suppress steady signals as noise.
  std::atomic<bool> unprocessed{false};
  /// True while the open stream is delivering samples.
  std::atomic<bool> input_ok, output_ok;

  /// Gets everything heard and played, with the sample rate of the device.
  std::function<void(const float *samples, int count, int rate)> on_sound;

  size_t Read(float *buf, size_t n, int samplerate);
  void Write(const float *buf, size_t n, int samplerate);
  void BeginRx();
  void BeginTx();
  void EndTx();
  void Close();

 private:
  // Waits until everything written has been heard.
  void PlayToEnd();
  AAudioStream *Open(aaudio_direction_t dir);
  static void Close(AAudioStream *&s);

  AAudioStream *in_, *out_;
  int in_opened_id_;
  bool in_opened_unprocessed_ = false;
  SRC_STATE *in_src_, *out_src_;
  // Returns false if the stream is lost.
  bool Play(const float *samples, size_t count);

  dsp::ChannelPicker picker_;
  std::vector<float> in_pairs_, in_raw_, pending_, out_buf_, stereo_;
  size_t pending_pos_;
  int pending_rate_ = 0;
};

#endif  // FLDIGI_HEADLESS_ANDROID_AUDIO_H_
