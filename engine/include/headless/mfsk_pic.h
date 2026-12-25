// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Picture support for the headless MFSK modem, included by mfsk.cxx.
// Received pictures are forwarded to the engine, which also provides those to
// send.
#include "headless/engine.h"

picture *picRx = new picture(0, 0, 0, 0);
Fl_Double_Window *picRxWin = 0, *picTxWin = 0;
unsigned char *xmtpicbuff = 0;
int txSPP = 8;

static Fl_Button no_button_;
Fl_Button *btnpicTxSPP = &no_button_, *btnpicTxSendColor = &no_button_,
          *btnpicTxSendGrey = &no_button_, *btnpicTxSendAbort = &no_button_,
          *btnpicTxLoad = &no_button_, *btnpicTxClose = &no_button_;

static Fl_Double_Window rx_window_, tx_window_;

void createRxViewer() { picRxWin = &rx_window_; }
void createTxViewer() { picTxWin = &tx_window_; }
void showRxViewer(int W, int H) { headless::ImageBegin(W, H, true); }
void updateRxPic(unsigned char data, int pos) {
  headless::ImageByte(pos, data);
}
static int tx_bytes_sent = 0;
static int tx_bytes_per_row = 1;
static int tx_bytes_total = 1;
void updateTxPic(unsigned char) {
  if (++tx_bytes_sent % tx_bytes_per_row) return;
  const double part = tx_bytes_sent / (double)tx_bytes_total;
  headless::TransmitProgress(part, part < 1 ? part : -1);
}
void setpicture_link(mfsk *) {}
int load_image(const char *) { return 0; }

static mfsk *tx_modem = 0;
static const headless::RadiogramPicture *tx_picture = 0;

// As on the desktop, but in color or grey as the picture asks for. A friend of
// the modem.
void pic_TxSendColor() {
  mfsk *const modem = tx_modem;
  const headless::RadiogramPicture &picture = *tx_picture;
  const int width = picture.width, pixels = width * picture.height;
  const int bytes = pixels * (picture.color ? 3 : 1);
  const unsigned char *in = picture.rgb.data();
  delete[] xmtpicbuff;
  xmtpicbuff = new unsigned char[bytes];
  for (int i = 0; i < pixels; i++) {
    const unsigned char *rgb = in + 3 * i;
    if (picture.color) {
      const int row = i / width * width * 3;
      for (int c = 0; c < 3; c++)
        xmtpicbuff[row + c * width + i % width] = rgb[c];
    } else {
      xmtpicbuff[i] = (31 * rgb[0] + 61 * rgb[1] + 8 * rgb[2]) / 100;
    }
  }
  modem->TXspp = picture.samples_per_byte;
  char speed[4] = "";
  if (modem->TXspp != 8) snprintf(speed, sizeof(speed), "p%d", modem->TXspp);
  snprintf(modem->picheader, PICHEADER, "\nSending Pic:%dx%d%s%s;", width,
           picture.height, picture.color ? "C" : "", speed);
  modem->xmtbytes = bytes;
  modem->abortxmt = false;
  tx_bytes_sent = 0;
  tx_bytes_per_row = width * (picture.color ? 3 : 1);
  tx_bytes_total = bytes;
}

void pic_TxSendGrey() {}

namespace headless {
void LoadMfskPicture(modem *mfsk_modem, const RadiogramPicture &picture) {
  tx_modem = static_cast<mfsk *>(mfsk_modem);
  tx_picture = &picture;
  pic_TxSendColor();
  tx_picture = 0;
}
}  // namespace headless
