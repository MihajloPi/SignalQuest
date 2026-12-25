// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless counterpart of fldigi's wefax-pic.cxx: collects the received fax,
// keeps its margin at the left edge and forwards it to the engine.
#include <config.h>

#include <algorithm>
#include <cmath>
#include <vector>

#include "configuration.h"
#include "fl_digi.h"
#include "headless/engine.h"
#include "wefax-pic.h"
#include "wefax.h"

namespace {
const int kRowStep = 100;  // rows added at a time
int width = 1809, rows = 0;
int shift = 0;  // columns the image was moved to the right
int last_aligned = 0;
std::vector<unsigned char> image;  // grey, as received
}  // namespace

struct LPM_VALUES all_lpm_values[] = {
    {240, "240"}, {120, "120"}, {90, "90"}, {60, "60"}};

int wefax_pic::normalize_lpm(double lpm) {
  for (auto &v : all_lpm_values)
    if (fabs(lpm - v.m_value) < 3.0) return v.m_value;
  return 120;
}

static void PutPixel(int pos) {
  const int to = pos + shift;
  if (to < 0 || to >= width * rows) return;
  for (int c = 0; c < 3; c++) headless::ImageByte(3 * to + c, image[pos]);
}

// Same method as the desktop: the page margin is the darkest (sic) wide band.
static int MarginColumn(int row_end, int n) {
  const int kBand = 60;  // columns; 180 bytes on the desktop
  if (row_end * width > (int)image.size() || row_end < n) return 0;
  std::vector<int> avg(width, 0);
  for (int r = row_end - n; r < row_end; r++)
    for (int x = 0; x < width; x++) {
      const int from = r * width + x - shift;
      avg[x] += from >= 0 && from < (int)image.size() ? image[from] : 0;
    }
  int best = 0, best_sum = -1;
  for (int x = 0; x < width; x++) {
    int sum = 0;
    for (int i = 0; i < kBand; i++) sum += avg[(x + i) % width];
    if (best_sum < 0 || sum < best_sum) {
      best_sum = sum;
      best = x;
    }
  }
  if (best_sum / (kBand * n) > 40) return 0;
  if (best > width / 2) best -= width;
  return best + kBand / 2;
}

void wefax_pic::update_rx_pic_bw(unsigned char data, int pos) {
  pos /= 3;
  if (pos < 0) return;
  const int row = pos / width;
  if (row >= rows) {
    rows = row + kRowStep;
    headless::ImageResize(rows);
  }
  if (pos >= (int)image.size()) image.resize(pos + 1, 0);
  image[pos] = data;
  PutPixel(pos);

  if (progdefaults.wefax_autocenter && row != last_aligned &&
      row > progdefaults.wefax_auto_after &&
      row < progdefaults.wefax_align_stop &&
      row % progdefaults.wefax_align_rows == 0) {
    last_aligned = row;
    const int off = MarginColumn(row, progdefaults.wefax_align_rows);
    if (abs(off) > 3) {
      shift = (shift - off) % width;
      for (size_t i = 0; i < image.size(); i++) PutPixel(i);
    }
  }
}

void wefax_pic::skip_rx_phasing(bool) {
  image.clear();
  shift = last_aligned = 0;
  rows = kRowStep;
  headless::ImageBegin(width, rows);
}

void wefax_pic::resize_rx_viewer(int w) { width = w; }
// The last fax stays on display until the next one starts
void wefax_pic::abort_rx_viewer(void) {
  if (image.empty()) return;
  headless::ImageResize(image.size() / width + 1);
  image.clear();
}

// Called for each fax that passes the decoder's quality checks
void wefax_pic::save_image(const std::string &, const std::string &) {
  headless::ImageResize(image.size() / width + 1);
  headless::ImageDone();
}

void wefax_pic::set_rx_label(const std::string &) {}
void wefax_pic::set_manual(bool) {}
void wefax_pic::skip_rx_apt(void) {}
void wefax_pic::set_tx_pic(unsigned char, int, int, bool) {}
void wefax_pic::send_image(const std::string &) {}
void wefax_pic::restart_tx_viewer(void) {}
void wefax_pic::abort_tx_viewer(void) {}
void wefax_pic::setwefax_map_link(wefax *) {}
void wefax_pic::create_both(bool) {}
