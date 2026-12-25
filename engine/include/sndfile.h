// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// libsndfile is not used by the headless core; sound.h only needs the names.
#ifndef FLDIGI_HEADLESS_INCLUDE_SNDFILE_H_
#define FLDIGI_HEADLESS_INCLUDE_SNDFILE_H_
#include <stdint.h>
typedef struct SNDFILE_tag SNDFILE;
typedef int64_t sf_count_t;
struct SF_INFO {
  sf_count_t frames;
  int samplerate, channels, format, sections, seekable;
};
enum { SF_FORMAT_WAV = 0x010000, SF_FORMAT_PCM_16 = 2 };
#endif  // FLDIGI_HEADLESS_INCLUDE_SNDFILE_H_
