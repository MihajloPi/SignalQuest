// SPDX-License-Identifier: MIT
// KG-STV, ported from Open KG-STV (Python).
// Copyright (c) 2026 Open KG-STV contributors. MIT licence, see
// app/assets/licenses/open-kgstv.txt.
#include "kgstv/modem.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdlib>
#include <utility>

#include "kgstv/image_codec.h"

namespace kgstv {
namespace {

constexpr int kHilbertTaps = 63;
constexpr int kMaxSyncErrors = 6;
constexpr int kHeadSymbols = kSyncBits + kHeaderBits;
constexpr int kPhaseStates = 6;  // 200 Hz are 60 degrees per symbol.
constexpr int kPreambleBits = 256;
constexpr int kEndRepeats = 10;
constexpr int kCallsignRepeats = 5;
constexpr int kTilesPerCallsign = 10;
constexpr int kTrimSamples = 5 * kSampleRate;

double ToneFrequency(int tone) { return 1200 + 200 * tone; }

}  // namespace

Receiver::Receiver(FrameCallback on_frame) : on_frame_(std::move(on_frame)) {
  hilbert_.resize(kHilbertTaps);
  const int middle = kHilbertTaps / 2;
  for (int i = 0; i < kHilbertTaps; ++i) {
    const int n = i - middle;
    if (n % 2 == 0) continue;
    const double window = 0.54 + 0.46 * std::cos(M_PI * n / (middle + 1));
    hilbert_[i] = 2 / (M_PI * n) * window;
  }
  mixer_.resize(2 * kSampleRate);
  for (int i = 0; i < kSampleRate; ++i) {
    mixer_[2 * i] = std::polar(1.0, -2 * M_PI * 1200 * i / kSampleRate);
    mixer_[2 * i + 1] = std::polar(1.0, -2 * M_PI * 1800 * i / kSampleRate);
  }
  Reset();
}

void Receiver::Reset() {
  history_.assign(kHilbertTaps, 0);
  history_position_ = 0;
  analytic_.clear();
  soft_.clear();
  groups_.clear();
  base_ = 0;
  next_sync_ = 0;
  quality_ = 0;
}

void Receiver::Process(const double* samples, int count) {
  for (int i = 0; i < count; ++i) {
    ProcessSample(static_cast<float>(samples[i]));
  }
  FindSync();
  while (!groups_.empty() && DecodeGroup(groups_.front())) {
    groups_.pop_front();
  }
  // Forget what nothing refers to any more.
  int64_t needed = next_sync_;
  if (!groups_.empty()) {
    needed = std::min(needed, groups_.front().front().start);
  }
  const int64_t unused = needed - base_;
  if (unused > kTrimSamples) {
    analytic_.erase(analytic_.begin(), analytic_.begin() + unused);
    soft_.erase(soft_.begin(), soft_.begin() + unused);
    base_ = needed;
  }
}

void Receiver::ProcessSample(float sample) {
  history_[history_position_] = sample;
  history_position_ = (history_position_ + 1) % kHilbertTaps;
  // history_position_ is now the oldest sample.
  float imaginary = 0;
  for (int i = 0; i < kHilbertTaps; ++i) {
    imaginary += hilbert_[kHilbertTaps - 1 - i] *
                 history_[(history_position_ + i) % kHilbertTaps];
  }
  const float real =
      history_[(history_position_ + kHilbertTaps / 2) % kHilbertTaps];
  analytic_.emplace_back(real, imaginary);

  const int64_t first =
      static_cast<int64_t>(analytic_.size()) - kSamplesPerSymbol;
  if (first < 0) return;
  Complex low = 0;
  Complex high = 0;
  for (int i = 0; i < kSamplesPerSymbol; ++i) {
    const Complex& value = analytic_[first + i];
    const int64_t n = (base_ + first + i) % kSampleRate;
    low += value * mixer_[2 * n];
    high += value * mixer_[2 * n + 1];
  }
  const float low_power = std::norm(low);
  const float high_power = std::norm(high);
  soft_.push_back((high_power - low_power) / (high_power + low_power + 1e-20f));
}

void Receiver::FindSync() {
  const int64_t end = base_ + static_cast<int64_t>(soft_.size());
  for (; next_sync_ + (kSyncBits - 1) * kSamplesPerSymbol < end; ++next_sync_) {
    int errors = 0;
    float score = 0;
    for (int i = 0; i < kSyncBits && errors <= kMaxSyncErrors; ++i) {
      const float value = soft(next_sync_ + i * kSamplesPerSymbol);
      const float match = kSyncWord[i] == '1' ? value : -value;
      if (match <= 0) ++errors;
      score += match;
    }
    if (errors > kMaxSyncErrors) continue;
    if (groups_.empty() ||
        next_sync_ - groups_.back().back().start > kSamplesPerSymbol) {
      groups_.emplace_back();
    }
    groups_.back().push_back({next_sync_, score});
  }
}

bool Receiver::DecodeGroup(const std::vector<Candidate>& group) {
  // Wait for the end of the header, and for more candidates.
  const int64_t available = base_ + static_cast<int64_t>(soft_.size());
  if (group.back().start + kHeadSymbols * kSamplesPerSymbol >= available) {
    return false;
  }
  std::vector<Candidate> sorted = group;
  std::stable_sort(
      sorted.begin(), sorted.end(),
      [](const Candidate& a, const Candidate& b) { return a.score > b.score; });
  Frame best;
  bool found = false;
  for (const Candidate& candidate : sorted) {
    const int64_t header_start =
        candidate.start + kSyncBits * kSamplesPerSymbol;
    std::vector<float> coded(kHeaderBits);
    for (int i = 0; i < kHeaderBits; ++i) {
      coded[i] = soft(header_start + i * kSamplesPerSymbol);
    }
    Frame frame;
    if (!DecodeHeader(coded, &frame.header)) continue;
    const int64_t payload_start =
        candidate.start + kHeadSymbols * kSamplesPerSymbol;
    if (payload_start + frame.header.PayloadSymbols() * kSamplesPerSymbol >=
        available) {
      return false;
    }
    if (frame.header.has_payload()) {
      frame.crc_ok =
          DecodePayload(frame.header, candidate.start, &frame.payload);
    }
    if (!found || frame.crc_ok) best = frame;
    if (!found) quality_ = candidate.score / kSyncBits;
    found = true;
    if (frame.crc_ok) break;
  }
  if (found) on_frame_(best);
  return true;
}

bool Receiver::DecodePayload(const Header& header, int64_t start, Bits* bits) {
  const int64_t payload_start = start + kHeadSymbols * kSamplesPerSymbol;
  const int count = header.CodedPayloadBits();
  const auto decode = [&header, bits](std::vector<float> coded) {
    Dewhiten(&coded);
    if (header.fec) {
      *bits = ConvolutionDecode(coded);
    } else {
      bits->clear();
      for (float value : coded) bits->push_back(value > 0);
    }
    return CheckAndStripCrc(bits);
  };

  if (!header.four_level) {
    std::vector<float> coded(count);
    for (int i = 0; i < count; ++i) {
      coded[i] = soft(payload_start + i * kSamplesPerSymbol);
    }
    return decode(std::move(coded));
  }

  // The carrier phase at the start of the payload follows from the header,
  // whose symbols are known by now.
  Bits known;
  for (int i = 0; i < kSyncBits; ++i) known.push_back(kSyncWord[i] - '0');
  const Bits coded_header = EncodeHeader(header);
  known.insert(known.end(), coded_header.begin(), coded_header.end());
  double phase = 0;
  std::complex<double> sum = 0;
  int64_t n = start;
  for (uint8_t bit : known) {
    const double step = 2 * M_PI * ToneFrequency(3 * bit) / kSampleRate;
    for (int i = 0; i < kSamplesPerSymbol; ++i) {
      // The first sample of a symbol already has the new frequency.
      if (n > start) phase += step;
      sum += std::complex<double>(analytic(n++)) * std::polar(1.0, -phase);
    }
  }
  const double payload_phase =
      std::arg(sum) + phase + 2 * M_PI * ToneFrequency(0) / kSampleRate;
  for (double adjustment : {0.0, -M_PI / 12, M_PI / 12, -M_PI / 6, M_PI / 6}) {
    std::vector<float> coded = DecodeFourLevel(
        payload_start, header.PayloadSymbols(), payload_phase + adjustment);
    coded.resize(count);
    if (decode(std::move(coded))) return true;
  }
  return false;
}

// Finds the most likely tones, using that the phase is continuous. Returns
// two hard bits per symbol, as 1 and -1.
std::vector<float> Receiver::DecodeFourLevel(int64_t start, int count,
                                             double phase) {
  Complex tones[4][kSamplesPerSymbol];
  for (int tone = 0; tone < 4; ++tone) {
    for (int i = 0; i < kSamplesPerSymbol; ++i) {
      tones[tone][i] =
          std::polar(1.0, -2 * M_PI * ToneFrequency(tone) * i / kSampleRate);
    }
  }
  Complex rotations[kPhaseStates];
  for (int state = 0; state < kPhaseStates; ++state) {
    rotations[state] = std::polar(1.0, -(phase + state * M_PI / 3));
  }

  std::array<float, kPhaseStates> metrics = {};
  std::vector<std::array<uint8_t, kPhaseStates>> trace(count);
  for (int n = 0; n < count; ++n) {
    Complex correlations[4] = {};
    for (int tone = 0; tone < 4; ++tone) {
      for (int i = 0; i < kSamplesPerSymbol; ++i) {
        correlations[tone] +=
            analytic(start + n * kSamplesPerSymbol + i) * tones[tone][i];
      }
    }
    std::array<float, kPhaseStates> next;
    for (int state = 0; state < kPhaseStates; ++state) {
      for (int tone = 0; tone < 4; ++tone) {
        const int previous = (state - tone + kPhaseStates) % kPhaseStates;
        const float score = metrics[previous] +
                            std::real(correlations[tone] * rotations[previous]);
        if (tone == 0 || score > next[state]) {
          next[state] = score;
          trace[n][state] = tone;
        }
      }
    }
    metrics = next;
  }

  int state =
      std::max_element(metrics.begin(), metrics.end()) - metrics.begin();
  std::vector<float> bits(2 * count);
  for (int n = count - 1; n >= 0; --n) {
    const int tone = trace[n][state];
    bits[2 * n] = tone & 2 ? 1 : -1;
    bits[2 * n + 1] = tone & 1 ? 1 : -1;
    state = (state - tone + kPhaseStates) % kPhaseStates;
  }
  return bits;
}

void Transmitter::Start(const std::vector<Frame>& frames) {
  std::vector<Segment> segments(1);
  for (int i = 0; i < kPreambleBits; ++i) segments[0].bits.push_back(i & 1);
  segments[0].four_level = false;
  for (const Frame& frame : frames) AppendSegments(frame, &segments);
  for (int i = 0; i < kEndRepeats; ++i) {
    AppendSegments(MakeControlFrame(Command::kEnd), &segments);
  }
  tones_.clear();
  for (Segment& segment : segments) {
    if (!segment.four_level) {
      for (uint8_t bit : segment.bits) tones_.push_back(3 * bit);
      continue;
    }
    if (segment.bits.size() % 2 != 0) segment.bits.push_back(0);
    for (size_t i = 0; i < segment.bits.size(); i += 2) {
      tones_.push_back(2 * segment.bits[i] + segment.bits[i + 1]);
    }
  }
  position_ = 0;
  phase_ = 0;
}

int Transmitter::Read(double* samples, int count) {
  int n = 0;
  for (; n < count && position_ < tones_.size() * kSamplesPerSymbol;
       ++n, ++position_) {
    const int tone = tones_[position_ / kSamplesPerSymbol];
    phase_ = std::fmod(phase_ + 2 * M_PI * ToneFrequency(tone) / kSampleRate,
                       2 * M_PI);
    samples[n] = std::sin(phase_);
  }
  return n;
}

double Transmitter::progress() const {
  if (tones_.empty()) return 0;
  return static_cast<double>(position_) / (tones_.size() * kSamplesPerSymbol);
}

std::vector<Frame> MakeImageFrames(const std::vector<uint8_t>& rgb,
                                   const std::string& callsign, bool four_level,
                                   bool fec, int scale) {
  const Frame call =
      MakeTextFrame(Command::kCallsign, callsign, four_level, fec);
  std::vector<Frame> frames(kCallsignRepeats, call);
  for (int n = 0; n < kTilesX * kTilesY; ++n) {
    if (n % kTilesPerCallsign == 0) frames.push_back(call);
    Frame frame;
    frame.header.command = Command::kImage;
    frame.header.four_level = four_level;
    frame.header.fec = fec;
    frame.header.x = n % kTilesX;
    frame.header.y = n / kTilesX;
    Tile tile;
    for (int row = 0; row < kTileSize; ++row) {
      const int offset =
          ((frame.header.y * kTileSize + row) * kTilesX + frame.header.x) *
          kTileSize * 3;
      std::copy_n(&rgb[offset], kTileSize * 3, &tile[row * kTileSize * 3]);
    }
    // A very detailed tile may need a coarser scale than the others.
    frame.header.scale = scale;
    while (!EncodeTile(tile, frame.header.scale, &frame.payload) &&
           frame.header.scale < kScaleCount - 1) {
      ++frame.header.scale;
    }
    frame.header.size = frame.payload.size();
    frames.push_back(std::move(frame));
  }
  frames.push_back(call);
  return frames;
}

}  // namespace kgstv
