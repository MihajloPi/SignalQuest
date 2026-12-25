// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Spectrum computation for the headless core; see headless/waterfall.h.
#include "headless/waterfall.h"

#include <config.h>

#include <algorithm>
#include <cmath>
#include <stdexcept>

#include "configuration.h"
#include "dsp/kernels.h"
#include "misc.h"

int IMAGE_WIDTH = DEFAULT_IMAGE_WIDTH;

waterfall::waterfall()
    : carrier_(1500),
      bandwidth_(0),
      usb_(true),
      reverse_(false),
      rfc_(0),
      peak_(0),
      src_(0),
      in_(8192),
      out_(8 * WF_BLOCKSIZE),
      pending_(0),
      circ_(WF_FFTLEN),
      window_(WF_FFTLEN),
      pwr_(IMAGE_WIDTH),
      work_(WF_FFTLEN) {
  int err = 0;
  src_ = src_new(SRC_SINC_FASTEST, 1, &err);
  if (!src_) throw std::runtime_error(src_strerror(err));
  wfft_ = new g_fft<double>(WF_FFTLEN);
  BlackmanWindow(&window_[0], WF_FFTLEN);
  for (double &w : window_) w *= 2.0 / WF_FFTLEN;
}

waterfall::~waterfall() {
  src_delete(src_);
  delete wfft_;
}

void waterfall::reset() {
  src_reset(src_);
  pending_ = 0;
  std::fill(circ_.begin(), circ_.end(), 0.0);
  std::fill(pwr_.begin(), pwr_.end(), 0.0);
}

double waterfall::Pwr(int i) const {
  return (i > 0 && i < IMAGE_WIDTH) ? pwr_[i] : 0.0;
}

double waterfall::powerDensity(double f0, double bw) const {
  int lo = (int)(f0 - bw / 2), hi = (int)(f0 + bw / 2);
  if (lo < 0 || hi >= IMAGE_WIDTH) return 0.0;
  double sum = 0.0;
  for (int i = lo; i <= hi; i++) sum += pwr_[i];
  return sum / (bw + 1);
}

bool waterfall::process(const double *sig, int len, int samplerate) {
  bool updated = false;
  double peak = 0;
  while (len > 0) {
    int n = std::min<int>(len, WF_BLOCKSIZE);
    for (int i = 0; i < n; i++) {
      in_[i] = sig[i];
      peak = std::max(peak, fabs(sig[i]));
    }
    sig += n;
    len -= n;

    SRC_DATA d;
    d.data_in = &in_[0];
    d.input_frames = n;
    d.src_ratio = (double)WF_SAMPLERATE / samplerate;
    d.end_of_input = 0;
    while (true) {
      d.data_out = &out_[pending_];
      d.output_frames = out_.size() - pending_;
      if (src_process(src_, &d)) return updated;
      pending_ += d.output_frames_gen;
      while (pending_ >= WF_BLOCKSIZE) {
        updated = fft();
        std::copy(out_.begin() + WF_BLOCKSIZE, out_.begin() + pending_,
                  out_.begin());
        pending_ -= WF_BLOCKSIZE;
      }
      d.data_in += d.input_frames_used;
      d.input_frames -= d.input_frames_used;
      if (d.input_frames <= 0) break;
      if (!d.input_frames_used && !d.output_frames_gen) break;
    }
  }
  peak_ = peak;
  return updated;
}

bool waterfall::fft() {
  const double gain = pow(10, progdefaults.wfRefLevel / -20.0);
  std::copy(circ_.begin() + WF_BLOCKSIZE, circ_.end(), circ_.begin());
  for (int i = 0; i < WF_BLOCKSIZE; i++)
    circ_[WF_FFTLEN - WF_BLOCKSIZE + i] = out_[i] * gain;

  const double scale = WF_FFTLEN / (double)WF_SAMPLERATE;
  std::fill(work_.begin(), work_.end(), 0.0);
  double *p = reinterpret_cast<double *>(&work_[0]);
  dsp::Multiply(p, &window_[0], &circ_[0], WF_FFTLEN);
  wfft_->RealFFT(&work_[0]);
  for (int i = 1; i < IMAGE_WIDTH; i++)
    pwr_[i] = std::norm(work_[(int)round(scale * i)]);
  return true;
}

// See WFdisp::powerDensityMaximum()
double waterfall::powerDensityMaximum(int n, const int (*bw)[2]) const {
  std::vector<double> power(n, 0);
  std::vector<int> peak(n, carrier_);
  double total = 0;
  for (int i = 0; i < n; i++) {
    double max = 0;
    const int lo = std::max(0, carrier_ + bw[i][0]);
    const int hi = std::min((int)pwr_.size(), carrier_ + bw[i][1]);
    for (int f = lo; f < hi; f++) {
      if (pwr_[f] > max) {
        max = pwr_[f];
        peak[i] = f;
      }
      power[i] += pwr_[f];
    }
    if (power[i] == 0) return carrier_;
    total += power[i];
  }
  double mid = 0;
  for (int i = 0; i < n; i++) mid += peak[i] * power[i] / total;
  return (int)mid;
}
