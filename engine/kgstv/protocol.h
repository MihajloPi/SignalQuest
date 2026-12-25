// SPDX-License-Identifier: MIT
// KG-STV, ported from Open KG-STV (Python).
// Copyright (c) 2026 Open KG-STV contributors. MIT licence, see
// app/assets/licenses/open-kgstv.txt.
//
// Packets: a sync word, a coded header and an optional payload with a CRC.
#ifndef FLDIGI_HEADLESS_KGSTV_PROTOCOL_H_
#define FLDIGI_HEADLESS_KGSTV_PROTOCOL_H_

#include <cstdint>
#include <string>
#include <vector>

namespace kgstv {

// One bit per element, in transmission order.
using Bits = std::vector<uint8_t>;

constexpr int kBaud = 1200;
constexpr int kSyncBits = 63;
constexpr int kHeaderBits = 108;  // After coding.
constexpr int kTilesX = 20;
constexpr int kTilesY = 15;
constexpr int kTileSize = 16;
constexpr int kMaxTextBytes = 510;
constexpr int kScaleCount = 16;

// Compression factors of the image quality; larger is smaller and coarser.
extern const double kScales[kScaleCount];
extern const char kSyncWord[];

enum class Command {
  kText = 0,
  kImage = 1,
  kRepair = 2,
  kEnd = 3,
  kRequest = 4,
  kAbort = 5,
  kCallsign = 6,
};

struct Header {
  Command command = Command::kText;
  bool fec = false;         // The payload is convolutionally coded.
  bool four_level = false;  // The payload uses 4L-FSK instead of MSK.
  int x = 0;                // Tile column.
  int y = 0;                // Tile row.
  int scale = 10;           // Index into kScales.
  int size = 0;             // Payload bits, without the CRC.

  bool has_payload() const;
  // Payload bits on the air, including the CRC and the coding.
  int CodedPayloadBits() const;
  // Payload duration in symbols.
  int PayloadSymbols() const;
};

struct Frame {
  Header header;
  Bits payload;
  bool crc_ok = true;

  std::string Text() const;
};

// A run of bits that is sent with one modulation.
struct Segment {
  Bits bits;
  bool four_level;
};

Bits ConvolutionEncode(const Bits& bits);
// Viterbi decoder. Positive evidence means one, negative means zero.
Bits ConvolutionDecode(const std::vector<float>& soft);

// Reverses the whitening, which restarts with each segment.
void Dewhiten(std::vector<float>* soft);

// Removes the CRC. Returns false if it does not match.
bool CheckAndStripCrc(Bits* bits);

// The coded and whitened header, as it follows the sync word.
Bits EncodeHeader(const Header& header);
// Returns false if the header is damaged or not valid.
bool DecodeHeader(std::vector<float> soft, Header* header);

void AppendSegments(const Frame& frame, std::vector<Segment>* segments);

Frame MakeTextFrame(Command command, const std::string& text, bool four_level,
                    bool fec);
Frame MakeControlFrame(Command command);

}  // namespace kgstv

#endif  // FLDIGI_HEADLESS_KGSTV_PROTOCOL_H_
