// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Sends APT pictures through noise and a sound card with another clock.
// apt_test --file <mono float samples, 11025 Hz> <out.ppm> decodes a recording.

#include <algorithm>
#include <cmath>
#include <complex>
#include <cstdio>
#include <cstring>
#include <random>
#include <vector>

#include "apt/apt_codec.h"

namespace {

class Picture : public apt::Receiver::Sink {
 public:
  void PictureBegin(int w) override {
    width = w;
    ++count;
    rgb.clear();
  }
  void PictureRow(int, const std::vector<uint8_t>& row) override {
    rgb.insert(rgb.end(), row.begin(), row.end());
  }
  void PictureEnd(int n) override { rows = n; }

  int width = 0, rows = 0, count = 0;
  std::vector<uint8_t> rgb;
};

void Save(const char* name, const Picture& p) {
  FILE* file = std::fopen(name, "wb");
  if (file == nullptr) return;
  std::fprintf(file, "P6 %d %d 255\n", p.width, p.rows);
  std::fwrite(p.rgb.data(), 3 * p.width, p.rows, file);
  std::fclose(file);
}

std::vector<uint8_t> TestPicture(int rows) {
  std::vector<uint8_t> rgb(3 * apt::kChannelWidth * rows);
  for (int y = 0; y < rows; ++y) {
    for (int x = 0; x < apt::kChannelWidth; ++x) {
      uint8_t* p = &rgb[3 * (y * apt::kChannelWidth + x)];
      p[0] = 40 + 170 * x / apt::kChannelWidth;
      p[1] = 40 + 170 * y / rows;
      p[2] = 128 + 80 * std::sin(x * 0.02) * std::cos(y * 0.05);
      if (std::hypot(x - 450, y - rows / 2) < 60) p[0] = 230, p[1] = p[2] = 30;
    }
  }
  return rgb;
}

/// What a mistuned SSB radio makes of the signal.
std::vector<double> ThroughSsb(const std::vector<double>& in, double offset) {
  constexpr int kHalf = 200;
  std::vector<std::complex<double>> taps;
  for (int k = -kHalf; k <= kHalf; ++k) {
    const double x = 2400.0 / apt::kSampleRate * k;  // 300 to 2700 Hz
    const double sinc = k == 0 ? 1 : std::sin(M_PI * x) / (M_PI * x);
    taps.push_back(std::polar(2 * 2400.0 / apt::kSampleRate * sinc *
                                  (0.54 + 0.46 * std::cos(M_PI * k / kHalf)),
                              2 * M_PI * 1500 / apt::kSampleRate * k));
  }
  std::vector<double> out(in.size());
  for (size_t i = kHalf; i + kHalf < in.size(); ++i) {
    std::complex<double> sum = 0;
    for (int k = -kHalf; k <= kHalf; ++k) sum += in[i - k] * taps[k + kHalf];
    out[i] = (sum * std::polar(1.0, 2 * M_PI * offset * i / apt::kSampleRate))
                 .real();
  }
  return out;
}

struct Channel {
  bool sent_ssb = false;  // what is sent
  bool ssb = false;       // the radio
  double offset = 0;
};

double Difference(const std::vector<uint8_t>& sent, const Picture& picture,
                  int lead, bool color) {
  double error = 0;
  int compared = 0;
  const int rows = sent.size() / (3 * apt::kChannelWidth);
  for (int y = 0; y < rows && y + lead < picture.rows; ++y) {
    for (int x = 0; x < apt::kChannelWidth; ++x) {
      const uint8_t* a = &sent[3 * (y * apt::kChannelWidth + x)];
      const uint8_t* b = &picture.rgb[3 * ((y + lead) * picture.width + x)];
      if (color) {
        for (int c = 0; c < 3; ++c) error += std::abs(a[c] - b[c]) / 3.0;
      } else {
        error += std::abs(0.299 * a[0] + 0.587 * a[1] + 0.114 * a[2] - b[0]);
      }
      ++compared;
    }
  }
  return error / std::max(1, compared);
}

bool Run(int rows, bool color, double noise, double ppm, double limit,
         Channel channel = Channel()) {
  const std::vector<uint8_t> sent = TestPicture(rows);
  apt::Transmitter transmitter;
  transmitter.Start(sent, color, channel.sent_ssb);
  std::vector<double> signal(9000, 0);  // Silence before it.
  double block[500];
  while (const int n = transmitter.Read(block, 500)) {
    signal.insert(signal.end(), block, block + n);
  }
  signal.resize(signal.size() + 8 * apt::kSampleRate);
  double peak = 0;
  for (double s : signal) peak = std::max(peak, std::abs(s));

  Picture picture;
  apt::Receiver receiver(&picture);
  std::mt19937 gen(5);
  std::normal_distribution<double> dist(0, 1);
  if (channel.ssb) {
    for (double& s : signal) s += noise * dist(gen);
    signal = ThroughSsb(signal, channel.offset);
  }
  std::vector<double> received;
  double offset = 0;
  for (double t = 8; t + 8 < signal.size(); t += 1 + ppm * 1e-6) {
    const int i = static_cast<int>(t);
    double sample = channel.ssb ? 0 : noise * dist(gen);
    for (int k = i - 7; k <= i + 8; ++k) {
      const double x = t - k;
      const double sinc =
          std::abs(x) < 1e-9 ? 1 : std::sin(M_PI * x) / M_PI / x;
      sample += signal[k] * sinc * std::pow(std::cos(M_PI * x / 16), 2);
    }
    received.push_back(0.3 * sample);
  }
  for (size_t i = 0; i < received.size(); i += 777) {
    receiver.Process(&received[i], std::min<int>(777, received.size() - i));
    if (i < 777 * 60) offset = receiver.offset_hz();
  }
  receiver.Reset();

  // Receivers may miss some of the black lines, but none of the picture.
  double error = 1e9;
  int first = 0;
  for (int lead = 0; lead <= apt::kLeadLines; ++lead) {
    const double e = Difference(sent, picture, lead, color);
    if (e < error) error = e, first = lead;
  }
  const bool ok = picture.count == 1 && error < limit && peak <= 1 &&
                  std::abs(picture.rows - rows - first) <= 3 &&
                  picture.width == (color ? 1 : 2) * apt::kChannelWidth;
  std::printf(
      "%s APT %s rows %d noise %.2f clock %+.0f ppm: %d x %d, pictures %d, "
      "mean error %.1f, peak %.2f%s%s, offset %.0f, found %.1f, lead %d\n",
      ok ? "PASS" : "FAIL", color ? "color" : "mono", rows, noise, ppm,
      picture.width, picture.rows, picture.count, error, peak,
      channel.sent_ssb ? ", sent as SSB" : "", channel.ssb ? ", SSB radio" : "",
      channel.offset, offset, first);
  if (const char* name = std::getenv("PPM")) Save(name, picture);
  return ok;
}

bool NoiseAlone() {
  Picture picture;
  apt::Receiver receiver(&picture);
  std::mt19937 gen(9);
  std::normal_distribution<double> dist(0, 0.2);
  std::vector<double> block(apt::kSampleRate);
  for (int second = 0; second < 900; ++second) {
    for (double& s : block) s = dist(gen);
    receiver.Process(block.data(), block.size());
  }
  std::printf("%s APT, 15 minutes of noise: %d pictures\n",
              picture.count == 0 ? "PASS" : "FAIL", picture.count);
  return picture.count == 0;
}

int DecodeFile(const char* in, const char* out) {
  FILE* file = std::fopen(in, "rb");
  if (file == nullptr) return 2;
  Picture picture;
  apt::Receiver receiver(&picture);
  float block[1024];
  while (const size_t n = std::fread(block, sizeof(float), 1024, file)) {
    const std::vector<double> samples(block, block + n);
    receiver.Process(samples.data(), n);
  }
  std::fclose(file);
  receiver.Reset();
  std::printf("%d x %d, pictures %d\n", picture.width, picture.rows,
              picture.count);
  if (picture.rows > 0) Save(out, picture);
  return picture.rows > 0 ? 0 : 1;
}

}  // namespace

int main(int argc, char** argv) {
  if (argc == 4 && std::strcmp(argv[1], "--file") == 0) {
    return DecodeFile(argv[2], argv[3]);
  }
  bool ok = NoiseAlone();
  for (const bool color : {false, true}) {
    ok &= Run(150, color, 0, 0, color ? 6 : 4);
    ok &= Run(400, color, 0.02, 80, color ? 12 : 8);
    ok &= Run(400, color, 0.02, -80, color ? 12 : 8);
    ok &= Run(150, color, 0.1, 0, color ? 50 : 36);  // strong noise
    ok &= Run(1500, color, 0.02, 30, color ? 12 : 8);
  }
  for (const bool color : {false, true}) {
    // Both kinds through SSB radios, and the one for SSB with FM.
    ok &= Run(150, color, 0, 0, color ? 8 : 6, {true, false, 0});
    for (const double offset : {0.0, 25.0, -40.0}) {
      ok &= Run(150, color, 0, 0, color ? 8 : 6, {true, true, offset});
    }
    ok &= Run(150, color, 0, 0, color ? 8 : 6, {false, true, 30});
    ok &= Run(400, color, 0.02, 50, color ? 14 : 10, {true, true, -20});
  }
  return ok ? 0 : 1;
}
