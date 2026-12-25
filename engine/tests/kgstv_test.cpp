// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// KG-STV without the rest of the engine.
//   kgstv_test --file <raw float32 mono 12000 Hz> [out.ppm]
//   kgstv_test --send <out.f32> <four level 0/1> <fec 0/1> <scale index>
//              [noise rms / amplitude = 0.2] [clock error ppm = 100]
// The first form prints what a recording contains. The second one also sends
// a test picture and a text, and writes the audio.
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <vector>

#include "kgstv/image_codec.h"
#include "kgstv/modem.h"

namespace {

constexpr int kWidth = 320;
constexpr int kHeight = 240;

struct Result {
  int good = 0;
  int bad = 0;
  int codec_errors = 0;
  int tiles = 0;
  int ends = 0;
  std::string callsign;
  std::string text;
  std::vector<uint8_t> rgb = std::vector<uint8_t>(kWidth * kHeight * 3);

  void Accept(const kgstv::Frame& frame) {
    const kgstv::Header& header = frame.header;
    if (header.command == kgstv::Command::kEnd) ++ends;
    if (!header.has_payload()) return;
    ++(frame.crc_ok ? good : bad);
    if (!frame.crc_ok) return;
    if (header.command == kgstv::Command::kCallsign) callsign = frame.Text();
    if (header.command == kgstv::Command::kText) text = frame.Text();
    if (header.command != kgstv::Command::kImage) return;
    kgstv::Tile tile;
    if (!kgstv::DecodeTile(frame.payload, header.scale, &tile)) {
      ++codec_errors;
      return;
    }
    ++tiles;
    for (int y = 0; y < 16; ++y) {
      memcpy(&rgb[((header.y * 16 + y) * kWidth + header.x * 16) * 3],
             &tile[y * 48], 48);
    }
  }

  void Print() const {
    printf(
        "good %d bad %d codec errors %d tiles %d ends %d call \"%s\" "
        "text \"%s\"\n",
        good, bad, codec_errors, tiles, ends, callsign.c_str(), text.c_str());
  }
};

void Feed(const std::vector<double>& samples, kgstv::Receiver* receiver) {
  for (size_t i = 0; i < samples.size(); i += 512) {
    receiver->Process(&samples[i], std::min<size_t>(512, samples.size() - i));
  }
  const std::vector<double> silence(kgstv::kSampleRate);
  receiver->Process(silence.data(), silence.size());
}

void Append(const std::vector<kgstv::Frame>& frames,
            std::vector<double>* samples) {
  kgstv::Transmitter transmitter;
  transmitter.Start(frames);
  samples->resize(samples->size() + kgstv::kSampleRate / 2);
  double buffer[1000];
  while (const int count = transmitter.Read(buffer, 1000)) {
    samples->insert(samples->end(), buffer, buffer + count);
  }
}

}  // namespace

int main(int argc, char** argv) {
  Result result;
  kgstv::Receiver receiver(
      [&result](const kgstv::Frame& frame) { result.Accept(frame); });
  std::vector<double> samples;
  if (argc > 2 && strcmp(argv[1], "--file") == 0) {
    FILE* file = fopen(argv[2], "rb");
    float sample;
    while (fread(&sample, sizeof(sample), 1, file) == 1) {
      samples.push_back(sample);
    }
    fclose(file);
    Feed(samples, &receiver);
    result.Print();
    if (argc > 3) {
      file = fopen(argv[3], "wb");
      fprintf(file, "P6 %d %d 255\n", kWidth, kHeight);
      fwrite(result.rgb.data(), 1, result.rgb.size(), file);
      fclose(file);
    }
    return 0;
  }
  if (argc < 6) return 2;
  const bool four_level = atoi(argv[3]);
  const bool fec = atoi(argv[4]);
  const int scale = atoi(argv[5]);
  const double noise = argc > 6 ? atof(argv[6]) : 0.2;
  const double ppm = argc > 7 ? atof(argv[7]) : 100;

  std::vector<uint8_t> picture(kWidth * kHeight * 3);
  for (int y = 0; y < kHeight; ++y) {
    for (int x = 0; x < kWidth; ++x) {
      uint8_t* pixel = &picture[(y * kWidth + x) * 3];
      const bool disc = std::hypot(x - 100, y - 160) < 40;
      pixel[0] = disc ? 230 : 60 + 150 * x / kWidth;
      pixel[1] = disc ? 60 : 60 + 150 * y / kHeight;
      pixel[2] = disc ? 40 : 200 - 150 * x / kWidth;
    }
  }
  Append(kgstv::MakeImageFrames(picture, "N0CALL", four_level, fec, scale),
         &samples);
  Append({kgstv::MakeTextFrame(kgstv::Command::kText, "N0CALL>Hello 73",
                               four_level, fec)},
         &samples);
  const double seconds = samples.size() / double{kgstv::kSampleRate};

  std::mt19937 generator(7);
  std::normal_distribution<double> gaussian;
  std::vector<double> received;
  for (double t = 0; t < samples.size() - 1; t += 1 + ppm * 1e-6) {
    const size_t i = t;
    received.push_back(0.3 *
                       (samples[i] + (t - i) * (samples[i + 1] - samples[i]) +
                        noise * gaussian(generator)));
  }
  FILE* file = fopen(argv[2], "wb");
  for (double value : received) {
    const float sample = value;
    fwrite(&sample, sizeof(sample), 1, file);
  }
  fclose(file);
  Feed(received, &receiver);
  double error = 0;
  for (size_t i = 0; i < picture.size(); ++i) {
    error += std::abs(picture[i] - result.rgb[i]);
  }
  error /= picture.size();
  const bool ok = result.tiles == 300 && result.bad == 0 && error < 6 &&
                  result.callsign == "N0CALL" &&
                  result.text == "N0CALL>Hello 73";
  printf("%s %s%s scale %.2f %.0f s, mean error %.1f, ", ok ? "PASS" : "FAIL",
         four_level ? "4L-FSK" : "MSK", fec ? "+FEC" : "",
         kgstv::kScales[scale], seconds, error);
  result.Print();
  return !ok;
}
