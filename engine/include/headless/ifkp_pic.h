// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Picture support for the headless IFKP modem, included by ifkp.cxx.
// Received pictures are forwarded to the engine; sending is not supported.
#include "headless/engine.h"

std::string ifkp::imageheader, ifkp::avatarheader;

struct ifkp_choice {
  int value() { return 0; }
};
static ifkp_choice ifkp_choice_, *selifkppicSize = &ifkp_choice_;
static Fl_Double_Window ifkp_window_, *ifkppicTxWin = &ifkp_window_;

static void ifkp_showRxViewer(char type) {
  int w = 0, h = 0;
  switch (type) {
    case 'T':
    case 't':
      w = 59;
      h = 74;
      break;
    case 'S':
    case 's':
      w = 160;
      h = 120;
      break;
    case 'L':
    case 'l':
      w = 320;
      h = 240;
      break;
    case 'F':
    case 'V':
    case 'v':
      w = 640;
      h = 480;
      break;
    case 'P':
    case 'p':
      w = 240;
      h = 300;
      break;
    case 'M':
    case 'm':
      w = 120;
      h = 150;
      break;
    default:
      return;
  }
  headless::ImageBegin(w, h, true);
}
static void ifkp_updateRxPic(unsigned char data, int pos) {
  headless::ImageByte(pos, data);
}
static void ifkp_clear_avatar() { headless::ImageBegin(59, 74, true); }
static void ifkp_update_avatar(unsigned char data, int pos) {
  headless::ImageByte(pos, data);
}
static void ifkp_enableshift() {}
static void ifkp_clear_rximage() {}
static void ifkp_clear_tximage() {}
static void ifkp_updateTxPic(unsigned char, int) {}
static int ifkppic_TxGetPixel(int, int) { return 0; }
static int ifkp_get_avatar_pixel(int, int) { return 0; }
static void ifkp_deleteTxViewer() {}
static void ifkp_deleteRxViewer() {}
static void activate_ifkp_image_item(bool) {}
void ifkp::m_ifkp_send_avatar() {}
static void add_to_heard_list(std::string, std::string) {}
