// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Compresses made-up photos and checks the size, the format and the likeness.
//   photo_test [file.jpg]   also writes a progressive example
#include "photo.h"

#include <turbojpeg.h>

#include <cmath>
#include <cstdio>
#include <random>

namespace {

int failures = 0;

void Check(bool ok, const char *what, int a, int b) {
  if (!ok) {
    printf("FAIL %s (%d, %d)\n", what, a, b);
    failures++;
  }
}

// Shapes and gradients with some noise, like a photo.
std::vector<uint8_t> Photo(int w, int h, double noise) {
  std::mt19937 gen(1);
  std::normal_distribution<double> dist(0, 1);
  std::vector<uint8_t> rgba;
  rgba.reserve(static_cast<size_t>(w) * h * 4);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      const double u = static_cast<double>(x) / w;
      const double v = static_cast<double>(y) / h;
      const bool disc = std::hypot(u - 0.5, v - 0.5) < 0.3;
      const double base[3] = {200 * u + (disc ? 50 : 0), 200 * v,
                              128 + 100 * std::sin(20 * u) * std::cos(15 * v)};
      for (double c : base) {
        rgba.push_back(static_cast<uint8_t>(
            std::fmin(255, std::fmax(0, c + noise * dist(gen)))));
      }
      rgba.push_back(255);
    }
  }
  return rgba;
}

void Test(int w, int h, double noise, int limit, bool progressive) {
  const std::vector<uint8_t> rgba = Photo(w, h, noise);
  const JpegPhoto jpeg = MakeJpeg(rgba.data(), w, h, limit, progressive);
  Check(!jpeg.bytes.empty(), "no result", w, limit);
  if (jpeg.bytes.empty()) return;
  Check(jpeg.bytes.size() <= static_cast<size_t>(limit), "too large",
        jpeg.bytes.size(), limit);
  tjhandle tj = tj3Init(TJINIT_DECOMPRESS);
  Check(!tj3DecompressHeader(tj, jpeg.bytes.data(), jpeg.bytes.size()),
        "bad header", w, limit);
  const int jw = tj3Get(tj, TJPARAM_JPEGWIDTH);
  const int jh = tj3Get(tj, TJPARAM_JPEGHEIGHT);
  Check(jw == jpeg.width && jh == jpeg.height, "wrong size", jw, jh);
  Check(tj3Get(tj, TJPARAM_PROGRESSIVE) == progressive, "wrong kind", w, limit);
  Check(std::fabs(static_cast<double>(jw) * h / w - jh) <= 1, "wrong shape", jw,
        jh);
  std::vector<uint8_t> rgb(static_cast<size_t>(jw) * jh * 3);
  tj3Decompress8(tj, jpeg.bytes.data(), jpeg.bytes.size(), rgb.data(), 0,
                 TJPF_RGB);
  tj3Destroy(tj);
  // Compared without noise, at the same places.
  const std::vector<uint8_t> clean = Photo(jw, jh, 0);
  double error = 0;
  for (size_t i = 0; i < static_cast<size_t>(jw) * jh; i++) {
    for (int c = 0; c < 3; c++) {
      error += std::abs(rgb[3 * i + c] - clean[4 * i + c]);
    }
  }
  error /= rgb.size();
  Check(error < 6, "does not look the same", static_cast<int>(error), limit);
  printf(
      "%dx%d noise %.0f limit %d %s: %dx%d quality %d, %zu bytes, error %.1f\n",
      w, h, noise, limit, progressive ? "progressive" : "baseline", jw, jh,
      jpeg.quality, jpeg.bytes.size(), error);
}

}  // namespace

int main(int argc, char **argv) {
  for (bool progressive : {false, true}) {
    for (int limit : {4096, 8192, 16384, 32768, 65536}) {
      Test(2000, 1500, 8, limit, progressive);
    }
    Test(300, 1000, 3, 16384, progressive);
    Test(1, 1, 0, 4096, progressive);
  }
  // Transparent becomes white.
  const std::vector<uint8_t> clear(64 * 64 * 4, 0);
  const JpegPhoto white = MakeJpeg(clear.data(), 64, 64, 4096, false);
  std::vector<uint8_t> rgb(64 * 64 * 3);
  tjhandle tj = tj3Init(TJINIT_DECOMPRESS);
  tj3DecompressHeader(tj, white.bytes.data(), white.bytes.size());
  tj3Decompress8(tj, white.bytes.data(), white.bytes.size(), rgb.data(), 0,
                 TJPF_RGB);
  tj3Destroy(tj);
  Check(rgb[0] > 250 && rgb[1] > 250 && rgb[2] > 250, "not white", rgb[0], 255);
  Check(MakeJpeg(clear.data(), 0, 5, 4096, false).bytes.empty(), "empty photo",
        0, 5);
  if (argc > 1) {
    const std::vector<uint8_t> rgba = Photo(400, 300, 4);
    const JpegPhoto jpeg = MakeJpeg(rgba.data(), 400, 300, 16384, true);
    FILE *file = fopen(argv[1], "wb");
    fwrite(jpeg.bytes.data(), 1, jpeg.bytes.size(), file);
    fclose(file);
  }
  printf(failures ? "%d failures\n" : "PASS\n", failures);
  return failures != 0;
}
