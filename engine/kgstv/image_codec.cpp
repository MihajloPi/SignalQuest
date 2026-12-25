// SPDX-License-Identifier: MIT
// KG-STV, ported from Open KG-STV (Python).
// Copyright (c) 2026 Open KG-STV contributors. MIT licence, see
// app/assets/licenses/open-kgstv.txt.
#include "kgstv/image_codec.h"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdlib>

#include "kgstv/jpeg_tables.h"

namespace kgstv {
namespace {

constexpr int kBlockSize = 8;
constexpr int kCoefficients = kBlockSize * kBlockSize;
constexpr size_t kMaxTileBits = 4095;
constexpr int kZeroRun = 0xF0;  // Sixteen zeros.

using Block = std::array<double, kCoefficients>;

struct HuffmanCode {
  int code = 0;
  int width = 0;  // Zero if the symbol has no code.
};

std::array<HuffmanCode, 256> MakeCodes(const HuffmanSpec& spec) {
  std::array<HuffmanCode, 256> codes;
  int code = 0;
  int position = 0;
  for (int width = 1; width <= 16; ++width) {
    for (int i = 0; i < spec.counts[width - 1]; ++i) {
      codes[spec.symbols[position++]] = {code++, width};
    }
    code <<= 1;
  }
  return codes;
}

struct Tables {
  int zigzag[kCoefficients];
  double cosine[kBlockSize][kBlockSize];  // [frequency][position]
  std::array<HuffmanCode, 256> dc[2];
  std::array<HuffmanCode, 256> ac[2];

  Tables() {
    int n = 0;
    for (int diagonal = 0; diagonal < 2 * kBlockSize - 1; ++diagonal) {
      for (int i = 0; i <= diagonal; ++i) {
        const int row = diagonal % 2 == 0 ? diagonal - i : i;
        const int column = diagonal - row;
        if (row >= kBlockSize || column >= kBlockSize) continue;
        zigzag[n++] = row * kBlockSize + column;
      }
    }
    for (int k = 0; k < kBlockSize; ++k) {
      for (int x = 0; x < kBlockSize; ++x) {
        cosine[k][x] = std::cos((2 * x + 1) * k * M_PI / 16) *
                       (k == 0 ? std::sqrt(0.125) : 0.5);
      }
    }
    for (int i = 0; i < 2; ++i) {
      dc[i] = MakeCodes(kDcTables[i]);
      ac[i] = MakeCodes(kAcTables[i]);
    }
  }
};

const Tables& GetTables() {
  static const Tables& tables = *new Tables;
  return tables;
}

class BitReader {
 public:
  explicit BitReader(const Bits& bits) : bits_(bits) {}

  int Read(int width) {
    int value = 0;
    while (width-- > 0) {
      if (position_ >= bits_.size()) {
        ok_ = false;
        return 0;
      }
      value = value * 2 + bits_[position_++];
    }
    return value;
  }

  int ReadSymbol(const HuffmanSpec& spec) {
    int code = 0;
    int first = 0;
    int position = 0;
    for (int width = 1; width <= 16; ++width) {
      code = code * 2 + Read(1);
      first <<= 1;
      const int count = spec.counts[width - 1];
      if (code - first < count) return spec.symbols[position + code - first];
      first += count;
      position += count;
    }
    ok_ = false;
    return 0;
  }

  // The top bit is set for positive values. JPEG does this differently.
  int ReadAmplitude(int width) {
    if (width == 0) return 0;
    const int value = Read(width);
    const int half = 1 << (width - 1);
    return value >= half ? value : -(value + half);
  }

  bool ok() const { return ok_; }
  bool at_end() const { return position_ == bits_.size(); }

 private:
  const Bits& bits_;
  size_t position_ = 0;
  bool ok_ = true;
};

bool DecodeBlock(BitReader* reader, int scale, int chroma, Block* block) {
  const Tables& tables = GetTables();
  Block coefficients = {};
  const auto store = [&](int position, int value) {
    coefficients[tables.zigzag[position]] =
        value * kQuantization[chroma][position] * kScales[scale];
  };
  const int dc_width = reader->ReadSymbol(kDcTables[chroma]);
  if (!reader->ok() || dc_width > 11) return false;
  store(0, reader->ReadAmplitude(dc_width));
  for (int position = 1; position < kCoefficients;) {
    const int symbol = reader->ReadSymbol(kAcTables[chroma]);
    if (!reader->ok()) return false;
    if (symbol == 0) break;
    if (symbol == kZeroRun) {
      position += 16;
      if (position > kCoefficients) return false;
      continue;
    }
    position += symbol >> 4;
    const int width = symbol & 15;
    if (position >= kCoefficients || width < 1 || width > 10) return false;
    store(position++, reader->ReadAmplitude(width));
  }
  if (!reader->ok()) return false;

  Block rows = {};
  for (int v = 0; v < kBlockSize; ++v) {
    for (int x = 0; x < kBlockSize; ++x) {
      for (int u = 0; u < kBlockSize; ++u) {
        rows[v * kBlockSize + x] +=
            coefficients[v * kBlockSize + u] * tables.cosine[u][x];
      }
    }
  }
  for (int y = 0; y < kBlockSize; ++y) {
    for (int x = 0; x < kBlockSize; ++x) {
      double sum = 128;
      for (int v = 0; v < kBlockSize; ++v) {
        sum += rows[v * kBlockSize + x] * tables.cosine[v][y];
      }
      (*block)[y * kBlockSize + x] = sum;
    }
  }
  return true;
}

void AppendBits(int value, int width, Bits* bits) {
  for (int i = width - 1; i >= 0; --i) bits->push_back((value >> i) & 1);
}

bool AppendValue(int value, int run, const std::array<HuffmanCode, 256>& codes,
                 Bits* bits) {
  int width = 0;
  while (std::abs(value) >> width) ++width;
  if (width > 15) return false;
  const HuffmanCode& code = codes[run * 16 + width];
  if (code.width == 0) return false;
  AppendBits(code.code, code.width, bits);
  if (width > 0) {
    AppendBits(value >= 0 ? value : -value - (1 << (width - 1)), width, bits);
  }
  return true;
}

bool EncodeBlock(const Block& block, int scale, int chroma, Bits* bits) {
  const Tables& tables = GetTables();
  Block rows = {};
  for (int y = 0; y < kBlockSize; ++y) {
    for (int u = 0; u < kBlockSize; ++u) {
      for (int x = 0; x < kBlockSize; ++x) {
        rows[y * kBlockSize + u] +=
            (block[y * kBlockSize + x] - 128) * tables.cosine[u][x];
      }
    }
  }
  int run = 0;
  for (int position = 0; position < kCoefficients; ++position) {
    const int v = tables.zigzag[position] / kBlockSize;
    const int u = tables.zigzag[position] % kBlockSize;
    double sum = 0;
    for (int y = 0; y < kBlockSize; ++y) {
      sum += rows[y * kBlockSize + u] * tables.cosine[v][y];
    }
    const int value = static_cast<int>(
        std::round(sum / (kQuantization[chroma][position] * kScales[scale])));
    if (position == 0) {
      if (!AppendValue(value, 0, tables.dc[chroma], bits)) return false;
    } else if (value == 0) {
      ++run;
    } else {
      for (; run >= 16; run -= 16) {
        const HuffmanCode& code = tables.ac[chroma][kZeroRun];
        AppendBits(code.code, code.width, bits);
      }
      if (!AppendValue(value, run, tables.ac[chroma], bits)) return false;
      run = 0;
    }
  }
  if (run > 0) {
    const HuffmanCode& end = tables.ac[chroma][0];
    AppendBits(end.code, end.width, bits);
  }
  return true;
}

uint8_t ToByte(double value) {
  return static_cast<uint8_t>(std::min(255.0, std::max(0.0, value)));
}

}  // namespace

bool DecodeTile(const Bits& bits, int scale, Tile* tile) {
  BitReader reader(bits);
  Block luma[4];
  Block chroma[2];
  for (Block& block : luma) {
    if (!DecodeBlock(&reader, scale, 0, &block)) return false;
  }
  for (Block& block : chroma) {
    if (!DecodeBlock(&reader, scale, 1, &block)) return false;
  }
  if (!reader.at_end()) return false;
  for (int y = 0; y < kTileSize; ++y) {
    for (int x = 0; x < kTileSize; ++x) {
      const double light = luma[y / 8 * 2 + x / 8][y % 8 * kBlockSize + x % 8];
      const int half = y / 2 * kBlockSize + x / 2;
      const double cb = chroma[0][half] - 128;
      const double cr = chroma[1][half] - 128;
      // KG-STV applies the usual transform to BGR instead of RGB.
      uint8_t* pixel = &(*tile)[(y * kTileSize + x) * 3];
      pixel[0] = ToByte(light + 1.772 * cb);
      pixel[1] = ToByte(light - 0.344136 * cb - 0.714136 * cr);
      pixel[2] = ToByte(light + 1.402 * cr);
    }
  }
  return true;
}

bool EncodeTile(const Tile& tile, int scale, Bits* bits) {
  Block luma[4];
  Block chroma[2] = {};
  for (int y = 0; y < kTileSize; ++y) {
    for (int x = 0; x < kTileSize; ++x) {
      const uint8_t* pixel = &tile[(y * kTileSize + x) * 3];
      const double red = pixel[0];
      const double green = pixel[1];
      const double blue = pixel[2];
      luma[y / 8 * 2 + x / 8][y % 8 * kBlockSize + x % 8] =
          0.114 * red + 0.587 * green + 0.299 * blue;
      const int half = y / 2 * kBlockSize + x / 2;
      chroma[0][half] +=
          (128 + 0.5 * red - 0.331264 * green - 0.168736 * blue) / 4;
      chroma[1][half] +=
          (128 - 0.081312 * red - 0.418688 * green + 0.5 * blue) / 4;
    }
  }
  bits->clear();
  for (const Block& block : luma) {
    if (!EncodeBlock(block, scale, 0, bits)) return false;
  }
  for (const Block& block : chroma) {
    if (!EncodeBlock(block, scale, 1, bits)) return false;
  }
  return bits->size() <= kMaxTileBits;
}

}  // namespace kgstv
