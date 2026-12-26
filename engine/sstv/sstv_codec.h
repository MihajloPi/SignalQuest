// SSTV pictures on top of MMSSTV's modem. The receiver and the line encoders
// follow MMSSTV's Main.cpp, without its user interface.
//
// Copyright 2000-2013 Makoto Mori, Nobuyuki Oba (MMSSTV, LGPL 3 or later;
// see COPYING.LESSER)
#ifndef FLDIGI_HEADLESS_SSTV_SSTV_CODEC_H_
#define FLDIGI_HEADLESS_SSTV_SSTV_CODEC_H_

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

#include "sstv/fsk_id.h"

class CSSTVDEM;
class CSSTVMOD;

namespace sstv {

const int kSampleRate = 11025;

int FormatCount();
// Mode at a position in MMSSTV's menu order
int FormatAt(int index);
const char *FormatName(int mode);
void PictureSize(int format, int *width, int *height);

using Rgb = std::vector<unsigned char>;

// How the tone is measured, numbered as in MMSSTV.
enum class Detector { kPll = 0, kZeroCrossing = 1, kHilbert = 2 };

class Receiver {
 public:
  class Sink {
   public:
    virtual ~Sink() {}
    virtual void PictureBegin(int mode, int w, int h) = 0;
    // Rows first <= y < last have changed
    virtual void PictureRows(const Rgb &, int first, int last) = 0;
    // The signal ended; rows is how many were received
    virtual void PictureEnd(int rows) = 0;
    virtual void Callsign(const std::string &) {}
  };
  explicit Receiver(Sink *sink);
  ~Receiver();
  // Samples at kSampleRate, full scale +-1
  void Process(const double *, int n);
  void Reset();
  // The differentiator makes edges sharper, and noise stronger. Both are used
  // from the next picture on.
  void SetDetector(Detector detector, bool differentiator);
  bool receiving() const { return begun_; }
  // 0 .. 1, strength of the sync pulses
  double quality() const;

 private:
  void DrawPages();
  void ReportCallsign(const std::string &callsign);
  bool FindSync(int lines);
  bool Draw(const short *ip, const short *sp, bool live);
  int Sharpen(int level);
  void Put(int x, int y, int r, int g, int b);
  bool LostSignal();
  bool CorrectSlant();
  void Redraw();
  void Finish();

  Sink *sink_;
  std::unique_ptr<CSSTVDEM> dem_;
  FskIdDecoder fsk_id_;
  std::string callsign_;            // the last one
  int64_t callsign_age_ = 0;        // in samples
  std::vector<short> data_, sync_;  // everything received, for the redraw
  int lines_;
  bool begun_;
  int mode_, w_, h_, bmp_h_;
  Rgb rgb_;
  int ax_, ay_, dsel_;
  int mark_sum_ = 0, mark_count_ = 0;  // Robot 36, current line
  double alternation_ = 0;             // positive if odd lines have a high mark
  short y36_[800], d36_[2][800];
  int dirty_first_, dirty_last_;
  int sync_pos_, sync_max_, sync_min_;
  double strength_;
  Detector detector_ = Detector::kHilbert;
  bool differentiator_ = false;
  bool sharpen_ = false;  // for the current picture
  int last_level_ = 0, before_last_level_ = 0;
  int stop_pos_[16], stop_n_, stop_count_, next_slant_;
};

class Transmitter {
 public:
  Transmitter();
  ~Transmitter();
  // rgb must have the PictureSize() of the format; call may be empty
  void Start(int mode, const Rgb &rgb, const std::string &call);
  // Fills up to n samples, +-1. Returns 0 at the end.
  int Read(double *, int n);
  // 0 .. 1
  double progress() const;
  // The part of the picture's rows sent so far, or -1 outside the rows.
  double scan() const;

 private:
  void Header();
  void Line();
  void Footer();

  std::unique_ptr<CSSTVMOD> mod_;
  int mode_, w_, h_;
  Rgb rgb_;
  std::string call_;
  bool footer_done_;
  double total_, sent_;
  // When each line starts, in samples, and its number; ends with the footer.
  std::vector<std::pair<double, int>> line_starts_;
};

}  // namespace sstv

#endif  // FLDIGI_HEADLESS_SSTV_SSTV_CODEC_H_
