// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Sends APT pictures through noise and a sound card with another clock.
// apt_test --file <mono float samples, 11025 Hz> <out.ppm> decodes a recording.

#include <algorithm>
#include <cmath>
#include <complex>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <random>
#include <vector>

#include "apt/apt_codec.h"

namespace {

class Picture : public apt::Receiver::Sink {
 public:
  void PictureBegin(const apt::Announcement& a) override {
    about = a;
    format = a.format;
    // With the margins.
    shown.format = a.format;
    width = apt::RenderedWidth(shown, format == apt::Format::kColor);
    ++count;
    rgb.clear();
    grey.clear();
  }
  void PictureRow(int, const std::vector<uint8_t>& channels) override {
    grey.insert(grey.end(), channels.begin(), channels.end());
    rgb.resize(rgb.size() + 3 * width);
    apt::RenderRow(channels.data(), shown, format == apt::Format::kColor,
                   &rgb[rgb.size() - 3 * width]);
  }
  void PictureEnd(int n, const apt::Announcement& a) override {
    rows = n;
    at_end = a;
  }

  apt::Announcement about, shown, at_end;
  apt::Format format = apt::Format::kMono;
  int width = 0, rows = 0, count = 0;
  std::vector<uint8_t> rgb, grey;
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

apt::Format FormatOf(bool color) {
  return color ? apt::Format::kColor : apt::Format::kMono;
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
  transmitter.Start(sent, FormatOf(color), channel.sent_ssb);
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

  const double error = Difference(sent, picture, 0, color);
  const bool ok = picture.count == 1 && error < limit && peak <= 1 &&
                  picture.rows == rows &&
                  picture.width == (color ? 1 : 2) * apt::kChannelWidth;
  std::printf(
      "%s APT %s rows %d noise %.2f clock %+.0f ppm: %d x %d, pictures %d, "
      "mean error %.1f, peak %.2f%s%s, offset %.0f, found %.1f\n",
      ok ? "PASS" : "FAIL", color ? "color" : "mono", rows, noise, ppm,
      picture.width, picture.rows, picture.count, error, peak,
      channel.sent_ssb ? ", sent as SSB" : "", channel.ssb ? ", SSB radio" : "",
      channel.offset, offset);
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

/// A microphone in a room hears voices and hum below the signal. They must not
/// make AM look like SSB, which lost the colors.
bool NoisyRoom(double strength) {
  constexpr int kRows = 120;
  apt::Transmitter transmitter;
  transmitter.Start(TestPicture(kRows), apt::Format::kColor, false);
  std::vector<double> signal(apt::kSampleRate, 0);
  double block[512];
  while (const int n = transmitter.Read(block, 512)) {
    signal.insert(signal.end(), block, block + n);
  }
  std::mt19937 gen(1);
  std::normal_distribution<double> dist(0, 1);
  std::vector<double> room(signal.size());
  double first = 0;
  double second = 0;
  double room_power = 0;
  double signal_power = 0;
  for (size_t i = 0; i < room.size(); ++i) {
    first += 0.12 * (dist(gen) - first);
    second += 0.12 * (first - second);
    room[i] = second;
    room_power += second * second;
    signal_power += signal[i] * signal[i];
  }
  const double gain = strength * std::sqrt(signal_power / room_power);
  for (size_t i = 0; i < room.size(); ++i) {
    signal[i] = 0.05 * (signal[i] + gain * room[i]);
  }
  Picture picture;
  apt::Receiver receiver(&picture);
  int single = 0;
  for (size_t i = 0; i + 512 <= signal.size(); i += 512) {
    receiver.Process(&signal[i], 512);
    single += receiver.single_sideband();
  }
  receiver.Reset();
  const double part = 512.0 * single / signal.size();
  const bool ok = picture.count == 1 && picture.width == apt::kChannelWidth &&
                  picture.rows >= kRows && part < 0.1;
  std::printf("%s APT, room noise %.1f: %d x %d, pictures %d, %.0f %% as SSB\n",
              ok ? "PASS" : "FAIL", strength, picture.width, picture.rows,
              picture.count, 100 * part);
  return ok;
}

/// The echoes of a room weaken some frequencies, here those of the upper
/// synchronization tones. The signal is not one for SSB because of that.
bool FadedTones() {
  constexpr int kRows = 100;
  const std::vector<uint8_t> sent = TestPicture(kRows);
  apt::Transmitter transmitter;
  transmitter.Start(sent, apt::Format::kColor, false);
  std::vector<double> signal(apt::kSampleRate, 0);
  double block[512];
  while (const int n = transmitter.Read(block, 512)) {
    signal.insert(signal.end(), block, block + n);
  }
  signal.resize(signal.size() + apt::kSampleRate, 0);
  // And part of the lower sideband, so that it is not enough alone.
  for (const double hz : {3200.0, 3340.0, 3480.0, 2100.0, 2230.0, 2350.0}) {
    const double angle = 2 * M_PI * hz / apt::kSampleRate;
    constexpr double kRadius = 0.88;
    double x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    for (double& x : signal) {
      const double y = x - 2 * std::cos(angle) * x1 + x2 +
                       2 * kRadius * std::cos(angle) * y1 -
                       kRadius * kRadius * y2;
      x2 = x1;
      x1 = x;
      y2 = y1;
      y1 = y;
      x = y;
    }
  }
  Picture picture;
  apt::Receiver receiver(&picture);
  for (size_t i = 0; i + 512 <= signal.size(); i += 512) {
    receiver.Process(&signal[i], 512);
  }
  receiver.Reset();
  // The brightness changes, but the shapes must not. 1 if they are the same.
  double likeness = 0;
  if (picture.count == 1 && picture.width == apt::kChannelWidth &&
      picture.rows == kRows) {
    double a = 0, b = 0, aa = 0, bb = 0, ab = 0;
    const double count = sent.size() / 3;
    for (size_t i = 1; i < sent.size(); i += 3) {  // green
      a += sent[i];
      b += picture.rgb[i];
      aa += sent[i] * sent[i];
      bb += picture.rgb[i] * picture.rgb[i];
      ab += sent[i] * picture.rgb[i];
    }
    likeness = (ab - a * b / count) /
               std::sqrt((aa - a * a / count) * (bb - b * b / count));
  }
  const bool ok = likeness > 0.9;
  std::printf("%s APT, faded tones: %d x %d, pictures %d, likeness %.2f\n",
              ok ? "PASS" : "FAIL", picture.width, picture.rows, picture.count,
              likeness);
  return ok;
}

/// The parts of a transmission that a receiver may have to do without.
enum class Loss {
  kNone,
  kCarrier,   // cancelled by a second loudspeaker, which hides the grey space
  kPreamble,  // the receiver was turned on later
  kBoth,      // and turned off before the postamble
};

/// Whether the receiver knows if the picture is in color, and where it begins
/// and ends.
bool Announcement(bool color, bool ssb, Loss loss) {
  constexpr int kRows = 100;
  const std::vector<uint8_t> sent = TestPicture(kRows);
  apt::Transmitter transmitter;
  transmitter.Start(sent, FormatOf(color), ssb);
  std::vector<double> signal(apt::kSampleRate, 0);
  double block[512];
  while (const int n = transmitter.Read(block, 512)) {
    signal.insert(signal.end(), block, block + n);
  }
  if (loss == Loss::kBoth) {
    signal.resize(signal.size() - apt::kTailLines * apt::kSampleRate / 2);
  }
  signal.resize(signal.size() + 10 * apt::kSampleRate);
  int lost = 0;
  if (loss == Loss::kPreamble || loss == Loss::kBoth) {
    // A second of silence, and half of one for each line.
    lost = 4;
    signal.erase(signal.begin(), signal.begin() + (2 + apt::kLeadLines + lost) *
                                                      apt::kSampleRate / 2);
  }
  if (loss == Loss::kCarrier) {
    // A narrow filter finds the carrier, and most of it is taken away.
    const double turn = 2 * M_PI *
                        (ssb ? apt::kSsbCarrierHz : apt::kCarrierHz) /
                        apt::kSampleRate;
    std::complex<double> carrier = 0;
    for (size_t i = 0; i < signal.size(); ++i) {
      const std::complex<double> phase = std::polar(1.0, turn * i);
      carrier += 0.03 * (signal[i] * std::conj(phase) - carrier);
      signal[i] -= 0.85 * 2 * (carrier * phase).real();
    }
  }
  std::mt19937 gen(3);
  std::normal_distribution<double> dist(0, 0.005);
  for (double& s : signal) s = 0.2 * (s + dist(gen));

  Picture picture;
  apt::Receiver receiver(&picture);
  for (size_t i = 0; i + 300 <= signal.size(); i += 300) {
    receiver.Process(&signal[i], 300);
  }
  receiver.Reset();
  const int width = (color ? 1 : 2) * apt::kChannelWidth;
  bool ok = picture.count == 1 && picture.width == width;
  double error = 0;
  const apt::Announcement all = {FormatOf(color), 4};
  ok &= picture.at_end == all || loss == Loss::kBoth;
  if (lost > 0) {
    // Without the end, noise can look like a few more lines.
    const int extra = picture.rows - (kRows - lost);
    ok &= extra >= -5 && extra <= (loss == Loss::kBoth ? 12 : 5);
  } else {
    ok &= picture.rows == kRows;
    error = Difference(sent, picture, 0, color);
    if (loss == Loss::kNone) ok &= error < 8;
  }
  const char* const names[] = {"nothing", "carrier", "preamble", "both ends"};
  std::printf("%s APT %s%s, lost %s: %d x %d, pictures %d, mean error %.1f\n",
              ok ? "PASS" : "FAIL", color ? "color" : "mono", ssb ? " SSB" : "",
              names[static_cast<int>(loss)], picture.width, picture.rows,
              picture.count, error);
  return ok;
}

/// A narrow picture is shown without its margins, and either way.
bool Rendering(int quarters) {
  constexpr int kRows = 40;
  constexpr int kWidth = apt::kChannelWidth;
  const int width = (kWidth * quarters + 2) / 4;
  const int margin = (kWidth - width) / 2;
  std::vector<uint8_t> sent = TestPicture(kRows);
  for (int y = 0; y < kRows; ++y) {
    uint8_t* row = &sent[3 * y * kWidth];
    std::fill(row, row + 3 * margin, 0);
    std::fill(row + 3 * (margin + width), row + 3 * kWidth, 0);
  }
  Picture picture;
  apt::Receiver receiver(&picture);
  apt::Transmitter transmitter;
  transmitter.Start(sent, apt::Format::kColor, false);
  double block[512];
  while (const int n = transmitter.Read(block, 512)) receiver.Process(block, n);
  receiver.Reset();
  const apt::Announcement about = picture.about;
  bool ok = picture.grey.size() == kRows * 2 * kWidth &&
            about.format == apt::Format::kColor && about.quarters == quarters &&
            apt::RenderedWidth(about, true) == width &&
            apt::RenderedWidth(about, false) == 2 * kWidth;
  std::vector<uint8_t> color(3 * width);
  std::vector<uint8_t> regular(6 * kWidth);
  for (int y = 0; ok && y < kRows; ++y) {
    const uint8_t* row = &picture.grey[y * 2 * kWidth];
    apt::RenderRow(row, about, true, color.data());
    apt::RenderRow(row, about, false, regular.data());
    ok &= std::equal(color.begin(), color.end(),
                     &picture.rgb[3 * (y * kWidth + margin)]) &&
          regular[3 * 1000 + 1] == row[1000];
  }
  std::printf("%s APT, both ways to show a picture of %d/4 width\n",
              ok ? "PASS" : "FAIL", quarters);
  return ok;
}

/// Twice as wide, with one half in each channel. The first rows must be as good
/// as the others.
bool Wide(bool ssb) {
  constexpr int kRows = 60;
  constexpr int kWidth = 2 * apt::kChannelWidth;
  std::vector<uint8_t> sent(3 * kWidth * kRows);
  for (int y = 0; y < kRows; ++y) {
    for (int x = 0; x < kWidth; ++x) {
      const uint8_t value = 40 + 170 * x / kWidth + 30 * std::sin(y * 0.2);
      std::fill_n(&sent[3 * (y * kWidth + x)], 3, value);
    }
  }
  apt::Transmitter transmitter;
  transmitter.Start(sent, apt::Format::kWide, ssb);
  Picture picture;
  apt::Receiver receiver(&picture);
  double block[512];
  while (const int n = transmitter.Read(block, 512)) receiver.Process(block, n);
  receiver.Reset();
  double error = 0, first_error = 0;
  constexpr size_t kFirst = 3 * kWidth * 12;
  const bool fits = picture.count == 1 && picture.rows == kRows &&
                    picture.format == apt::Format::kWide &&
                    picture.rgb.size() == sent.size();
  if (fits) {
    for (size_t i = 0; i < sent.size(); ++i) {
      const double difference = std::abs(sent[i] - picture.rgb[i]);
      error += difference / sent.size();
      if (i < kFirst) first_error += difference / kFirst;
    }
  }
  const bool ok = fits && error < 5 && first_error < 5;
  std::printf("%s APT wide%s: %d x %d, mean error %.1f, first rows %.1f\n",
              ok ? "PASS" : "FAIL", ssb ? " for SSB" : "", picture.width,
              picture.rows, error, first_error);
  return ok;
}

/// Without the preamble, only the end tells that a picture is wide and narrow.
bool LateWide() {
  constexpr int kRows = 60;
  constexpr int kWidth = 2 * apt::kChannelWidth;
  std::vector<uint8_t> sent(3 * kWidth * kRows);
  for (int y = 0; y < kRows; ++y) {
    for (int x = kWidth / 4; x < 3 * kWidth / 4; ++x) {
      std::fill_n(&sent[3 * (y * kWidth + x)], 3, 60 + 150 * x / kWidth);
    }
  }
  apt::Transmitter transmitter;
  transmitter.Start(sent, apt::Format::kWide, false);
  std::vector<double> signal;
  double block[512];
  while (const int n = transmitter.Read(block, 512)) {
    signal.insert(signal.end(), block, block + n);
  }
  const int skipped = (apt::kLeadLines + 10) * apt::kSampleRate / 2;
  Picture picture;
  apt::Receiver receiver(&picture);
  receiver.Process(&signal[skipped], signal.size() - skipped);
  receiver.Reset();
  const bool ok = picture.count == 1 && picture.about.quarters == 0 &&
                  picture.at_end.format == apt::Format::kWide &&
                  picture.at_end.quarters == 2 && picture.rows <= kRows - 10 &&
                  picture.rows >= kRows - 14;
  std::printf("%s APT wide without preamble: %d rows, format %d, quarters %d\n",
              ok ? "PASS" : "FAIL", picture.rows,
              static_cast<int>(picture.at_end.format), picture.at_end.quarters);
  return ok;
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
  std::vector<std::function<bool()>> tests = {
      NoiseAlone,
      FadedTones,
      LateWide,
      [] { return NoisyRoom(1); },
      [] { return NoisyRoom(2); },
  };
  for (const int quarters : {1, 2, 3, 4}) {
    tests.push_back([=] { return Rendering(quarters); });
  }
  for (const bool ssb : {false, true}) {
    tests.push_back([=] { return Wide(ssb); });
  }
  for (const bool color : {false, true}) {
    for (const bool ssb : {false, true}) {
      for (const Loss loss :
           {Loss::kNone, Loss::kCarrier, Loss::kPreamble, Loss::kBoth}) {
        // One sideband alone does not tell the phase of a missing carrier.
        if (ssb && loss == Loss::kCarrier) continue;
        tests.push_back([=] { return Announcement(color, ssb, loss); });
      }
    }
  }
  const auto run = [&tests](int rows, bool color, double noise, double ppm,
                            double limit, Channel channel) {
    tests.push_back(
        [=] { return Run(rows, color, noise, ppm, limit, channel); });
  };
  for (const bool color : {false, true}) {
    run(150, color, 0, 0, color ? 6 : 4, {});
    run(400, color, 0.02, 80, color ? 12 : 8, {});
    run(400, color, 0.02, -80, color ? 12 : 8, {});
    run(150, color, 0.1, 0, color ? 50 : 36, {});  // strong noise
    run(1500, color, 0.02, 30, color ? 12 : 8, {});
    // Both kinds through SSB radios, and the one for SSB with FM.
    run(150, color, 0, 0, color ? 8 : 6, {true, false, 0});
    for (const double offset : {0.0, 25.0, -40.0}) {
      run(150, color, 0, 0, color ? 8 : 6, {true, true, offset});
    }
    run(150, color, 0, 0, color ? 8 : 6, {false, true, 30});
    run(400, color, 0.02, 50, color ? 14 : 10, {true, true, -20});
  }
  // "apt_test 2 4" runs the second quarter of the tests.
  const int part = argc == 3 ? std::atoi(argv[1]) : 1;
  const int parts = argc == 3 ? std::atoi(argv[2]) : 1;
  if (parts < 1 || part < 1 || part > parts) return 2;
  bool ok = true;
  for (size_t i = part - 1; i < tests.size(); i += parts) ok &= tests[i]();
  return ok ? 0 : 1;
}
