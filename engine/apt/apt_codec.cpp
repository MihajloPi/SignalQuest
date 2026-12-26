// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "apt/apt_codec.h"

#include <algorithm>
#include <cmath>
#include <utility>

namespace apt {
namespace {

constexpr double kSamplesPerWord = kSampleRate / kWordsPerSecond;
constexpr double kSamplesPerLine = kLineWords * kSamplesPerWord;

// The parts of a line, the same for both channels.
constexpr int kChannelWords = kLineWords / 2;
constexpr int kSyncWords = 39;
constexpr int kSpaceWords = 47;
constexpr int kVideoStart = kSyncWords + kSpaceWords;
constexpr int kTelemetryStart = kVideoStart + kChannelWidth;
constexpr int kChromaWidth = kChannelWidth / 2;

constexpr uint8_t kSyncLow = 11;
constexpr uint8_t kSyncHigh = 244;
constexpr uint8_t kColorSpace = 128;

// Leaves room for the overshoot at sharp edges.
constexpr double kAmplitude = 0.7;
constexpr int kInterpolationWords = 8;  // on each side

// The filter for SSB radios lets the lower sideband and a little of the upper
// one through, so that the carrier passes unchanged.
constexpr int kSsbTaps = 301;
constexpr double kSsbCutoffHz = 2540;
// Both carriers repeat after this many samples.
constexpr int kCarrierPeriod = 441;

constexpr float kSearchSmoothing = 0.25;
constexpr float kFoundMatch = 0.45;
constexpr float kGoodMatch = 0.3;
constexpr int kLinesToBegin = 6;
// The last ones of them show whether the picture is in color.
constexpr int kLinesToJudge = 3;
constexpr int kMaxMissedLines = 10;
// How much better the other way to find the brightness must be, and how soon.
constexpr float kBetterMatch = 0.04;
constexpr float kMatchSmoothing = 0.15;
// The demodulator still settles in the lines before the picture.
constexpr float kFirstMatchSmoothing = 0.5;
// The signal may have begun so many lines before it was found.
constexpr int kLinesBack = kLeadLines + 1;
// Echoes and noise can hide the first lines of a preamble.
constexpr int kMaxLateRows = kLeadLines + 4;

// Seven cycles of 1040 Hz for channel A, seven pulses of 832 Hz for channel B.
bool IsSyncHigh(int word, bool channel_b) {
  return channel_b ? word >= 4 && (word - 4) % 5 < 3
                   : word >= 4 && word < 32 && (word - 4) % 4 < 2;
}

uint8_t Clamp(double value) {
  return static_cast<uint8_t>(std::min(255.0, std::max(0.0, value + 0.5)));
}

double Luma(const uint8_t* rgb) {
  return 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2];
}

double Sinc(double x) {
  return std::abs(x) < 1e-9 ? 1 : std::sin(M_PI * x) / (M_PI * x);
}

// The calibration steps that the satellites send, each for eight lines. The
// last ones stand for temperatures and the number of the channel.
uint8_t Telemetry(int line, bool channel_b) {
  constexpr uint8_t kWedges[] = {31, 63,  95,  127, 159, 191, 223, 255,
                                 0,  105, 105, 105, 105, 120, 150};
  const int wedge = line / 8 % 16;
  if (wedge < 15) return kWedges[wedge];
  return channel_b ? 127 : 31;
}

/// The mean of the space after the sync pulses, without its edges.
float SpaceLevel(const std::vector<float>& words, bool channel_b) {
  constexpr int kEdge = 8;
  const int first = (channel_b ? kChannelWords : 0) + kSyncWords;
  float sum = 0;
  for (int i = kEdge; i < kSpaceWords - kEdge; ++i) sum += words[first + i];
  return sum / (kSpaceWords - 2 * kEdge);
}

/// Whether the space of channel B is between black and white, measured by the
/// synchronization pattern and the space of channel A in the same line.
bool HasGreySpace(const std::vector<float>& words) {
  float sync = 0;
  for (int i = 0; i < kSyncWords; ++i) sync += words[i] / kSyncWords;
  const float black = SpaceLevel(words, false);
  const float level = (SpaceLevel(words, true) - black) / (sync - black);
  constexpr float kMean =
      (14.0f * kSyncHigh + (kSyncWords - 14) * kSyncLow) / kSyncWords;
  return level > 80 / kMean && level < 176 / kMean;
}

// The preamble: the lines before the picture carry a strip of blocks in both
// channels, which tells what follows. The postamble after the picture tells the
// same to receivers that were turned on late. A bit is a striped and a black
// block for 1, a black and a striped one for 0. The stripes are a tone in the
// sidebands, so they also arrive when a second loudspeaker cancels the carrier.
//   4 bits  kMagic, or kMagicAfter in the postamble
//   2 bits  the Format
//   2 bits  width of the picture in quarters, less 1
//   4 bits  how many lines of the preamble or postamble follow
//   12 bits rows of the picture, or 0
//   8 bits  CRC of the 20 bits before
constexpr int kPreambleBits = 32;
constexpr int kBlockWords = 14;
constexpr uint32_t kMagic = 0b1011;
constexpr uint32_t kMagicAfter = 0b0100;
// 693 Hz, which neither sync pattern has.
constexpr int kStripeWords = 3;
constexpr int kMaxPreambleRows = (1 << 12) - 1;
static_assert(kLeadLines <= 16 && kTailLines <= 16);
static_assert(2 * kPreambleBits * kBlockWords <= kChannelWidth);

using Preamble = Receiver::Preamble;

uint32_t Crc8(uint32_t data) {
  uint32_t crc = 0xff;
  for (int bit = 19; bit >= 0; --bit) {
    const bool high = ((crc >> 7) ^ (data >> bit)) & 1;
    crc = (crc << 1 & 0xff) ^ (high ? 0x2f : 0);
  }
  return crc;
}

uint32_t PackPreamble(const Preamble& p) {
  const uint32_t data = static_cast<uint32_t>(p.about.format) << 18 |
                        (p.about.quarters - 1) << 16 | p.left << 12 |
                        (p.rows > kMaxPreambleRows ? 0 : p.rows);
  return (p.after ? kMagicAfter : kMagic) << 28 | data << 8 | Crc8(data);
}

/// How much brighter the first block of each bit is than the second.
void MeasureBlocks(const float* video, float* bits) {
  for (int i = 0; i < kPreambleBits; ++i) {
    const float* block = video + 2 * i * kBlockWords;
    // Whole stripes.
    for (int k = 1; k <= 4 * kStripeWords; ++k) {
      bits[i] += block[k] - block[k + kBlockWords];
    }
  }
}

bool UnpackPreamble(const float* bits, Preamble* p) {
  uint32_t code = 0;
  float sum = 0;
  float weakest = 1e30f;
  for (int i = 0; i < kPreambleBits; ++i) {
    code = code << 1 | (bits[i] > 0);
    sum += std::abs(bits[i]);
    weakest = std::min(weakest, std::abs(bits[i]));
  }
  const uint32_t data = code >> 8 & 0xfffff;
  // In a picture the blocks would not be equally strong.
  p->after = code >> 28 == kMagicAfter;
  if ((code >> 28 != kMagic && !p->after) || (code & 0xff) != Crc8(data) ||
      weakest < 0.2f * sum / kPreambleBits) {
    return false;
  }
  if (data >> 18 > static_cast<uint32_t>(Format::kWide)) return false;
  p->about.format = static_cast<Format>(data >> 18);
  p->about.quarters = (data >> 16 & 3) + 1;
  p->left = data >> 12 & 15;
  p->rows = data & kMaxPreambleRows;
  return p->left < (p->after ? kTailLines : kLeadLines);
}

/// Finds the preamble in either channel or in both together.
bool ReadPreamble(const std::vector<float>& words, Preamble* p) {
  float a[kPreambleBits] = {};
  float b[kPreambleBits] = {};
  float both[kPreambleBits];
  MeasureBlocks(&words[kVideoStart], a);
  MeasureBlocks(&words[kChannelWords + kVideoStart], b);
  for (int i = 0; i < kPreambleBits; ++i) both[i] = a[i] + b[i];
  return UnpackPreamble(both, p) || UnpackPreamble(a, p) ||
         UnpackPreamble(b, p);
}

}  // namespace

namespace {

struct Part {
  int first;
  int count;
};

/// The part of a picture that has its contents, in the middle.
Part Contents(int width, int quarters) {
  const int count = (width * quarters + 2) / 4;
  return {(width - count) / 2, count};
}

Part Visible(const Announcement& a, bool color) {
  const bool as_sent = a.quarters > 0 && color == (a.format == Format::kColor);
  if (as_sent) return Contents(PictureWidth(a.format), a.quarters);
  return {0, (color ? 1 : 2) * kChannelWidth};
}

}  // namespace

int RenderedWidth(const Announcement& a, bool color) {
  return Visible(a, color).count;
}

void RenderRow(const uint8_t* channels, const Announcement& a, bool color,
               uint8_t* rgb) {
  const Part part = Visible(a, color);
  if (!color) {
    for (int x = 0; x < part.count; ++x) {
      std::fill_n(rgb + 3 * x, 3, channels[part.first + x]);
    }
    return;
  }
  const uint8_t* blue = channels + kChannelWidth;
  const uint8_t* red = blue + kChromaWidth;
  for (int k = 0; k < part.count; ++k) {
    const int x = part.first + k;
    // The middle of color sample i is between the pixels 2i and 2i + 1.
    const float at =
        std::min(kChromaWidth - 1.0f, std::max(0.0f, (x - 0.5f) / 2));
    const int i = std::min(kChromaWidth - 2, static_cast<int>(at));
    const float fraction = at - i;
    const float cb = blue[i] + fraction * (blue[i + 1] - blue[i]) - kColorSpace;
    const float cr = red[i] + fraction * (red[i + 1] - red[i]) - kColorSpace;
    const float luma = channels[x];
    rgb[3 * k] = Clamp(luma + 1.402 * cr);
    rgb[3 * k + 1] = Clamp(luma - 0.344 * cb - 0.714 * cr);
    rgb[3 * k + 2] = Clamp(luma + 1.773 * cb);
  }
}

void Transmitter::Start(std::vector<uint8_t> rgb, Format format, bool ssb) {
  rgb_ = std::move(rgb);
  format_ = format;
  rows_ = static_cast<int>(rgb_.size() / (3 * PictureWidth(format)));
  // Narrow pictures have black margins.
  const int width = PictureWidth(format);
  int margin = width;
  for (int y = 0; y < rows_; ++y) {
    const uint8_t* row = &rgb_[3 * width * y];
    int x = 0;
    while (x < margin &&
           std::max({row[3 * x], row[3 * x + 1], row[3 * x + 2],
                     row[3 * (width - 1 - x)], row[3 * (width - 1 - x) + 1],
                     row[3 * (width - 1 - x) + 2]}) == 0) {
      ++x;
    }
    margin = x;
  }
  quarters_ = 1;
  while (Contents(width, quarters_).first > margin) ++quarters_;
  words_.assign(3 * kLineWords, 0);
  first_line_ = -1;
  for (int i = 0; i < 3; ++i) MakeLine(i - 1, &words_[i * kLineWords]);
  sample_ = 0;
  sample_count_ =
      std::llround((kLeadLines + rows_ + kTailLines) * kSamplesPerLine);
  taps_.clear();
  if (!ssb) return;
  double sum = 0;
  for (int i = 0; i < kSsbTaps; ++i) {
    const double x = i - (kSsbTaps - 1) / 2;
    const double window = 0.54 + 0.46 * std::cos(2 * M_PI * x / (kSsbTaps - 1));
    taps_.push_back(Sinc(2 * kSsbCutoffHz / kSampleRate * x) * window);
    sum += taps_.back();
  }
  for (float& tap : taps_) tap /= sum;
  past_.assign(kSsbTaps - 1, 0);
  sample_count_ += (kSsbTaps - 1) / 2;  // the delay of the filter
}

void Transmitter::MakeLine(int line, uint8_t* words) const {
  if (line < 0 || line >= kLeadLines + rows_ + kTailLines) {
    std::fill(words, words + kLineWords, 0);
    return;
  }
  const int row = line - kLeadLines;
  const uint8_t* pixels = row < 0 || row >= rows_
                              ? nullptr
                              : &rgb_[3 * PictureWidth(format_) * row];
  const bool is_color = format_ == Format::kColor;
  // Two black and two white lines mark each minute.
  const int minute = line % 120;
  for (const bool channel_b : {false, true}) {
    uint8_t* part = words + (channel_b ? kChannelWords : 0);
    for (int i = 0; i < kSyncWords; ++i) {
      part[i] = IsSyncHigh(i, channel_b) ? kSyncHigh : kSyncLow;
    }
    uint8_t space = channel_b ? 255 : 0;
    if (line >= 120 && minute < 4) space = minute < 2 ? 0 : 255;
    if (channel_b && is_color) space = kColorSpace;
    std::fill(part + kSyncWords, part + kVideoStart, space);

    uint8_t* video = part + kVideoStart;
    if (row < 0 || row >= rows_) {
      Preamble preamble;
      preamble.about = {format_, quarters_};
      preamble.after = row >= 0;
      preamble.left = preamble.after ? rows_ + kTailLines - 1 - row : -1 - row;
      preamble.rows = rows_;
      const uint32_t code = PackPreamble(preamble);
      std::fill(video, video + kChannelWidth, 0);
      for (int i = 0; i < kPreambleBits; ++i) {
        const bool one = code >> (kPreambleBits - 1 - i) & 1;
        uint8_t* block = video + (2 * i + !one) * kBlockWords;
        for (int k = 0; k < kBlockWords; ++k) {
          block[k] = k / kStripeWords % 2 == 0 ? 255 : 0;
        }
      }
    } else if (channel_b && is_color) {
      video[kChannelWidth - 1] = kColorSpace;
      for (int x = 0; x < kChromaWidth; ++x) {
        double cb = 0;
        double cr = 0;
        if (pixels != nullptr) {
          for (const uint8_t* p : {pixels + 6 * x, pixels + 6 * x + 3}) {
            const double luma = Luma(p);
            cb += 0.5 * 0.564 * (p[2] - luma);
            cr += 0.5 * 0.713 * (p[0] - luma);
          }
        }
        video[x] = Clamp(128 + cb);
        video[x + kChromaWidth] = Clamp(128 + cr);
      }
    } else {
      const int left =
          channel_b && format_ == Format::kWide ? kChannelWidth : 0;
      for (int x = 0; x < kChannelWidth; ++x) {
        video[x] = pixels == nullptr ? 0 : Clamp(Luma(pixels + 3 * (left + x)));
      }
    }
    std::fill(part + kTelemetryStart, part + kChannelWords,
              Telemetry(line, channel_b));
  }
}

int Transmitter::Read(double* samples, int count) {
  count = static_cast<int>(std::min<int64_t>(count, sample_count_ - sample_));
  const double carrier = taps_.empty() ? kCarrierHz : kSsbCarrierHz;
  for (int i = 0; i < count; ++i, ++sample_) {
    // The middle of a word is where its value is exact.
    const double word = sample_ / kSamplesPerWord - 0.5;
    const int line = static_cast<int>(std::floor(word / kLineWords));
    while (first_line_ + 1 < line) {
      std::copy(words_.begin() + kLineWords, words_.end(), words_.begin());
      ++first_line_;
      MakeLine(first_line_ + 2, &words_[2 * kLineWords]);
    }
    const double position =
        word - static_cast<double>(first_line_) * kLineWords;
    const int nearest = static_cast<int>(std::floor(position));
    double level = 0;
    for (int k = nearest - kInterpolationWords + 1;
         k <= nearest + kInterpolationWords; ++k) {
      if (k < 0 || k >= static_cast<int>(words_.size())) continue;
      const double x = position - k;
      const double window = std::cos(M_PI * x / (2 * kInterpolationWords));
      level += words_[k] * Sinc(x) * window * window;
    }
    samples[i] =
        kAmplitude * level / 255 *
        std::sin(2 * M_PI * carrier / kSampleRate * (sample_ % kCarrierPeriod));
  }
  if (taps_.empty()) return count;
  past_.insert(past_.end(), samples, samples + count);
  for (int i = 0; i < count; ++i) {
    samples[i] = dsp::DotProduct(&past_[i], taps_.data(), kSsbTaps);
  }
  past_.erase(past_.begin(), past_.begin() + count);
  return count;
}

double Transmitter::progress() const {
  return sample_count_ == 0 ? 0 : static_cast<double>(sample_) / sample_count_;
}

double Transmitter::scan() const {
  const double line = sample_ / kSamplesPerLine - kLeadLines;
  return line < 0 || rows_ == 0 ? -1 : std::min(1.0, line / rows_);
}

Receiver::Receiver(Sink* sink) : sink_(sink) { Reset(); }

void Receiver::Reset() {
  if (begun_) End();
  demodulator_.Reset();
  for (Level& level : levels_) {
    level = Level();
    level.matches.assign(static_cast<size_t>(kSamplesPerLine) + 8, 0);
  }
  used_ = 0;
  level_start_ = 0;
  search_ = 2;
  best_match_ = 0;
  locked_ = false;
  waiting_.clear();
  quality_ = 0;
  oldest_ = 0;
  announced_ = false;
}

void Receiver::Process(const double* samples, int count) {
  demodulator_.Process(samples, count, &levels_[0].samples,
                       &levels_[1].samples);
  if (!locked_) Search();
  while (locked_ &&
         level_start_ + static_cast<int64_t>(levels_[0].samples.size()) >
             line_start_ + line_samples_ * 1.02) {
    FollowLine();
  }
  // Before the current line only what the search and interpolation need.
  const int64_t needed =
      static_cast<int64_t>(locked_
                               ? line_start_
                               : search_ - (kLinesBack + 1) * kSamplesPerLine) -
      16;
  if (needed - level_start_ > 2048) {
    for (Level& level : levels_) {
      level.samples.erase(level.samples.begin(),
                          level.samples.begin() + (needed - level_start_));
    }
    level_start_ = needed;
  }
}

float Receiver::At(const Level& level, int64_t first, double position) {
  const std::vector<float>& y = level.samples;
  const double index = position - first;
  const int64_t i = static_cast<int64_t>(std::floor(index));
  if (i < 1 || i + 2 >= static_cast<int64_t>(y.size())) return 0;
  // A cubic curve through four samples.
  const float x = index - i;
  const float a = y[i - 1];
  const float b = y[i];
  const float c = y[i + 1];
  const float d = y[i + 2];
  return b + 0.5f * x *
                 (c - a +
                  x * (2 * a - 5 * b + 4 * c - d + x * (3 * (b - c) + d - a)));
}

float Receiver::MatchSync(const Level& level, double position,
                          bool channel_b) const {
  float words[kSyncWords];
  float mean = 0;
  for (int i = 0; i < kSyncWords; ++i) {
    words[i] = At(level, level_start_, position + (i + 0.5) * kSamplesPerWord);
    mean += words[i] / kSyncWords;
  }
  // The number of words that are high.
  const float pattern_mean = (channel_b ? 21.0f : 14.0f) / kSyncWords;
  float sum = 0;
  float energy = 0;
  float pattern_energy = 0;
  for (int i = 0; i < kSyncWords; ++i) {
    const float pattern = IsSyncHigh(i, channel_b) - pattern_mean;
    const float word = words[i] - mean;
    sum += pattern * word;
    energy += word * word;
    pattern_energy += pattern * pattern;
  }
  return sum / std::sqrt(energy * pattern_energy + 1e-20f);
}

float Receiver::MatchLine(const Level& level, double start,
                          double samples) const {
  return 0.5f * (MatchSync(level, start, false) +
                 MatchSync(level, start + samples / 2, true));
}

void Receiver::Search() {
  const int64_t end =
      level_start_ + static_cast<int64_t>(levels_[0].samples.size()) -
      static_cast<int64_t>(kSamplesPerLine / 2 + kSyncWords * kSamplesPerWord) -
      4;
  for (; search_ < end; ++search_) {
    // Echoes and noise hide the patterns of one line, but not of many.
    const int place = static_cast<int>(
        search_ - std::floor(search_ / kSamplesPerLine) * kSamplesPerLine);
    bool better = false;
    for (Level& level : levels_) {
      float& average = level.matches[place];
      average += kSearchSmoothing *
                 (MatchLine(level, search_, kSamplesPerLine) - average);
      if (average > kFoundMatch && average > best_match_) {
        best_match_ = average;
        best_start_ = search_;
        better = true;
      }
    }
    if (!better && best_match_ > 0 && search_ > best_start_ + 40) {
      // The pattern also fits a little when it is one of its cycles early.
      Lock(best_start_);
      return;
    }
  }
}

void Receiver::Lock(double start) {
  for (Level& level : levels_) {
    level.match = MatchLine(level, start, kSamplesPerLine);
    level.black = level.white = 0;
    level.darkest = level.brightest = 0;
  }
  used_ = levels_[1].match > levels_[0].match + kBetterMatch ? 1 : 0;
  // The lines that were needed to find the signal belong to it.
  double first = start;
  for (int back = 1, gap = 0; back <= kLinesBack && gap < 2; ++back, ++gap) {
    const double line = start - back * kSamplesPerLine;
    if (line < std::max<double>(oldest_, level_start_ + 2)) break;
    if (MatchLine(levels_[used_], line, kSamplesPerLine) > kGoodMatch) {
      first = line;
      gap = -1;
    }
  }
  locked_ = true;
  announced_ = done_ = false;
  skip_ = rows_ = 0;
  postamble_row_ = -1;
  tail_left_ = kTailLines;
  line_start_ = first;
  line_samples_ = kSamplesPerLine;
  missed_ = good_ = 0;
  fits_ = false;
  best_match_ = 0;
}

void Receiver::FollowLine() {
  double best = line_start_;
  float best_match = -1;
  for (double shift = -5; shift <= 5; shift += 0.25) {
    const float match =
        MatchLine(levels_[used_], line_start_ + shift, line_samples_);
    if (match > best_match) {
      best_match = match;
      best = line_start_ + shift;
    }
  }
  quality_ += 0.2 * (std::max(0.0f, best_match) - quality_);
  // Noise sometimes fits too, but rarely twice in a row.
  const bool fitted = fits_;
  fits_ = best_match > kGoodMatch;
  missed_ = fits_ && (fitted || good_ == 0) ? 0 : missed_ + 1;
  if (fits_) {
    ++good_;
    // The first lines may be off by a few samples; later ones only drift.
    const double error = best - line_start_;
    line_start_ += (good_ < 4 ? 0.7 : 0.25) * error;
    line_samples_ += 0.01 * error;
  }
  Choose(best);
  DecodeLine(line_start_);
  line_start_ += line_samples_;
  const bool false_alarm = !begun_ && missed_ > 4;
  if (done_) {
    missed_ = 0;
    // The lines after the picture must not begin another one.
    line_start_ += (tail_left_ + 1) * line_samples_;
    oldest_ = line_start_;
  }
  if (done_ || missed_ > kMaxMissedLines || false_alarm) {
    if (begun_) End();
    waiting_.clear();
    locked_ = false;
    quality_ = 0;
    search_ = static_cast<int64_t>(line_start_);
    for (Level& level : levels_) {
      std::fill(level.matches.begin(), level.matches.end(), 0);
    }
  }
}

void Receiver::Choose(double start) {
  const float smoothing =
      good_ <= kLeadLines ? kFirstMatchSmoothing : kMatchSmoothing;
  for (Level& level : levels_) {
    level.match +=
        smoothing * (MatchLine(level, start, line_samples_) - level.match);
  }
  const int other = 1 - used_;
  if (levels_[other].match > levels_[used_].match + kBetterMatch) used_ = other;
}

std::vector<float> Receiver::ReadWords(const Level& level, double start) const {
  std::vector<float> words(kLineWords);
  const double word_samples = line_samples_ / kLineWords;
  for (int i = 0; i < kLineWords; ++i) {
    words[i] = At(level, level_start_, start + (i + 0.5) * word_samples);
  }
  return words;
}

void Receiver::Calibrate(const std::vector<float>& words, Level* level) const {
  // Echoes and filters weaken the short pulses, but neither their mean nor
  // the space after them, which is black, or white for infrared pictures.
  float sync = 0;
  for (int i = 0; i < kSyncWords; ++i) sync += words[i] / kSyncWords;
  const float space = SpaceLevel(words, false);
  constexpr float kSyncMean =
      (14 * kSyncHigh + (kSyncWords - 14) * kSyncLow) / kSyncWords;
  const float unit = space < sync ? (sync - space) / kSyncMean
                                  : (space - sync) / (255 - kSyncMean);
  // The lines in which the demodulator settles are soon forgotten.
  const float weight =
      good_ <= kLeadLines ? std::max(0.3f, 1.0f / good_) : 0.12f;
  level->black += weight * (sync - kSyncMean * unit - level->black);
  level->white += weight * (sync + (255 - kSyncMean) * unit - level->white);
  std::vector<float> sorted(words.begin() + kVideoStart,
                            words.begin() + kTelemetryStart);
  sorted.insert(sorted.end(), words.begin() + kChannelWords + kVideoStart,
                words.begin() + kChannelWords + kTelemetryStart);
  const auto part = [&sorted](float of) {
    const auto at = sorted.begin() + static_cast<int>(of * sorted.size());
    std::nth_element(sorted.begin(), at, sorted.end());
    return *at;
  };
  level->darkest += weight * (part(0.03f) - level->darkest);
  level->brightest += weight * (part(0.97f) - level->brightest);
}

void Receiver::DecodeLine(double start) {
  std::vector<float> words;
  for (int i = 0; i < 2; ++i) {
    std::vector<float> read = ReadWords(levels_[i], start);
    if (fits_) Calibrate(read, &levels_[i]);
    if (i == used_) words = std::move(read);
  }
  // Where echoes weaken the synchronization more than the picture, that would
  // become black and white only.
  const Level& level = levels_[used_];
  const float black = std::min(level.black, level.darkest);
  const float scale =
      255 / std::max(1e-9f, std::max(level.white, level.brightest) - black);
  for (float& word : words) word = (word - black) * scale;
  Preamble preamble;
  const bool found = ReadPreamble(words, &preamble);
  if (found && preamble.after && FindPostamble(preamble)) return;
  if (found && !preamble.after && !announced_ && row_ < kMaxLateRows) {
    // What came before was noise or a part of the preamble.
    waiting_.clear();
    announced_ = true;
    skip_ = preamble.left;
    rows_ = preamble.rows;
    Begin(preamble.about);
    return;
  }
  if (begun_) {
    if (skip_ > 0) {
      --skip_;
      return;
    }
    Emit(words);
    done_ = rows_ > 0 && row_ == rows_;
    return;
  }
  waiting_.push_back(std::move(words));
  if (good_ < kLinesToBegin) return;
  // The space beside channel B is grey only in color pictures.
  // The first lines may be distorted.
  int grey = 0;
  for (size_t i = waiting_.size() - kLinesToJudge; i < waiting_.size(); ++i) {
    grey += HasGreySpace(waiting_[i]);
  }
  Begin({2 * grey > kLinesToJudge ? Format::kColor : Format::kMono, 0});
  for (const std::vector<float>& line : waiting_) Emit(line);
  waiting_.clear();
}

/// Whether the picture has ended.
bool Receiver::FindPostamble(const Preamble& p) {
  const int row = row_ - (kTailLines - 1 - p.left);
  if (begun_) {
    // Noise in a long picture must not end it, so two lines have to agree.
    const bool known = announced_ && p.about == about_;
    const bool agrees = row == postamble_row_ && p.rows == postamble_.rows &&
                        p.about == postamble_.about;
    postamble_ = p;
    postamble_row_ = row;
    if (row < 0 || !(known || agrees)) return false;
    row_ = row;
    about_ = p.about;
  }
  waiting_.clear();
  done_ = true;
  tail_left_ = p.left;
  return true;
}

void Receiver::Begin(const Announcement& a) {
  about_ = a;
  color_ = a.format == Format::kColor;
  begun_ = true;
  row_ = 0;
  sink_->PictureBegin(a);
}

void Receiver::Emit(const std::vector<float>& words) {
  float shift = 0;
  if (color_) {
    // The eye notices the smallest tint of what should be grey.
    const float space = SpaceLevel(words, true);
    grey_ += (row_ < 8 ? 1.0f / (row_ + 1) : 0.12f) * (space - grey_);
    shift = kColorSpace - grey_;
  }
  std::vector<uint8_t> channels(2 * kChannelWidth);
  for (int x = 0; x < kChannelWidth; ++x) {
    channels[x] = Clamp(words[kVideoStart + x]);
    channels[kChannelWidth + x] =
        Clamp(words[kChannelWords + kVideoStart + x] + shift);
  }
  sink_->PictureRow(row_++, channels);
}

void Receiver::End() {
  begun_ = false;
  const int rows = std::max(0, row_ - missed_);
  row_ = 0;
  // The last lines were noise after the end.
  sink_->PictureEnd(rows, about_);
}

}  // namespace apt
