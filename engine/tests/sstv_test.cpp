// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// SSTV without the rest of the engine.
//   sstv_test <mode index> [noise rms / signal peak = 0.05] [clock error ppm =
//   100] [level = 0.5]
//   sstv_test --file <raw float32 mono 11025 Hz> [out.ppm]
//   [reference.ppm]
// The environment variables DETECTOR (0 PLL, 1 zero crossing, 2 Hilbert) and
// DIFFERENTIATOR (0 or 1) choose how it is received.
// ECHO="<seed> <seconds> <dB>" adds the echo of a room, which decays by 60 dB
// in the given time and is that much weaker than the direct sound. The first
// form sends a test picture and compares the received one.
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>

#include "sstv/sstv_codec.h"

using namespace sstv;

struct Out : Receiver::Sink {
  int mode = -1, w = 0, h = 0, rows = 0, ends = 0;
  Rgb rgb;
  std::string call;
  void PictureBegin(int format, int width, int height) {
    mode = format;
    w = width;
    h = height;
    rgb.assign(w * h * 3, 0);
  }
  void PictureRows(const Rgb &p, int a, int b) {
    std::copy(p.begin() + a * w * 3, p.begin() + b * w * 3,
              rgb.begin() + a * w * 3);
  }
  void PictureEnd(int r) {
    rows = r;
    ends++;
  }
  void Callsign(const std::string &c) { call += c; }
};

static void picture(Rgb &p, int w, int h) {
  p.resize(w * h * 3);
  for (int y = 0; y < h; y++)
    for (int x = 0; x < w; x++) {
      unsigned char *q = &p[(y * w + x) * 3];
      const double u = (double)x / w, v = (double)y / h;
      if (v < 0.25) {  // colour bars
        const int bar = u * 8;
        q[0] = bar & 1 ? 220 : 30;
        q[1] = bar & 2 ? 220 : 30;
        q[2] = bar & 4 ? 220 : 30;
      } else if (v < 0.5)
        q[0] = q[1] = q[2] = 20 + 215 * u;
      else {  // smooth colours and a dark disc off the centre
        q[0] = 60 + 150 * u;
        q[1] = 60 + 150 * v;
        q[2] = 210 - 150 * u;
        if (hypot((u - 0.3) * 4 / 3, v - 0.75) < 0.12) q[0] = q[1] = q[2] = 30;
      }
    }
}

// Mean absolute difference; also of a copy shifted by dx to show the alignment
static double diff(const Rgb &a, const Rgb &b, int w, int h, int dx = 0) {
  double sum = 0;
  long n = 0;
  for (int y = 2; y < h - 2; y++)
    for (int x = 8; x < w - 8; x++)
      for (int c = 0; c < 3; c++, n++)
        sum += abs(a[(y * w + x) * 3 + c] - b[(y * w + x + dx) * 3 + c]);
  return sum / n;
}

static void AddEcho(std::vector<double> *signal, const char *room) {
  int seed;
  double seconds, weaker;
  if (sscanf(room, "%d %lf %lf", &seed, &seconds, &weaker) != 3) return;
  std::mt19937 gen(seed);
  std::normal_distribution<double> dist;
  std::vector<float> echo(seconds * kSampleRate);
  double power = 0;
  for (size_t i = kSampleRate / 500; i < echo.size(); i++) {
    echo[i] = dist(gen) * pow(10, -3.0 * i / echo.size());
    power += echo[i] * echo[i];
  }
  const double scale = pow(10, -weaker / 20) / sqrt(power);
  for (float &e : echo) e *= scale;
  const std::vector<float> dry(signal->begin(), signal->end());
  for (size_t i = 0; i < dry.size(); i++) {
    const size_t n = std::min(i + 1, echo.size());
    float sum = 0;
    for (size_t k = 0; k < n; k++) sum += echo[k] * dry[i - k];
    (*signal)[i] = dry[i] + sum;
  }
}

static void Save(const char *name, const Rgb &p, int w, int h) {
  FILE *f = fopen(name, "wb");
  fprintf(f, "P6 %d %d 255\n", w, h);
  fwrite(p.data(), 1, w * h * 3, f);
  fclose(f);
}

static bool Load(const char *name, Rgb &p, int &w, int &h) {
  FILE *f = fopen(name, "rb");
  if (!f || fscanf(f, "P6 %d %d 255", &w, &h) != 2) return false;
  fgetc(f);
  p.resize(w * h * 3);
  const bool ok = fread(p.data(), 1, p.size(), f) == p.size();
  fclose(f);
  return ok;
}

static bool Report(const char *name, const Out &o, const Rgb &want,
                   double limit) {
  double best = 1e9;
  int at = 0;
  for (int dx = -8; dx <= 8; dx++) {
    const double d = diff(want, o.rgb, o.w, o.h, dx);
    if (d < best) {
      best = d;
      at = dx;
    }
  }
  const double d = diff(want, o.rgb, o.w, o.h);
  const bool ok = d < limit && o.rows >= o.h - 8 && o.ends == 1;
  printf(
      "%s %-10s %dx%d rows %d pictures %d mean error %.1f (best %.1f shifted "
      "by %d) id \"%s\"\n",
      ok ? "PASS" : "FAIL", name, o.w, o.h, o.rows, o.ends, d, best, at,
      o.call.c_str());
  return ok;
}

int main(int argc, char **argv) {
  Out out;
  Receiver rx(&out);
  const char *detector = getenv("DETECTOR");
  const char *differentiator = getenv("DIFFERENTIATOR");
  rx.SetDetector(static_cast<Detector>(detector ? atoi(detector) : 2),
                 differentiator && atoi(differentiator));
  if (argc > 2 && !strcmp(argv[1], "--file")) {
    FILE *f = fopen(argv[2], "rb");
    float x;
    double d;
    while (fread(&x, 4, 1, f) == 1) {
      d = x;
      rx.Process(&d, 1);
    }
    d = 0;
    for (int i = 0; i < 20 * kSampleRate; i++) rx.Process(&d, 1);
    if (out.mode < 0) {
      puts("FAIL nothing received");
      return 1;
    }
    if (argc > 3) Save(argv[3], out.rgb, out.w, out.h);
    Rgb want;
    int w, h;
    if (argc > 4 && Load(argv[4], want, w, h) && w == out.w && h == out.h)
      return !Report(FormatName(out.mode), out, want, 12);
    printf("%s rows %d pictures %d\n", FormatName(out.mode), out.rows,
           out.ends);
    return 0;
  }
  if (argc < 2 || atoi(argv[1]) >= FormatCount()) return 2;
  const int mode = FormatAt(atoi(argv[1]));
  const double noise = argc > 2 ? atof(argv[2]) : 0.05,
               ppm = argc > 3 ? atof(argv[3]) : 100;
  const double level = argc > 4 ? atof(argv[4]) : 0.5;

  int w, h;
  PictureSize(mode, &w, &h);
  Rgb pic;
  picture(pic, w, h);
  const bool mono = !strncmp(FormatName(mode), "B/W", 3);
  const bool narrow = strstr(FormatName(mode), "-N");
  Transmitter tx;
  tx.Start(mode, pic, "N0CALL/P");
  std::vector<double> sig(kSampleRate), buf(4096);
  while (int n = tx.Read(buf.data(), buf.size()))
    sig.insert(sig.end(), buf.begin(), buf.begin() + n);
  const double seconds = sig.size() / (double)kSampleRate - 1;
  sig.resize(sig.size() + 12 * kSampleRate);

  if (const char *room = getenv("ECHO")) AddEcho(&sig, room);

  std::mt19937 gen(3);
  std::normal_distribution<double> dist;
  const double step =
      1 + ppm * 1e-6;  // linear interpolation at the other clock
  for (double t = 0; t < sig.size() - 1; t += step) {
    const size_t i = t;
    double s =
        level * (sig[i] + (t - i) * (sig[i + 1] - sig[i]) + noise * dist(gen));
    rx.Process(&s, 1);
  }
  if (getenv("OUT")) Save(getenv("OUT"), out.rgb, out.w, out.h);
  if (mono)  // compare the brightness
    for (size_t i = 0; i < pic.size(); i += 3)
      pic[i] = pic[i + 1] = pic[i + 2] =
          0.299 * pic[i] + 0.587 * pic[i + 1] + 0.114 * pic[i + 2];
  bool ok = out.mode == mode;
  if (!ok)
    printf("FAIL %s: received %s\n", FormatName(mode),
           out.mode < 0 ? "nothing" : FormatName(out.mode));
  else {
    ok = Report(FormatName(mode), out, pic, narrow ? 18 : 14) &&
         out.call == "N0CALL/P";
    printf("     %.0f s\n", seconds);
  }
  return !ok;
}
