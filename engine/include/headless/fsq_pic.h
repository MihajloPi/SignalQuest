// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Picture and window support for the headless FSQ modem, included by fsq.cpp.
// Received text and pictures are forwarded to the engine. Undirected FSQ
// only: the automatic replies of directed mode would key the transmitter
// without the operator, so the functions that start them do nothing.
#include "headless/engine.h"

struct fsq_choice {
  int value() { return 0; }
};
struct fsq_text {
  void clear() {}
  void addstr(const std::string &) {}
  int nextChar() { return -1; }
};

static Fl_Double_Window *fsqpicTxWin = 0;
static fsq_choice fsq_choice_, *selfsqpicSize = &fsq_choice_,
                               *btn_SELCAL = &fsq_choice_;
static fsq_text fsq_text_, *fsq_tx_text = &fsq_text_,
                           *TransmitText = &fsq_text_;
struct FTextTX {
  static void clear(fsq_text *) {}
};

static void fsq_updateRxPic(unsigned char data, int pos) {
  headless::ImageByte(pos, data);
}
static void fsq_updateTxPic(unsigned char, int) {}
static void fsq_enableshift() {}
static void fsq_clear_rximage() {}
static void fsq_clear_tximage() {}
static void fsq_showRxViewer(int W, int H, char) {
  headless::ImageBegin(W, H, true);
}
static int fsqpic_TxGetPixel(int, int) { return 0; }

static void display_fsq_rx_text(std::string s, int style) {
  if (style == FTextBase::FSQ_UND && s != "<LF>")
    headless::EmitText(headless::Text::kRx, s);
}
static void display_fsq_mon_text(std::string, int) {}
static void write_fsq_que(std::string) {}
static void fsq_que_clear() {}
static void close_fsqMonitor() {}
static void enableSELCAL() {}
static void add_to_heard_list(std::string, std::string) {}
static void age_heard_list() {}
static const char *zshowtime() { return ztime(); }
void fsq_xmt(std::string);
static std::string heard_list() { return ""; }
