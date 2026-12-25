// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "photo.h"

#include <turbojpeg.h>

#include <algorithm>
#include <cmath>
#include <memory>

namespace {

const int kMaxSide = 1600;
const int kMinSide = 64;
const int kMinQuality = 20;
const int kGoodQuality = 50;  // below this a smaller photo looks better
const int kMaxQuality = 92;

struct Rgb {
  int width, height;
  std::vector<uint8_t> pixels;
};

Rgb OnWhite(const uint8_t *rgba, int width, int height) {
  Rgb out{width, height, {}};
  const size_t count = static_cast<size_t>(width) * height;
  out.pixels.resize(count * 3);
  for (size_t i = 0; i < count; i++) {
    const int white = 255 - rgba[4 * i + 3];
    for (int c = 0; c < 3; c++) {
      out.pixels[3 * i + c] = std::min(255, rgba[4 * i + c] + white);
    }
  }
  return out;
}

// Which pixels of the source, and how much of them, make each pixel.
struct Span {
  int first;
  std::vector<float> weights;
};

std::vector<Span> Spans(int from, int to) {
  std::vector<Span> spans(to);
  const double step = static_cast<double>(from) / to;
  for (int i = 0; i < to; i++) {
    const double start = i * step;
    const double end = std::min<double>(from, start + step);
    spans[i].first = static_cast<int>(start);
    for (int k = spans[i].first; k < end; k++) {
      const double part =
          std::min<double>(end, k + 1) - std::max<double>(start, k);
      spans[i].weights.push_back(part / step);
    }
  }
  return spans;
}

// Averages areas; only for smaller sizes.
Rgb Shrink(const Rgb &in, int width, int height) {
  const std::vector<Span> columns = Spans(in.width, width);
  const std::vector<Span> rows = Spans(in.height, height);
  std::vector<float> narrow(static_cast<size_t>(width) * in.height * 3);
  for (int y = 0; y < in.height; y++) {
    const uint8_t *source = &in.pixels[static_cast<size_t>(y) * in.width * 3];
    float *target = &narrow[static_cast<size_t>(y) * width * 3];
    for (const Span &span : columns) {
      for (int c = 0; c < 3; c++) {
        float sum = 0;
        for (size_t k = 0; k < span.weights.size(); k++) {
          sum += span.weights[k] * source[(span.first + k) * 3 + c];
        }
        *target++ = sum;
      }
    }
  }
  Rgb out{width, height, {}};
  out.pixels.resize(static_cast<size_t>(width) * height * 3);
  const size_t line = static_cast<size_t>(width) * 3;
  std::vector<float> sum(line);
  for (int y = 0; y < height; y++) {
    std::fill(sum.begin(), sum.end(), 0.f);
    for (size_t k = 0; k < rows[y].weights.size(); k++) {
      const float *source = &narrow[(rows[y].first + k) * line];
      for (size_t x = 0; x < line; x++)
        sum[x] += rows[y].weights[k] * source[x];
    }
    for (size_t x = 0; x < line; x++) {
      out.pixels[y * line + x] =
          static_cast<uint8_t>(std::min(255.f, sum[x] + 0.5f));
    }
  }
  return out;
}

class Encoder {
 public:
  explicit Encoder(bool progressive) : tj_(tj3Init(TJINIT_COMPRESS)) {
    if (!tj_) return;
    tj3Set(tj_, TJPARAM_SUBSAMP, TJSAMP_420);
    tj3Set(tj_, TJPARAM_OPTIMIZE, 1);
    tj3Set(tj_, TJPARAM_PROGRESSIVE, progressive);
  }
  ~Encoder() { tj3Destroy(tj_); }
  Encoder(const Encoder &) = delete;
  Encoder &operator=(const Encoder &) = delete;

  std::vector<uint8_t> Encode(const Rgb &photo, int quality) {
    if (!tj_ || tj3Set(tj_, TJPARAM_QUALITY, quality)) return {};
    unsigned char *data = nullptr;
    size_t size = 0;
    const int failed = tj3Compress8(tj_, photo.pixels.data(), photo.width, 0,
                                    photo.height, TJPF_RGB, &data, &size);
    std::vector<uint8_t> bytes;
    if (!failed) bytes.assign(data, data + size);
    tj3Free(data);
    return bytes;
  }

 private:
  tjhandle tj_;
};

}  // namespace

JpegPhoto MakeJpeg(const uint8_t *rgba, int width, int height, int max_bytes,
                   bool progressive) {
  JpegPhoto best;
  if (width <= 0 || height <= 0 || width > 16384 || height > 16384) return best;
  const Rgb full = OnWhite(rgba, width, height);
  Encoder encoder(progressive);
  const int side = std::max(width, height);
  double scale = std::min(1.0, static_cast<double>(kMaxSide) / side);
  for (;; scale *= 0.8) {
    const int w = std::max(1, static_cast<int>(std::lround(width * scale)));
    const int h = std::max(1, static_cast<int>(std::lround(height * scale)));
    const bool last = side * scale * 0.8 < kMinSide;
    const Rgb photo = w == width && h == height ? full : Shrink(full, w, h);
    int low = last ? kMinQuality : kGoodQuality;
    int high = kMaxQuality;
    while (low <= high) {
      const int quality = (low + high) / 2;
      std::vector<uint8_t> bytes = encoder.Encode(photo, quality);
      if (bytes.empty()) return JpegPhoto();
      if (bytes.size() <= static_cast<size_t>(max_bytes)) {
        best.bytes = std::move(bytes);
        best.width = w;
        best.height = h;
        best.quality = quality;
        low = quality + 1;
      } else {
        high = quality - 1;
      }
    }
    if (!best.bytes.empty() || last) return best;
  }
}
