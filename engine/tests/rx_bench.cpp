// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Measures the work of receiving a recorded signal.
//   rx_bench <mode id> <file of 32 bit floats> [seconds = 60] [noise = 0.02]
//            [auto]
// The file, for example from SAVE= of loopback, is repeated with noise for the
// given time. RSID is on, as in the app; "auto" also listens for pictures.
// Prints the processor time per second of signal, the memory, and a checksum
// of all that was received; RX_TEXT=1 prints the text too.
#include <sys/resource.h>
#include <time.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>

#include "configuration.h"
#include "headless/engine.h"

using namespace headless;

static double CpuSeconds() {
  timespec t;
  clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t);
  return t.tv_sec + t.tv_nsec * 1e-9;
}

static long PeakMemory() {  // KiB
  rusage usage;
  getrusage(RUSAGE_SELF, &usage);
  return usage.ru_maxrss;
}

struct Bench : AudioIO, Listener {
  std::vector<float> samples;
  size_t pos = 0;
  double begin = 0, end = 0;
  std::string text;
  uint32_t sum = 2166136261u;  // FNV-1a

  void Add(const void *data, size_t n) {
    const unsigned char *p = static_cast<const unsigned char *>(data);
    for (size_t i = 0; i < n; i++) sum = (sum ^ p[i]) * 16777619u;
  }
  size_t Read(float *b, size_t n, int) {
    if (!pos) begin = CpuSeconds();
    n = std::min(n, samples.size() - pos);
    if (!n) {
      if (!end) end = CpuSeconds();
      Quit();
      return 0;
    }
    memcpy(b, &samples[pos], n * sizeof(float));
    pos += n;
    return n;
  }
  void Write(const float *, size_t, int) {}
  void OnText(Text k, const std::string &s) {
    if (k != Text::kRx && k != Text::kCtrl) return;
    text += s;
    Add(s.data(), s.size());
  }
  void OnTextUndo(int n) {
    for (; n > 0 && !text.empty(); n--) {
      while (((unsigned char)text.back() & 0xC0) == 0x80) text.pop_back();
      text.pop_back();
    }
  }
  void OnImageByte(int, unsigned char v) { Add(&v, 1); }
  void OnImageBlock(int, const unsigned char *d, int n) { Add(d, n); }
  void OnRaster(const int *d, int n) { Add(d, n * sizeof(*d)); }
};

int main(int argc, char **argv) {
  if (argc < 3) return 2;
  const int mode = atoi(argv[1]);
  const double seconds = argc > 3 ? atof(argv[3]) : 60;
  const double noise = argc > 4 ? atof(argv[4]) : 0.02;
  std::vector<float> file;
  FILE *f = fopen(argv[2], "rb");
  if (!f) return 2;
  float block[4096];
  while (size_t n = fread(block, sizeof(float), 4096, f))
    file.insert(file.end(), block, block + n);
  fclose(f);
  if (file.empty()) return 2;

  Bench bench;
  const int rate = getenv("RATE") ? atoi(getenv("RATE")) : 8000;
  float peak = 1e-9f;
  for (float s : file) peak = std::max(peak, std::fabs(s));
  std::mt19937 gen(1234);
  std::normal_distribution<float> dist(0, 0.5 * noise);
  bench.samples.resize(seconds * rate);
  for (size_t i = 0; i < bench.samples.size(); i++)
    bench.samples[i] = 0.5f * file[i % file.size()] / peak + dist(gen);

  SetAudio(&bench);
  SetListener(&bench);
  Post([] { progdefaults.rsid = true; });
  SetMode(mode, 1500);
  if (argc > 5 && !strcmp(argv[5], "auto")) Post([] { WatchPictures(true); });
  Run();
  printf("%d cpu_ms_per_s %.3f peak_kib %ld chars %zu sum %08x\n", mode,
         1000 * (bench.end - bench.begin) / seconds, PeakMemory(),
         bench.text.size(), bench.sum);
  if (getenv("RX_TEXT")) printf("%s\n", bench.text.c_str());
  return 0;
}
