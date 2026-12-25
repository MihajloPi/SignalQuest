// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless counterpart of the desktop waterfall widget.
//
// It keeps the interface the modems use (carrier, sideband, power spectrum)
// and drops the drawing. The spectrum maths follows WFdisp::processFFT(), so
// AFC and squelch see the same numbers as on the desktop.
#ifndef FLDIGI_HEADLESS_WATERFALL_H_
#define FLDIGI_HEADLESS_WATERFALL_H_

#include <samplerate.h>

#include <complex>
#include <vector>

#include "fldigi-config.h"
#include "gfft.h"
#include "headless/fl_stubs.h"

enum {
  WF_FFT_RECTANGULAR,
  WF_FFT_BLACKMAN,
  WF_FFT_HAMMING,
  WF_FFT_HANNING,
  WF_FFT_TRIANGULAR
};
enum WFmode { WATERFALL, SPECTRUM, SCOPE, NUM_WF_MODES };
enum WFspeed { PAUSE = 0, FAST = 1, NORMAL = 2, SLOW = 4 };

#define WF_FFTLEN 8192
#define WF_SAMPLERATE 8000
#define WF_BLOCKSIZE 512

struct RGB {
  uchar R, G, B;
};
struct RGBI {
  uchar R, G, B, I;
};

class waterfall {
 public:
  waterfall();
  ~waterfall();

  enum {
    WF_NOP,
    WF_AFC_BW,
    WF_SIGNAL_SEARCH,
    WF_SQUELCH,
    WF_CARRIER,
    WF_MODEM,
    WF_SCROLL
  };

  // --- interface used by the modems ---
  int Carrier() const { return carrier_; }
  void Carrier(int f) { carrier_ = f; }
  int carrier() const { return carrier_; }
  void carrier(int f) { carrier_ = f; }
  void Bandwidth(int bw) { bandwidth_ = bw; }
  int Bandwidth() const { return bandwidth_; }
  bool USB() const { return usb_; }
  void USB(bool b) { usb_ = b; }
  bool Reverse() const { return reverse_; }
  void Reverse(bool b) { reverse_ = b; }
  unsigned long long rfcarrier() const { return rfc_; }
  void rfcarrier(unsigned long long f) { rfc_ = f; }
  void redraw_marker() {}
  double Pwr(int i) const;
  double powerDensity(double f0, double bw) const;
  double powerDensityMaximum(int bw_nb, const int (*bw)[2]) const;

  // --- interface used by the engine ---
  /// Feed received audio at the modem sample rate.
  /// Returns true when a new spectrum is available.
  bool process(const double *sig, int len, int samplerate);
  void reset();
  /// Power per Hz bin, 0 .. IMAGE_WIDTH - 1
  const std::vector<double> &spectrum() const { return pwr_; }
  double peak() const { return peak_; }

 private:
  bool fft();

  int carrier_, bandwidth_;
  bool usb_, reverse_;
  unsigned long long rfc_;
  double peak_;

  SRC_STATE *src_;
  std::vector<float> in_, out_;
  int pending_;
  std::vector<double> circ_, window_, pwr_;
  std::vector<std::complex<double> > work_;
  g_fft<double> *wfft_;
};

#endif  // FLDIGI_HEADLESS_WATERFALL_H_
