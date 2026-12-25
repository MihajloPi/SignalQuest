// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "android_audio.h"

#include <android/log.h>
#include <unistd.h>

#include <algorithm>

#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "fldigi", __VA_ARGS__)

static const int64_t kTimeoutNs = 500 * 1000000LL;
static const int kDeviceRate = 48000;

AndroidAudio::AndroidAudio()
    : input_device(0),
      output_device(0),
      input_ok(false),
      output_ok(true),
      in_(0),
      out_(0),
      in_opened_id_(0),
      in_raw_(960),
      pending_pos_(0) {
  int err;
  in_src_ = src_new(SRC_SINC_FASTEST, 1, &err);
  out_src_ = src_new(SRC_SINC_FASTEST, 1, &err);
}

AndroidAudio::~AndroidAudio() {
  Close();
  src_delete(in_src_);
  src_delete(out_src_);
}

AAudioStream *AndroidAudio::Open(aaudio_direction_t dir) {
  const int id = dir == AAUDIO_DIRECTION_INPUT ? input_device : output_device;
  if (dir == AAUDIO_DIRECTION_INPUT) in_opened_id_ = id;
  if (id < 0) return 0;
  AAudioStreamBuilder *b = 0;
  if (AAudio_createStreamBuilder(&b) != AAUDIO_OK) return 0;
  AAudioStreamBuilder_setDirection(b, dir);
  AAudioStreamBuilder_setFormat(b, AAUDIO_FORMAT_PCM_FLOAT);
  AAudioStreamBuilder_setChannelCount(b, 1);
  AAudioStreamBuilder_setSampleRate(b, kDeviceRate);
  AAudioStreamBuilder_setSharingMode(b, AAUDIO_SHARING_MODE_SHARED);
  AAudioStreamBuilder_setBufferCapacityInFrames(b, kDeviceRate / 2);
  if (id) AAudioStreamBuilder_setDeviceId(b, id);
  if (dir == AAUDIO_DIRECTION_INPUT) {
    // No noise suppression or gain control: they destroy data signals
    AAudioStreamBuilder_setInputPreset(b, AAUDIO_INPUT_PRESET_UNPROCESSED);
  }

  AAudioStream *s = 0;
  aaudio_result_t r = AAudioStreamBuilder_openStream(b, &s);
  if (r != AAUDIO_OK && dir == AAUDIO_DIRECTION_INPUT) {
    AAudioStreamBuilder_setInputPreset(b,
                                       AAUDIO_INPUT_PRESET_VOICE_RECOGNITION);
    r = AAudioStreamBuilder_openStream(b, &s);
  }
  AAudioStreamBuilder_delete(b);
  if (r == AAUDIO_OK) {
    if (dir == AAUDIO_DIRECTION_OUTPUT)
      AAudioStream_setBufferSizeInFrames(s, kDeviceRate / 5);
    r = AAudioStream_requestStart(s);
  }
  if (r != AAUDIO_OK) {
    LOGE("cannot open audio %s: %s",
         dir == AAUDIO_DIRECTION_INPUT ? "input" : "output",
         AAudio_convertResultToText(r));
    Close(s);
    return 0;
  }
  __android_log_print(ANDROID_LOG_INFO, "fldigi",
                      "audio %s: asked for device %d, got %d, %d Hz",
                      dir == AAUDIO_DIRECTION_INPUT ? "input" : "output", id,
                      AAudioStream_getDeviceId(s),
                      AAudioStream_getSampleRate(s));
  return s;
}

void AndroidAudio::Close(AAudioStream *&s) {
  if (s) AAudioStream_close(s);
  s = 0;
}

void AndroidAudio::Close() {
  Close(in_);
  Close(out_);
  input_ok = false;
}

void AndroidAudio::BeginRx() {
  src_reset(in_src_);
  pending_.clear();
  pending_pos_ = 0;
  if (!in_) in_ = Open(AAUDIO_DIRECTION_INPUT);
}

size_t AndroidAudio::Read(float *buf, size_t n, int samplerate) {
  if (in_ && in_opened_id_ != input_device) Close(in_);
  if (!in_) in_ = Open(AAUDIO_DIRECTION_INPUT);
  if (!in_) {
    input_ok = false;
    usleep(300000);  // e.g. no permission yet, or the device was unplugged
    return 0;
  }

  if (pending_pos_ >= pending_.size()) {
    int got = AAudioStream_read(in_, &in_raw_[0], in_raw_.size(), kTimeoutNs);
    if (got <= 0) {
      input_ok = false;
      if (got < 0) Close(in_);
      return 0;
    }
    input_ok = true;

    SRC_DATA d;
    d.src_ratio = (double)samplerate / AAudioStream_getSampleRate(in_);
    pending_.resize((size_t)(got * d.src_ratio) + 64);
    d.data_in = &in_raw_[0];
    d.input_frames = got;
    d.data_out = &pending_[0];
    d.output_frames = pending_.size();
    d.end_of_input = 0;
    src_set_ratio(in_src_, d.src_ratio);
    if (src_process(in_src_, &d)) d.output_frames_gen = 0;
    pending_.resize(d.output_frames_gen);
    pending_pos_ = 0;
  }
  n = std::min(n, pending_.size() - pending_pos_);
  std::copy_n(pending_.begin() + pending_pos_, n, buf);
  pending_pos_ += n;
  // A short device read can yield nothing after resampling; the engine
  // treats 0 as "no audio" and simply asks again.
  return n;
}

void AndroidAudio::BeginTx() {
  Close(in_);
  input_ok = false;
  src_reset(out_src_);
  if (!out_) out_ = Open(AAUDIO_DIRECTION_OUTPUT);
  output_ok = out_ != 0;
}

void AndroidAudio::Write(const float *buf, size_t n, int samplerate) {
  if (!out_) {
    // Keep real time so that the modem does not race through its text
    usleep(n * 1000000LL / samplerate);
    return;
  }
  SRC_DATA d;
  d.src_ratio = (double)AAudioStream_getSampleRate(out_) / samplerate;
  src_set_ratio(out_src_, d.src_ratio);
  d.end_of_input = 0;
  out_buf_.resize((size_t)(n * d.src_ratio) + 64);
  while (n > 0) {
    d.data_in = buf;
    d.input_frames = n;
    d.data_out = &out_buf_[0];
    d.output_frames = out_buf_.size();
    if (src_process(out_src_, &d)) return;
    buf += d.input_frames_used;
    n -= d.input_frames_used;
    for (long done = 0; done < d.output_frames_gen;) {
      int w = AAudioStream_write(out_, &out_buf_[done],
                                 d.output_frames_gen - done, kTimeoutNs);
      if (w < 0) {
        LOGE("audio output lost: %s", AAudio_convertResultToText(w));
        Close(out_);
        output_ok = false;
        return;
      }
      done += w;
    }
    if (!d.input_frames_used && !d.output_frames_gen) return;
  }
}

void AndroidAudio::EndTx() {
  if (!out_) return;
  // requestStop plays what is already buffered
  AAudioStream_requestStop(out_);
  aaudio_stream_state_t state = AAUDIO_STREAM_STATE_STOPPING;
  for (int i = 0; i < 10 && state == AAUDIO_STREAM_STATE_STOPPING; i++)
    if (AAudioStream_waitForStateChange(out_, AAUDIO_STREAM_STATE_STOPPING,
                                        &state, 100000000LL) < 0) {
      if (AAudioStream_getState(out_) != AAUDIO_STREAM_STATE_STOPPING) break;
    }
  Close(out_);
}
