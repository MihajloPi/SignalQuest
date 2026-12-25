// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Picture support for the headless THOR modem, included by thor.cxx.
// Received pictures are forwarded to the engine; sending is not supported.
#include "headless/engine.h"

std::string thor::imageheader, thor::avatarheader;
int thor::IMAGEspp = THOR_IMAGESPP;

Fl_Double_Window *thorpicRxWin = 0, *thorpicTxWin = 0;

void thor_showRxViewer(char type) {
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
void thor_updateRxPic(unsigned char data, int pos) {
  headless::ImageByte(pos, data);
}
void thor_clear_avatar() { headless::ImageBegin(59, 74, true); }
void thor_update_avatar(unsigned char data, int pos) {
  headless::ImageByte(pos, data);
}
void thor_enableshift() {}

void thor::send_image() {}
void thor::send_avatar() {}
void thor::thor_send_avatar() {}
void thor::m_thor_send_avatar() {}
void thor::thor_send_image(std::string, bool) {}
