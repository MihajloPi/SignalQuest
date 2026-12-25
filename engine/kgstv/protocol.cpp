// SPDX-License-Identifier: MIT
// KG-STV, ported from Open KG-STV (Python).
// Copyright (c) 2026 Open KG-STV contributors. MIT licence, see
// app/assets/licenses/open-kgstv.txt.
#include "kgstv/protocol.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <limits>

namespace kgstv {

const double kScales[kScaleCount] = {0.07, 0.08, 0.09, 0.1, 0.2, 0.3, 0.4, 0.5,
                                     0.6,  0.8,  1.0,  1.2, 1.4, 1.6, 1.8, 2.0};
const char kSyncWord[] =
    "000011100001001000110110010110101110111100110001010100111111010";

namespace {

constexpr char kWhitening[] =
    "1110110011000100100111001111100100000100011010101001101101001010"
    "000101100001100101111111010110111011110001110100010101110000001";
constexpr int kWhiteningBits = sizeof(kWhitening) - 1;
constexpr int kCrcBits = 16;
constexpr int kStates = 64;
constexpr int kPolynomials[2] = {0155, 0117};

int Parity(int value) { return __builtin_popcount(value) & 1; }

void AppendBits(int value, int width, Bits* bits) {
  for (int i = width - 1; i >= 0; --i) bits->push_back((value >> i) & 1);
}

int Crc16(const uint8_t* bits, size_t count) {
  int crc = 0x1D0F;
  for (size_t i = 0; i < count; ++i) {
    const int feedback = (crc >> 15) ^ bits[i];
    crc = (crc << 1) & 0xFFFF;
    if (feedback) crc ^= 0x1021;
  }
  return crc;
}

void AppendCrc(Bits* bits) {
  AppendBits(Crc16(bits->data(), bits->size()), kCrcBits, bits);
}

void Whiten(Bits* bits) {
  for (size_t i = 0; i < bits->size(); ++i) {
    (*bits)[i] ^= kWhitening[i % kWhiteningBits] - '0';
  }
}

}  // namespace

bool Header::has_payload() const {
  return command != Command::kEnd && command != Command::kRequest &&
         command != Command::kAbort;
}

int Header::CodedPayloadBits() const {
  return has_payload() ? (size + kCrcBits) * (fec ? 2 : 1) : 0;
}

int Header::PayloadSymbols() const {
  const int bits = CodedPayloadBits();
  return four_level ? (bits + 1) / 2 : bits;
}

std::string Frame::Text() const {
  std::string text;
  for (size_t i = 0; i + 8 <= payload.size(); i += 8) {
    int byte = 0;
    for (size_t j = 0; j < 8; ++j) byte = byte * 2 + payload[i + j];
    text += static_cast<char>(byte);
  }
  return text;
}

Bits ConvolutionEncode(const Bits& bits) {
  Bits coded;
  coded.reserve(bits.size() * 2);
  int state = 0;
  for (uint8_t bit : bits) {
    state = ((state << 1) | bit) & 127;
    for (int polynomial : kPolynomials) {
      coded.push_back(Parity(state & polynomial));
    }
  }
  return coded;
}

Bits ConvolutionDecode(const std::vector<float>& soft) {
  const size_t count = soft.size() / 2;
  std::array<float, kStates> metrics;
  metrics.fill(std::numeric_limits<float>::infinity());
  metrics[0] = 0;
  // Bit s of an element: the predecessor of state s had its top bit set.
  std::vector<uint64_t> choices(count);
  for (size_t n = 0; n < count; ++n) {
    const float gain[4] = {
        -soft[2 * n] - soft[2 * n + 1], -soft[2 * n] + soft[2 * n + 1],
        soft[2 * n] - soft[2 * n + 1], soft[2 * n] + soft[2 * n + 1]};
    std::array<float, kStates> next;
    float lowest = std::numeric_limits<float>::infinity();
    uint64_t choice = 0;
    for (int state = 0; state < kStates; ++state) {
      float best = 0;
      for (int top = 0; top < 2; ++top) {
        const int reg = state | (top << 6);
        const int output =
            Parity(reg & kPolynomials[0]) * 2 + Parity(reg & kPolynomials[1]);
        const float cost = metrics[reg >> 1] - gain[output];
        if (top == 0 || cost < best) {
          best = cost;
          if (top == 1) choice |= uint64_t{1} << state;
        }
      }
      next[state] = best;
      lowest = std::min(lowest, best);
    }
    for (float& metric : next) metric -= lowest;
    metrics = next;
    choices[n] = choice;
  }
  int state =
      std::min_element(metrics.begin(), metrics.end()) - metrics.begin();
  Bits bits(count);
  for (size_t n = count; n-- > 0;) {
    bits[n] = state & 1;
    state = (state >> 1) | (((choices[n] >> state) & 1) << 5);
  }
  return bits;
}

void Dewhiten(std::vector<float>* soft) {
  for (size_t i = 0; i < soft->size(); ++i) {
    if (kWhitening[i % kWhiteningBits] == '1') (*soft)[i] = -(*soft)[i];
  }
}

bool CheckAndStripCrc(Bits* bits) {
  if (bits->size() < kCrcBits) return false;
  const size_t count = bits->size() - kCrcBits;
  int sent = 0;
  for (size_t i = count; i < bits->size(); ++i) sent = sent * 2 + (*bits)[i];
  bits->resize(count);
  return sent == Crc16(bits->data(), count);
}

Bits EncodeHeader(const Header& header) {
  Bits bits;
  AppendBits(0, 4, &bits);  // The protocol version.
  AppendBits(static_cast<int>(header.command), 4, &bits);
  AppendBits(header.fec, 1, &bits);
  AppendBits(header.four_level, 1, &bits);
  AppendBits(header.x, 6, &bits);
  AppendBits(header.y, 6, &bits);
  AppendBits(header.scale, 4, &bits);
  AppendBits(header.size, 12, &bits);
  AppendCrc(&bits);
  Bits coded = ConvolutionEncode(bits);
  Whiten(&coded);
  return coded;
}

bool DecodeHeader(std::vector<float> soft, Header* header) {
  Dewhiten(&soft);
  Bits bits = ConvolutionDecode(soft);
  if (!CheckAndStripCrc(&bits)) return false;
  size_t position = 0;
  const auto read = [&bits, &position](int width) {
    int value = 0;
    while (width-- > 0) value = value * 2 + bits[position++];
    return value;
  };
  const int version = read(4);
  const int command = read(4);
  header->command = static_cast<Command>(command);
  header->fec = read(1);
  header->four_level = read(1);
  header->x = read(6);
  header->y = read(6);
  header->scale = read(4);
  header->size = read(12);
  if (version != 0 || command > static_cast<int>(Command::kCallsign)) {
    return false;
  }
  switch (header->command) {
    case Command::kText:
    case Command::kCallsign:
      return header->size % 8 == 0;
    case Command::kEnd:
    case Command::kAbort:
      return header->size == 0;
    case Command::kRequest:
      return header->size == 0 && header->x < kTilesX && header->y < kTilesY;
    case Command::kImage:
    case Command::kRepair:
      return header->x < kTilesX && header->y < kTilesY;
  }
  return false;
}

void AppendSegments(const Frame& frame, std::vector<Segment>* segments) {
  Bits head;
  for (const char* bit = kSyncWord; *bit != '\0'; ++bit) {
    head.push_back(*bit - '0');
  }
  const Bits header = EncodeHeader(frame.header);
  head.insert(head.end(), header.begin(), header.end());
  segments->push_back({head, false});
  if (!frame.header.has_payload()) return;
  Bits data = frame.payload;
  AppendCrc(&data);
  if (frame.header.fec) data = ConvolutionEncode(data);
  Whiten(&data);
  segments->push_back({data, frame.header.four_level});
}

Frame MakeTextFrame(Command command, const std::string& text, bool four_level,
                    bool fec) {
  Frame frame;
  frame.header.command = command;
  frame.header.four_level = four_level;
  frame.header.fec = fec;
  for (char c : text.substr(0, kMaxTextBytes)) {
    AppendBits(static_cast<uint8_t>(c), 8, &frame.payload);
  }
  frame.header.size = frame.payload.size();
  return frame;
}

Frame MakeControlFrame(Command command) {
  Frame frame;
  frame.header.command = command;
  return frame;
}

}  // namespace kgstv
