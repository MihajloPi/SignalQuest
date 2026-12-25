// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Sends text with pictures and compares what is received.
//
//   radiogram_test                      all modes, with test pictures
//   radiogram_test --send MODE out.f32 text.txt picture.ppm...
//   radiogram_test --receive MODE in.f32 rate out    writes out.txt,
//   out1.ppm...
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <algorithm>
#include <cmath>
#include <fstream>
#include <functional>
#include <random>
#include <sstream>
#include <string>
#include <vector>

#include "configuration.h"
#include "headless/engine.h"

using namespace headless;

namespace {

struct Picture {
  int width, height;
  std::vector<unsigned char> rgb;
};

class Station : public AudioIO, public Listener {
 public:
  std::vector<float> signal;
  int rate = 8000;
  double noise = 0;
  std::string text;  // to send
  std::vector<RadiogramPicture> to_send;
  std::string received;
  std::vector<Picture> pictures;
  bool done = false;

  void Start(bool receive_only) { sent_ = receive_only; }

  size_t Read(float *out, size_t n, int sample_rate) override {
    if (!sent_) {
      std::fill(out, out + n, 0.0f);
      if (mode_ >= 0 && !transmitting_) {
        transmitting_ = true;
        TransmitRadiogram(text, to_send);
      }
      return n;
    }
    if (position_ >= signal.size() + 5 * sample_rate) {
      Quit();
      return 0;
    }
    for (size_t i = 0; i < n; i++, position_++) {
      out[i] = position_ < signal.size() ? signal[position_] : 0;
      out[i] += noise * normal_(random_);
    }
    return n;
  }
  void Write(const float *samples, size_t n, int sample_rate) override {
    rate = sample_rate;
    signal.insert(signal.end(), samples, samples + n);
  }
  void EndTx() override {
    sent_ = true;
    if (send_only) Quit();
  }
  bool send_only = false;

  void OnText(Text kind, const std::string &s) override {
    if (kind == Text::kRx) received += s;
  }
  void OnMode(int mode) override { mode_ = mode; }
  void OnImageBegin(int width, int height) override {
    current_ = {width, height,
                std::vector<unsigned char>(size_t(width) * height * 3)};
  }
  void OnImageByte(int position, unsigned char value) override {
    if (position >= 0 && size_t(position) < current_.rgb.size())
      current_.rgb[position] = value;
  }
  void OnImageDone(ImageSource) override { pictures.push_back(current_); }

 private:
  bool sent_ = false, transmitting_ = false;
  int mode_ = -1;
  size_t position_ = 0;
  Picture current_;
  std::mt19937 random_{1};
  std::normal_distribution<float> normal_{0, 1};
};

std::vector<unsigned char> TestPicture(int width, int height) {
  std::vector<unsigned char> rgb;
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      rgb.push_back(255 * x / width);
      rgb.push_back(255 * y / height);
      rgb.push_back((x / 8 + y / 8) % 2 ? 200 : 60);
    }
  }
  return rgb;
}

double Difference(const Picture &a, const RadiogramPicture &b) {
  if (a.width != b.width || a.height != b.height) return 255;
  double sum = 0;
  for (size_t i = 0; i < a.rgb.size(); i++) {
    const unsigned char *p = &b.rgb[i / 3 * 3];
    const int want =
        b.color ? p[i % 3] : (31 * p[0] + 61 * p[1] + 8 * p[2]) / 100;
    sum += std::abs(a.rgb[i] - want);
  }
  return sum / a.rgb.size();
}

int FindMode(const char *name) {
  for (const ModeInfo &m : Modes())
    if (!strcmp(m.name, name)) return m.id;
  fprintf(stderr, "no mode %s\n", name);
  exit(2);
}

bool TestMode(const char *name, int samples_per_byte) {
  Station station;
  const std::string first = "Before the pictures, 0123456789.";
  const std::string between = "Between the pictures.";
  const std::string last = "After the pictures: the quick brown fox.";
  station.text = first + "\n\x05\n" + between + "\n\x05\n" + last + "\n";
  station.to_send = {{60, 40, true, samples_per_byte, TestPicture(60, 40)},
                     {48, 64, false, samples_per_byte, TestPicture(48, 64)}};
  station.noise = 0.01;
  SetAudio(&station);
  SetListener(&station);
  SetMode(FindMode(name), 1500);
  Run();
  bool ok = station.pictures.size() == 2;
  for (const std::string &s : {first, between, last})
    ok = ok && station.received.find(s) != std::string::npos;
  std::string errors;
  for (size_t i = 0; i < station.pictures.size() && i < 2; i++) {
    const double difference =
        Difference(station.pictures[i], station.to_send[i]);
    errors += " " + std::to_string(difference);
    // The fastest speed blurs the picture.
    ok = ok && difference < (samples_per_byte == 2 ? 35 : 20);
  }
  printf("%s %s, %d samples per byte: %zu pictures, mean errors%s\n",
         ok ? "PASS" : "FAIL", name, samples_per_byte, station.pictures.size(),
         errors.c_str());
  if (!ok) printf("  received: %s\n", station.received.c_str());
  fflush(stdout);
  return ok;
}

int Send(int argc, char **argv) {
  Station station;
  std::ifstream file(argv[4]);
  std::stringstream text;
  text << file.rdbuf();
  station.text = text.str();
  for (int i = 5; i < argc; i++) {
    RadiogramPicture p{0, 0, true, 8, {}};
    FILE *ppm = fopen(argv[i], "rb");
    if (!ppm || fscanf(ppm, "P6 %d %d 255", &p.width, &p.height) != 2) return 2;
    fgetc(ppm);
    p.rgb.resize(size_t(p.width) * p.height * 3);
    if (fread(p.rgb.data(), 1, p.rgb.size(), ppm) != p.rgb.size()) return 2;
    fclose(ppm);
    station.to_send.push_back(p);
  }
  station.send_only = true;
  Post([] { progdefaults.TransmitRSid = true; });
  SetAudio(&station);
  SetListener(&station);
  SetMode(FindMode(argv[2]), 1500);
  Run();
  FILE *out = fopen(argv[3], "wb");
  if (!out) return 2;
  fwrite(station.signal.data(), sizeof(float), station.signal.size(), out);
  fclose(out);
  printf("%d Hz, %.1f s\n", station.rate,
         station.signal.size() / double(station.rate));
  return 0;
}

int ReceiveFile(char **argv) {
  Station station;
  FILE *in = fopen(argv[3], "rb");
  if (!in) return 2;
  float buffer[4096];
  size_t n;
  while ((n = fread(buffer, sizeof(float), 4096, in)) > 0)
    station.signal.insert(station.signal.end(), buffer, buffer + n);
  fclose(in);
  station.Start(true);
  Post([] { progdefaults.rsid = true; });
  SetAudio(&station);
  SetListener(&station);
  SetMode(FindMode(argv[2]), 1500);
  Run();
  const std::string prefix = argv[5];
  std::ofstream(prefix + ".txt") << station.received;
  for (size_t i = 0; i < station.pictures.size(); i++) {
    const Picture &p = station.pictures[i];
    std::ofstream out(prefix + std::to_string(i + 1) + ".ppm",
                      std::ios::binary);
    out << "P6 " << p.width << " " << p.height << " 255\n";
    out.write(reinterpret_cast<const char *>(p.rgb.data()), p.rgb.size());
  }
  printf("%zu pictures\n%s\n", station.pictures.size(),
         station.received.c_str());
  return 0;
}

}  // namespace

int main(int argc, char **argv) {
  if (argc >= 5 && !strcmp(argv[1], "--send")) _Exit(Send(argc, argv));
  if (argc == 6 && !strcmp(argv[1], "--receive")) {
    const int result = ReceiveFile(argv);
    fflush(stdout);
    _Exit(result);
  }
  if (argc == 4 && !strcmp(argv[1], "--one"))
    _Exit(TestMode(argv[2], atoi(argv[3])) ? 0 : 1);
  // Each in a process of its own, because the engine runs only once.
  bool ok = true;
  for (const char *name : {"MFSK-16", "MFSK-32", "MFSK-64", "MFSK-128"}) {
    for (int samples : {8, 4, 2}) {
      const std::string command = std::string(argv[0]) + " --one " + name +
                                  " " + std::to_string(samples);
      ok = system(command.c_str()) == 0 && ok;
    }
  }
  return ok ? 0 : 1;
}
