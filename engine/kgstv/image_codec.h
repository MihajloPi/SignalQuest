// SPDX-License-Identifier: MIT
// KG-STV, ported from Open KG-STV (Python).
// Copyright (c) 2026 Open KG-STV contributors. MIT licence, see
// app/assets/licenses/open-kgstv.txt.
//
// Pictures: 20 x 15 independently coded tiles of 16 x 16 pixels.
#ifndef FLDIGI_HEADLESS_KGSTV_IMAGE_CODEC_H_
#define FLDIGI_HEADLESS_KGSTV_IMAGE_CODEC_H_

#include <array>
#include <cstdint>

#include "kgstv/protocol.h"

namespace kgstv {

// RGB, row by row.
using Tile = std::array<uint8_t, kTileSize * kTileSize * 3>;

// Returns false if the data is damaged.
bool DecodeTile(const Bits& bits, int scale, Tile* tile);

// Returns false if the tile does not fit into a packet at this scale.
bool EncodeTile(const Tile& tile, int scale, Bits* bits);

}  // namespace kgstv

#endif  // FLDIGI_HEADLESS_KGSTV_IMAGE_CODEC_H_
