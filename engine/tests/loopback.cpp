// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Sends text with a modem and decodes the resulting audio with the same modem.
//   loopback --list
//   loopback <mode id> [noise rms relative to signal peak = 0.02] [signal peak
//   = 0.5]
//   loopback --rsid <mode id> [...]
//   loopback --auto <mode id> [...]   receives in the automatic mode, which
//                                     changes to the mode of the signal
//   loopback --watch <mode id> [...]  the same without changing for pictures
// The last form identifies the mode with RSID and listens in another mode and
// on another frequency, so the receiver has to change to the right one.
// Exits 0 when the text is recovered.
//
// Modes without text are tested with the signal they are meant for:
//   WEFAX         sends a test picture with the fldigi fax transmitter
//   WWV           one 5 ms tick per second must stay in the same place
//   analysis, FMT the frequency of a tone must be measured to 0.1 Hz
//   SSTV, KG-STV  a colour picture must come back with small errors
//   SSB, NULL     run; they only show the waterfall
#include <samplerate.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <random>

#include "apt/apt_codec.h"
#include "configuration.h"
#include "globals.h"
#include "headless/engine.h"
#include "trx.h"
#include "wefax.h"

using namespace headless;

static const char *const kDefaultText =
    "CQ CQ DE TEST THE QUICK BROWN FOX 0123456789 ";
// The environment variable TEXT replaces it, and its middle half must arrive
// exactly.
static const char *const kOwnText = getenv("TEXT");
static const char *const kText = kOwnText ? kOwnText : kDefaultText;

static bool IsFax(int m) { return m == MODE_WEFAX_576 || m == MODE_WEFAX_288; }
static bool IsTone(int m) { return m == MODE_ANALYSIS || m == MODE_FMT; }
static bool IsSilent(int m) { return m == MODE_SSB || m == MODE_NULL; }

static bool IsPicture(int m) {
  m %= kVariantStep;
  return m == MODE_SSTV || m == MODE_KGSTV || m == MODE_APT;
}

// Smooth colours: the picture modes have little colour resolution
static int PicturePixel(int x, int y, int w, int h, int channel) {
  return channel == 0   ? 60 + 150 * x / w
         : channel == 1 ? 60 + 150 * y / h
                        : 210 - 150 * x / w;
}

const int kAptRows = 120;

// Test picture: white margin-free page of dark blocks that differ per row
const int kFaxRows = 160;
static int FaxPixel(int x, int y, int w) {
  return ((x * 12 / w) + y / 20) % 3 ? 255 : 0;
}

struct Loop : AudioIO, Listener {
  std::vector<float> sig;
  size_t pos = 0;
  bool rsid = false;
  bool automatic = false;
  int pictures = 0;  // started
  bool sent = false, transmitting = false;
  double noise = 0.02, level = 0.5;
  int rate = 8000, columns = 0, last_mode = -1, spectra = 0;
  std::vector<int> ticks;
  std::string status;
  std::vector<unsigned char> fax_tx, fax_rx;
  int fax_w = 0, fax_h = 0;
  std::string rx;
  std::mt19937 gen{1234};
  std::normal_distribution<float> dist{0, 1};

  void Start() {
    transmitting = true;
    if (IsPicture(last_mode)) {
      int w, h;
      PictureSize(last_mode, &w, &h);
      if (h == 0) h = kAptRows;
      std::vector<unsigned char> rgb;
      for (int i = 0; i < w * h * 3; i++)
        rgb.push_back(PicturePixel(i / 3 % w, i / 3 / w, w, h, i % 3));
      TransmitPicture(rgb);
      return;
    }
    if (!IsFax(last_mode)) {
      Transmit(kText, true);
      return;
    }
    const int w = last_mode == MODE_WEFAX_576 ? 1809 : 904;
    fax_tx.resize(w * kFaxRows * 3);
    for (size_t i = 0; i < fax_tx.size(); i++)
      fax_tx[i] = FaxPixel(i / 3 % w, i / 3 / w, w);
    Post([=] {
      static_cast<wefax *>(active_modem)
          ->set_tx_parameters(120, &fax_tx[0], false, w, kFaxRows);
      trx_transmit();
    });
  }
  size_t Synthetic(float *b, size_t n, int sr) {
    if (pos >= 30u * sr) {
      Quit();
      return 0;
    }
    for (size_t i = 0; i < n; i++, pos++) {
      const bool on =
          last_mode == MODE_WWV ? pos % sr < sr / 200u : IsTone(last_mode);
      const double hz = last_mode == MODE_WWV ? 1000 : 1502.3;
      b[i] = level *
             ((on ? sin(2 * M_PI * hz * pos / sr) : 0) + noise * dist(gen));
    }
    return n;
  }

  std::map<int, std::vector<float> > resampled;
  double seconds = 0;  // played so far
  const std::vector<float> &Resampled(int sr) {
    if (sr == rate) return sig;
    std::vector<float> &out = resampled[sr];
    if (out.empty()) {
      SRC_DATA d = SRC_DATA();
      d.src_ratio = sr / (double)rate;
      out.resize(sig.size() * d.src_ratio + 1);
      d.data_in = sig.data();
      d.input_frames = sig.size();
      d.data_out = out.data();
      d.output_frames = out.size();
      src_simple(&d, SRC_SINC_FASTEST, 1);
    }
    return out;
  }

  size_t Read(float *b, size_t n, int sr) {
    if (!(automatic && sent) &&
        (IsTone(last_mode) || IsSilent(last_mode) || last_mode == MODE_WWV))
      return Synthetic(b, n, sr);
    if (!sent) {  // settle, then transmit
      for (size_t i = 0; i < n; i++) b[i] = 0;
      if (last_mode >= 0 && !transmitting) Start();
      return n;
    }
    // Slow block modes (Olivia, MT63) deliver text many seconds late
    // The receiving mode may use another sample rate than the sending one.
    const std::vector<float> &heard = Resampled(sr);
    const size_t start = seconds * sr + 0.5;
    if (start >= heard.size() + 40 * sr) {
      Quit();
      return 0;
    }
    for (size_t i = 0; i < n; i++) {
      const size_t k = start + i;
      b[i] = (k < heard.size() ? heard[k] : 0) + noise * dist(gen);
    }
    seconds += n / (double)sr;
    return n;
  }
  void Write(const float *b, size_t n, int sr) {
    rate = sr;
    sig.insert(sig.end(), b, b + n);
  }
  void EndTx() {
    sent = true;
    if (automatic)
      SetMode(MODE_NULL, 1500);
    else if (rsid)
      SetMode(last_mode == MODE_PSK31 ? MODE_RTTY : MODE_PSK31, 900);
    float peak = 1e-9f;
    for (float s : sig) peak = std::max(peak, std::fabs(s));
    for (float &s : sig) s *= level / peak;
    noise *= level;
  }
  void OnText(Text k, const std::string &s) {
    if (k == Text::kRx) rx += s;
  }
  void OnMode(int m) { last_mode = m; }
  void OnRaster(const int *d, int n) {
    columns++;
    ticks.push_back(std::min_element(d, d + n) - d);
  }
  void OnSpectrum(const std::vector<double> &, double) { spectra++; }
  std::vector<double> snrs;  // while the signal is heard
  void OnSnr(double snr) {
    if (sent && seconds > 2 && seconds < sig.size() / (double)rate)
      snrs.push_back(snr);
  }
  /// The real ratio, in dB in 2500 Hz.
  double TrueSnr() const {
    double power = 0;
    for (float f : sig) power += f * f;
    const double density = noise * noise / (rate / 2.0);
    return 10 * log10(power / sig.size() / (density * 2500));
  }
  void OnStatus(const std::string &s) { status = s; }
  bool fax_done = false;  // later pictures are noise
  void OnImageBegin(int w, int h) {
    pictures++;
    if (!fax_done) {
      fax_rx.clear();
      fax_w = w;
    }
    OnImageResize(h);
  }
  void OnImageDone(ImageSource) { fax_done = true; }
  void OnImageResize(int h) {
    if (!fax_done) {
      fax_h = h;
      fax_rx.resize(fax_w * h * 3);
    }
  }
  void OnImageByte(int p, unsigned char v) {
    if (!fax_done && p < (int)fax_rx.size()) fax_rx[p] = v;
  }

  void OnImageBlock(int pos, const unsigned char *data, int size) {
    if (fax_done || pos + size > (int)fax_rx.size()) return;
    std::copy(data, data + size, &fax_rx[pos]);
  }

  /// Mean difference between the sent and the received picture. The black and
  /// white modes only send the brightness.
  double PictureError(bool mono) {
    // APT begins with black lines, some of which may be lost.
    if (fax_w % apt::kChannelWidth == 0) {
      const size_t row = 3 * fax_w;
      fax_rx.erase(
          fax_rx.begin(),
          fax_rx.begin() + std::min(fax_rx.size(), apt::kLeadLines * row));
      fax_rx.resize(std::min(fax_rx.size(), (kAptRows - 1) * row));
      fax_h = kAptRows;
    }
    // Without color APT has the picture twice, side by side.
    const int w = fax_w > apt::kChannelWidth ? apt::kChannelWidth : fax_w;
    double sum = 0;
    for (size_t i = 0; i < fax_rx.size(); i++) {
      int want[3];
      for (int c = 0; c < 3; c++)
        want[c] = PicturePixel(i / 3 % fax_w % w, i / 3 / fax_w, w, fax_h, c);
      if (mono)
        want[i % 3] = 0.299 * want[0] + 0.587 * want[1] + 0.114 * want[2];
      sum += abs(want[i % 3] - fax_rx[i]);
    }
    return fax_rx.empty() ? 255 : sum / fax_rx.size();
  }

  /// Share of received fax pixels on the right side of mid-grey, at the
  /// best row and column offset
  double FaxMatch() {
    double best = 0;
    const int w = fax_w;
    if (!w) return 0;
    for (int dy = 0; dy < 40; dy++)
      for (int dx = -w / 8; dx < w / 8; dx += 4) {
        int good = 0, all = 0;
        for (int y = 5; y < kFaxRows - 5; y += 5)
          for (int x = 0; x < w; x += 9, all++) {
            const size_t i = 3 * ((y + dy) * (size_t)w + x + dx);
            if (i < fax_rx.size())
              good += (fax_rx[i] > 127) == (FaxPixel(x, y, w) > 127);
          }
        best = std::max(best, good / (double)all);
      }
    return best;
  }
};

int main(int argc, char **argv) {
  if (argc > 1 && !strcmp(argv[1], "--list")) {
    for (auto &m : Modes()) printf("%d %s\n", m.id, m.name);
    return 0;
  }
  const bool watch = argc > 1 && !strcmp(argv[1], "--watch");
  const bool automatic = watch || (argc > 1 && !strcmp(argv[1], "--auto"));
  const bool rsid = automatic || (argc > 1 && !strcmp(argv[1], "--rsid"));
  if (rsid) {
    argc--;
    argv++;
    Post([automatic, watch] {
      WatchPictures(automatic, !watch);
      progdefaults.TransmitRSid = progdefaults.rsid = true;
      if (const char *e = getenv("RSID_ERRORS"))
        progdefaults.RsID_label_type = atoi(e);
    });
  }
  if (argc < 2) return 2;
  const int mode = atoi(argv[1]);
  if (const char *bits = getenv("RTTY_BITS")) SetCustomRtty(4, 3, atoi(bits));
  Loop loop;
  loop.rsid = rsid;
  loop.automatic = automatic;
  if (argc > 2) loop.noise = atof(argv[2]);
  if (argc > 3) loop.level = atof(argv[3]);
  SetAudio(&loop);
  SetListener(&loop);
  SetMode(mode, IsFax(mode) ? 0 : 1500);
  Run();

  // Case-insensitive, whitespace-insensitive search for the payload. The
  // first characters may be lost while a modem acquires sync.
  auto norm = [](const std::string &s) {
    std::string r;
    for (unsigned char c : s)
      if (c > ' ' && c < 127) r += toupper(c);
    return r;
  };
  if (const char *file = getenv("SAVE"))  // the signal, as 32 bit floats
    if (FILE *f = fopen(file, "wb")) {
      fwrite(loop.sig.data(), sizeof(float), loop.sig.size(), f);
      fclose(f);
      fprintf(stderr, "saved %d Hz\n", loop.rate);
    }
  const int m = mode % kVariantStep;
  const char *name = "?";
  for (auto &i : Modes())
    if (i.id == mode) name = i.name;
  std::string detail;
  bool ok;
  if (m >= MODE_HELL_FIRST && m <= MODE_HELL_LAST) {
    ok = loop.columns > 100;
    detail = std::to_string(loop.columns) + " raster columns";
  } else if (IsPicture(m)) {
    const double error = loop.PictureError(!strncmp(name, "B/W", 3) ||
                                           !strcmp(name, "NOAA APT"));
    ok = loop.fax_done && error < 12;
    detail = std::to_string(error) + " mean error";
  } else if (IsFax(m)) {
    const double match = loop.FaxMatch();
    ok = match > 0.95 && loop.fax_done;
    if (const char *file = getenv("FAX_PPM"))  // to look at the picture
      if (FILE *f = fopen(file, "wb")) {
        fprintf(f, "P6 %d %d 255\n", loop.fax_w, loop.fax_h);
        fwrite(loop.fax_rx.data(), 1, loop.fax_rx.size(), f);
        fclose(f);
      }
    detail = std::to_string(100 * match) + "% of fax pixels";
  } else if (IsTone(m)) {
    ok = fabs(atof(loop.status.c_str()) - 1502.3) < 0.1;
    detail = loop.status;
  } else if (IsSilent(m)) {
    ok = loop.spectra > 50;
    detail = std::to_string(loop.spectra) + " spectra";
  } else if (m == MODE_WWV) {
    const auto &t = loop.ticks;
    ok = t.size() > 25;
    for (size_t i = 6; i < t.size(); i++) ok = ok && abs(t[i] - t[5]) <= 1;
    detail = std::to_string(t.size()) + " seconds";
  } else {
    ok = norm(loop.rx).find("QUICKBROWNFOX0123456789") != std::string::npos;
    detail = '"' + norm(loop.rx) + '"';
    if (kOwnText) {  // The edges of a transmission may be lost.
      const std::string all = kOwnText;
      const std::string half = all.substr(all.size() / 4, all.size() / 2);
      ok = loop.rx.find(half) != std::string::npos;
    }
  }
  if (automatic) {
    detail += " pictures " + std::to_string(loop.pictures);
    if (loop.pictures != (IsPicture(mode) ? 1 : 0)) ok = false;
    if (IsPicture(mode) && loop.last_mode != (watch ? MODE_NULL : mode))
      ok = false;
  }
  if (rsid)
    detail += " " + loop.status + ", mode " + std::to_string(loop.last_mode);
  if (getenv("SNR") && !loop.snrs.empty()) {
    std::sort(loop.snrs.begin(), loop.snrs.end());
    char text[80];
    snprintf(text, sizeof(text), " SNR true %.1f measured %.1f", loop.TrueSnr(),
             loop.snrs[loop.snrs.size() / 2]);
    detail += text;
  }
  printf("%s %-14s %6.1fs  %s\n", ok ? "PASS" : "FAIL", name,
         loop.sig.size() / (double)loop.rate, detail.c_str());
  fflush(stdout);
  _Exit(ok ? 0 : 1);
}
