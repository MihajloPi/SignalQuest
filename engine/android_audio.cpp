// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "android_audio.h"

#include <android/log.h>
#include <unistd.h>

#include <algorithm>
#include <ctime>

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
      in_pairs_(2 * 960),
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
  const bool raw = unprocessed;
  if (dir == AAUDIO_DIRECTION_INPUT) {
    in_opened_id_ = id;
    in_opened_unprocessed_ = raw;
  }
  if (id < 0) return 0;
  AAudioStreamBuilder *b = 0;
  if (AAudio_createStreamBuilder(&b) != AAUDIO_OK) return 0;
  AAudioStreamBuilder_setDirection(b, dir);
  AAudioStreamBuilder_setFormat(b, AAUDIO_FORMAT_PCM_FLOAT);
  // Of the two channels of the input the better one is taken.
  const bool stereo = dir == AAUDIO_DIRECTION_INPUT || one_side;
  AAudioStreamBuilder_setChannelCount(b, stereo ? 2 : 1);
  AAudioStreamBuilder_setSampleRate(b, kDeviceRate);
  AAudioStreamBuilder_setSharingMode(b, AAUDIO_SHARING_MODE_SHARED);
  AAudioStreamBuilder_setBufferCapacityInFrames(b, kDeviceRate / 2);
  if (id) AAudioStreamBuilder_setDeviceId(b, id);
  if (dir == AAUDIO_DIRECTION_INPUT) {
    // No noise suppression or gain control: they destroy data signals
    AAudioStreamBuilder_setInputPreset(
        b, raw ? AAUDIO_INPUT_PRESET_UNPROCESSED
               : AAUDIO_INPUT_PRESET_VOICE_RECOGNITION);
  }

  AAudioStream *s = 0;
  aaudio_result_t r = AAudioStreamBuilder_openStream(b, &s);
  if (r != AAUDIO_OK && dir == AAUDIO_DIRECTION_INPUT) {
    AAudioStreamBuilder_setInputPreset(b,
                                       AAUDIO_INPUT_PRESET_VOICE_RECOGNITION);
    r = AAudioStreamBuilder_openStream(b, &s);
  }
  if (r != AAUDIO_OK && dir == AAUDIO_DIRECTION_INPUT) {
    AAudioStreamBuilder_setChannelCount(b, 1);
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
                      "audio %s: asked for device %d, got %d, %d Hz, preset %d",
                      dir == AAUDIO_DIRECTION_INPUT ? "input" : "output", id,
                      AAudioStream_getDeviceId(s),
                      AAudioStream_getSampleRate(s),
                      AAudioStream_getInputPreset(s));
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
  picker_.Reset();
  if (!in_) in_ = Open(AAUDIO_DIRECTION_INPUT);
}

size_t AndroidAudio::Read(float *buf, size_t n, int samplerate) {
  if (in_ &&
      (in_opened_id_ != input_device || in_opened_unprocessed_ != unprocessed))
    Close(in_);
  if (!in_) in_ = Open(AAUDIO_DIRECTION_INPUT);
  if (!in_) {
    input_ok = false;
    usleep(300000);  // e.g. no permission yet, or the device was unplugged
    return 0;
  }

  if (pending_rate_ != samplerate && pending_pos_ < pending_.size()) {
    // The rest of the last block keeps its duration at the new rate.
    const std::vector<float> rest(pending_.begin() + pending_pos_,
                                  pending_.end());
    const double step = (double)pending_rate_ / samplerate;
    pending_.resize(rest.size() / step);
    for (size_t i = 0; i < pending_.size(); i++) {
      const size_t k = i * step;
      const float next = rest[std::min(k + 1, rest.size() - 1)];
      pending_[i] = rest[k] + (i * step - k) * (next - rest[k]);
    }
    pending_pos_ = 0;
  }
  pending_rate_ = samplerate;

  if (pending_pos_ >= pending_.size()) {
    const bool stereo = AAudioStream_getChannelCount(in_) == 2;
    int got = AAudioStream_read(in_, stereo ? &in_pairs_[0] : &in_raw_[0],
                                in_raw_.size(), kTimeoutNs);
    if (got <= 0) {
      input_ok = false;
      if (got < 0) Close(in_);
      return 0;
    }
    input_ok = true;
    if (stereo) {
      const int before = picker_.channel();
      picker_.Process(&in_pairs_[0], got, AAudioStream_getSampleRate(in_),
                      &in_raw_[0]);
      if (picker_.channel() != before) {
        __android_log_print(ANDROID_LOG_INFO, "fldigi",
                            "audio input: channel %d", picker_.channel());
      }
    }
    if (on_sound) on_sound(&in_raw_[0], got, AAudioStream_getSampleRate(in_));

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
    if (on_sound && d.output_frames_gen > 0)
      on_sound(&out_buf_[0], d.output_frames_gen,
               AAudioStream_getSampleRate(out_));
    if (!Play(&out_buf_[0], d.output_frames_gen)) return;
    if (!d.input_frames_used && !d.output_frames_gen) return;
  }
}

bool AndroidAudio::Play(const float *samples, size_t count) {
  const int channels = AAudioStream_getChannelCount(out_);
  if (channels > 1) {
    stereo_.assign(count * channels, 0);
    for (size_t i = 0; i < count; i++) stereo_[i * channels] = samples[i];
    samples = stereo_.data();
  }
  for (size_t done = 0; done < count;) {
    const int w = AAudioStream_write(out_, samples + done * channels,
                                     count - done, kTimeoutNs);
    if (w < 0) {
      LOGE("audio output lost: %s", AAudio_convertResultToText(w));
      Close(out_);
      output_ok = false;
      return false;
    }
    done += w;
  }
  return true;
}

void AndroidAudio::PlayToEnd() {
  const int rate = AAudioStream_getSampleRate(out_);
  const int64_t end = AAudioStream_getFramesWritten(out_);
  // Silence keeps the device going until the last sound has left it.
  const std::vector<float> silence(rate / 4);
  if (!Play(silence.data(), silence.size())) return;
  int64_t frame, time;
  int64_t wait_us = 300000;
  if (AAudioStream_getTimestamp(out_, CLOCK_MONOTONIC, &frame, &time) ==
      AAUDIO_OK) {
    timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    wait_us = (end - frame) * 1000000 / rate +
              (time - now.tv_sec * 1000000000LL - now.tv_nsec) / 1000;
  }
  __android_log_print(ANDROID_LOG_INFO, "fldigi", "sound ends in %d ms",
                      (int)(wait_us / 1000));
  // Bluetooth takes the longest, a few tenths of a second.
  if (wait_us > 0) usleep(std::min<int64_t>(wait_us, 1000000));
}

void AndroidAudio::EndTx() {
  if (!out_) return;
  // requestStop should play what is already buffered, but some phones cut it
  // off, and with it the callsign after a picture.
  PlayToEnd();
  if (!out_) return;
  AAudioStream_requestStop(out_);
  aaudio_stream_state_t state = AAUDIO_STREAM_STATE_STOPPING;
  for (int i = 0; i < 10 && state == AAUDIO_STREAM_STATE_STOPPING; i++)
    if (AAudioStream_waitForStateChange(out_, AAUDIO_STREAM_STATE_STOPPING,
                                        &state, 100000000LL) < 0) {
      if (AAudioStream_getState(out_) != AAUDIO_STREAM_STATE_STOPPING) break;
    }
  Close(out_);
}
