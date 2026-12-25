// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Makes JPEG files of a limited size from photos.
#ifndef ENGINE_PHOTO_H_
#define ENGINE_PHOTO_H_

#include <cstdint>
#include <vector>

struct JpegPhoto {
  std::vector<uint8_t> bytes;  // empty if it failed
  int width = 0, height = 0;
  int quality = 0;
};

// Finds the best quality with at most max_bytes, and scales the photo down
// where the quality would be poor. rgba has 4 bytes per pixel, multiplied with
// alpha as in Android's bitmaps; what is transparent becomes white. A
// progressive file shows the whole photo at once and becomes sharper with the
// rest of the data.
JpegPhoto MakeJpeg(const uint8_t *rgba, int width, int height, int max_bytes,
                   bool progressive);

#endif  // ENGINE_PHOTO_H_
