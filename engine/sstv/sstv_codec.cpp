// Receiver and line encoders ported from MMSSTV's Main.cpp and ComLib.cpp.
//
// Copyright 2000-2013 Makoto Mori, Nobuyuki Oba
//
// MMSSTV is free software: you can redistribute it and/or modify it under the
// terms of the GNU Lesser General Public License as published by the Free
// Software Foundation, either version 3 of the License, or (at your option)
// any later version. See COPYING.LESSER.

#include "sstv_codec.h"

#include <algorithm>
#include <climits>
#include <cmath>

#include "third_party/mmsstv/sstv.h"

namespace sstv {

int FormatCount() { return smEND; }
int FormatAt(int i) { return SSTVModeOdr[i]; }
const char *FormatName(int m) { return SSTVModeList[m]; }
void PictureSize(int format, int *width, int *height) {
  int bitmap_h;
  SSTVSET.GetPictureSize(*width, bitmap_h, *height, format);
}

static int Limit(int d) { return std::min(255, std::max(0, d)); }

static void YcToRgb(int &r, int &g, int &b, int y, int ry, int by) {
  y -= 16;
  r = Limit(1.164457 * y + 1.596128 * ry);
  g = Limit(1.164457 * y - 0.813022 * ry - 0.391786 * by);
  b = Limit(1.164457 * y + 2.017364 * by);
}

static void RgbToYc(int &y, int &ry, int &by, const unsigned char *p) {
  const double r = p[0], g = p[1], b = p[2];
  y = Limit(16.0 + (0.256773 * r + 0.504097 * g + 0.097900 * b));
  ry = Limit(128.0 + (0.439187 * r - 0.367766 * g - 0.071421 * b));
  by = Limit(128.0 + (-0.148213 * r - 0.290974 * g + 0.439187 * b));
}

// ---------------------------------------------------------------- receiver

Receiver::Receiver(Sink *sink)
    : sink_(sink),
      fsk_id_([this](const std::string &c) { ReportCallsign(c); }) {
  Reset();
}
Receiver::~Receiver() {}

void Receiver::Reset() {
  SSTVSET.m_SampFreq = SampFreq;
  SSTVSET.InitIntervalPara();
  dem_.reset(new CSSTVDEM);
  dem_->m_fskdecode = 1;
  dem_->m_Type = static_cast<int>(detector_);
  fsk_id_.Reset();
  callsign_.clear();
  data_.clear();
  sync_.clear();
  lines_ = 0;
  begun_ = false;
  mode_ = -1;
  strength_ = 0;
}

void Receiver::SetDetector(Detector detector, bool differentiator) {
  detector_ = detector;
  differentiator_ = differentiator;
}

double Receiver::quality() const { return begun_ ? strength_ : 0; }

void Receiver::Process(const double *buf, int n) {
  callsign_age_ += n;
  fsk_id_.Process(buf, n);
  if (!dem_->m_Sync) {
    dem_->m_Type = static_cast<int>(detector_);
    sharpen_ = differentiator_;
  }
  for (int i = 0; i < n; i++) {
    // The demodulator has its own gain control. The extra gain only moves
    // its lower limit, for quiet microphones.
    dem_->Do(buf[i] * 32768.0 * 16);
    dem_->m_lvl.Fix();
    if (dem_->m_fskrec) {
      dem_->m_fskrec = 0;
      ReportCallsign(dem_->m_fskcall);
    }
    if (dem_->m_Sync && dem_->m_wPage != dem_->m_rPage) DrawPages();
  }
}

// Two decoders listen, so the same callsign usually comes twice.
void Receiver::ReportCallsign(const std::string &callsign) {
  if (callsign == callsign_ && callsign_age_ < 5 * kSampleRate) return;
  callsign_ = callsign;
  callsign_age_ = 0;
  sink_->Callsign(callsign);
}

void Receiver::DrawPages() {
  CSSTVDEM &d = *dem_;
  while (d.m_Sync && d.m_wPage != d.m_rPage) {
    if (d.m_wBgn) {
      if (d.m_wBgn != 1) {
        // A new start signal; keep what there is of the last picture
        if (begun_) {
          begun_ = false;
          sink_->PictureEnd(std::min(ay_, h_));
        }
        d.m_ReqSave = 0;
        d.m_wBgn = 1;
      }
      if (!FindSync(4)) return;
      d.m_wBgn = 0;
      d.m_SyncAVT = 0;
      mode_ = SSTVSET.m_Mode;
      SSTVSET.GetPictureSize(w_, bmp_h_, h_, mode_);
      rgb_.assign(w_ * bmp_h_ * 3, 0);
      data_.clear();
      sync_.clear();
      lines_ = 0;
      dsel_ = 0;
      mark_sum_ = mark_count_ = 0;
      alternation_ = 0;
      ax_ = -1;
      ay_ = -5;
      memset(y36_, 0, sizeof(y36_));
      memset(d36_, 0, sizeof(d36_));
      sync_pos_ = sync_max_ = sync_min_ = -1;
      memset(stop_pos_, 0, sizeof(stop_pos_));
      stop_n_ = stop_count_ = 0;
      next_slant_ = 32;
      dirty_first_ = INT_MAX;
      dirty_last_ = 0;
      begun_ = true;
      sink_->PictureBegin(mode_, w_, h_);
    }
    const short *ip = d.m_Buf + d.m_rPage * d.m_BWidth;
    const short *sp = d.m_B12 + d.m_rPage * d.m_BWidth;
    // One line extra: GetPictureLevel looks m_KSB samples ahead
    data_.insert(data_.end(), ip, ip + SSTVSET.m_WD);
    sync_.insert(sync_.end(), sp, sp + SSTVSET.m_WD);
    lines_++;
    const bool ok = Draw(ip, sp, true);
    d.m_rBase += SSTVSET.m_WD;
    if (dirty_first_ < dirty_last_)
      sink_->PictureRows(rgb_, dirty_first_, std::min(dirty_last_, h_));
    dirty_first_ = INT_MAX;
    dirty_last_ = 0;
    if (!ok || ay_ > SSTVSET.m_L) {
      Finish();
      return;
    }
    if (++d.m_rPage >= SSTVDEMBUFMAX) d.m_rPage = 0;
    // The sender's clock differs from ours: straighten the picture early,
    // then with growing precision
    if (lines_ == next_slant_) {
      next_slant_ *= 2;
      if (CorrectSlant()) Redraw();
    }
  }
}

void Receiver::Finish() {
  const int rows = ay_;
  if (rows > SSTVSET.m_L) fsk_id_.Expect();
  dem_->Stop();
  CorrectSlant();
  Redraw();
  begun_ = false;
  const bool two = SSTVSET.m_L * 2 == bmp_h_ || SSTVSET.m_L * 2 == h_;
  sink_->PictureEnd(std::max(0, std::min(two ? rows * 2 : rows, h_)));
}

// Position of the sync pulse within a line, from the first lines
bool Receiver::FindSync(int lines) {
  CSSTVDEM &d = *dem_;
  if (SSTVSET.m_Mode == smAVT) {
    SSTVSET.m_IOFS = SSTVSET.m_OFS = 0;
    d.m_rBase = 0;
    return true;
  }
  if (d.m_wLine < lines) return false;
  std::vector<int> sum(int(SSTVSET.m_TW) + 2, 0);
  int n = 0;
  for (int pg = 0; pg < lines; pg++) {
    const short *sp = d.m_B12 + pg * d.m_BWidth;
    for (int i = 0; i < SSTVSET.m_WD; i++)
      sum[int(fmod(n++, SSTVSET.m_TW))] += *sp++;
  }
  n = std::max_element(sum.begin(), sum.end()) - sum.begin();
  n = -int(n - SSTVSET.m_OFP);
  if (n < 0 && (mode_ = SSTVSET.m_Mode,
                mode_ == smSCT1 || mode_ == smSCT2 || mode_ == smSCTDX))
    n += SSTVSET.m_WD;
  if (d.m_Type == 2) n -= d.m_hill.m_htap / 4;
  SSTVSET.m_IOFS = SSTVSET.m_OFS = d.m_rBase = n;
  return true;
}

static int Pixel(const short *ip) { return *ip * (128.0 / 16384.0); }
static int picture_level(const short *ip) {
  return Pixel(*ip < ip[SSTVSET.m_KSB] ? ip + SSTVSET.m_KSB : ip);
}

// MMSSTV's differentiator: adds the difference between a pixel and its
// neighbours. The result belongs to the pixel before this one.
int Receiver::Sharpen(int level) {
  double edge = last_level_ - 0.5 * (level + before_last_level_);
  if (edge < 0) edge /= 3;
  const int result = last_level_ + edge;
  before_last_level_ = last_level_;
  last_level_ = level;
  return result;
}

void Receiver::Put(int x, int y, int r, int g, int b) {
  if (y < 0 || y >= bmp_h_) return;
  unsigned char *p = &rgb_[(y * w_ + x) * 3];
  p[0] = r;
  p[1] = g;
  p[2] = b;
  dirty_first_ = std::min(dirty_first_, y);
  dirty_last_ = std::max(dirty_last_, y + 1);
}

// Draws one buffer line. False when the signal has been lost.
bool Receiver::Draw(const short *ip, const short *sp, bool live) {
  const int mode = SSTVSET.m_Mode;
  const bool scottie = mode == smSCT1 || mode == smSCT2 || mode == smSCTDX;
  const bool pairs = (mode >= smPD50 && mode <= smPD290) ||
                     (mode >= smMP73 && mode <= smMP175) ||
                     (mode >= smMN73 && mode <= smMN140) ||
                     (mode >= smR24 && mode <= smRM12);
  const bool martin = mode == smMRT1 || mode == smMRT2;
  const bool mono = mode == smRM8 || mode == smRM12;
  const bool half = mode == smR24 || mode == smR36 || mode == smR72 ||
                    (mode >= smMR73 && mode <= smMR175) ||
                    (mode >= smML180 && mode <= smML320);
  int n = dem_->m_rBase;
  int row = -1;  // of the line being received, -1 if outside
  int ay = -5;

  for (int i = 0; i < SSTVSET.m_WD; i++, ip++, sp++, n++) {
    if (n < 0) continue;
    double ps = fmod(double(n), SSTVSET.m_TW);
    const int y = int(double(n) / SSTVSET.m_TW);
    if (ay != y) {
      ay_ = ay = y;
      row = scottie ? y - 1 : pairs ? (y < SSTVSET.m_L ? y * 2 : -1) : y;
      if (row >= bmp_h_) row = -1;
    }
    if (!int(ps)) {
      if (live && sync_pos_ != -1 && LostSignal()) return false;
      sync_min_ = sync_max_ = *sp;
    } else if (sync_max_ < *sp) {
      sync_max_ = *sp;
      sync_pos_ = ps;
    } else if (sync_min_ > *sp) {
      sync_min_ = *sp;
    }

    if (ps < SSTVSET.m_OF) continue;
    ps -= SSTVSET.m_OF;
    // Which of the up to four parts of the line, and the column in it
    int part;
    double width = SSTVSET.m_KSS;
    if (ps < SSTVSET.m_KS)
      part = 0;
    else if (ps < SSTVSET.m_CG) {
      part = 1;
      ps -= SSTVSET.m_SG;
      if (half) width = SSTVSET.m_KS2S;
    } else if (ps < SSTVSET.m_CB) {
      part = 2;
      ps -= SSTVSET.m_SB;
      if (half) width = SSTVSET.m_KS2S;
    } else if (pairs && mode < smR24 + 0 && ps < SSTVSET.m_CB + SSTVSET.m_KS) {
      part = 3;
      ps -= SSTVSET.m_CB;
    } else if (mode >= smMN73 && mode <= smMN140 &&
               ps < SSTVSET.m_CB + SSTVSET.m_KS) {
      part = 3;
      ps -= SSTVSET.m_CB;
    } else
      continue;

    if (mode == smR36) {  // a mark tells which colour the line carries
      if (part == 1) {
        if (ps >= 0) {
          mark_sum_ += std::max(-128, std::min(128, int(Pixel(ip))));
          mark_count_++;
        }
        continue;
      }
      if (part == 2 && mark_count_) {
        // The colours alternate, so earlier marks correct a misread one.
        const int parity = y & 1 ? 1 : -1;
        alternation_ =
            0.85 * alternation_ + parity * mark_sum_ / double(mark_count_);
        dsel_ = parity * alternation_ >= 0;
        mark_sum_ = mark_count_ = 0;
      }
    }
    if (ps < 0) continue;
    // Colour differences have too little detail to be sharpened.
    const bool sharpen = sharpen_ && mode != smSCTDX &&
                         (!(half || pairs) || part == 0 || part == 3);
    int x = ps * w_ / width;
    if (x == ax_ || x < 0 || x >= w_ + sharpen) continue;
    ax_ = x;
    int level = mode == smSCTDX ? Pixel(ip) : picture_level(ip);
    if (sharpen) {
      level = Sharpen(level);
      x = std::max(0, x - 1);
    }

    int r, g, b;
    if (mono) {
      if (part) continue;
      const int d = Limit(level * (256.0 / (256.0 - 32.0)) + 128);
      if (row >= 0) {
        Put(x, row, d, d, d);
        Put(x, row + 1, d, d, d);
      }
    } else if (pairs && mode != smR24) {
      if (part == 0)
        y36_[x] = Limit(level + 128);
      else if (part == 1)
        d36_[1][x] = Pixel(ip);
      else if (part == 2)
        d36_[0][x] = Pixel(ip);
      else if (row >= 0) {
        YcToRgb(r, g, b, y36_[x], d36_[1][x], d36_[0][x]);
        Put(x, row, r, g, b);
        YcToRgb(r, g, b, level + 128, d36_[1][x], d36_[0][x]);
        Put(x, row + 1, r, g, b);
      }
    } else if (mode == smR36) {
      if (part == 0)
        y36_[x] = Limit(level + 128);
      else {
        d36_[dsel_][x] = Pixel(ip);
        YcToRgb(r, g, b, y36_[x], d36_[0][x], d36_[1][x]);
        if (row >= 0 && row < 240) Put(x, row, r, g, b);
      }
    } else if (half) {
      if (part == 0)
        y36_[x] = Limit(level + 128);
      else if (part == 1)
        d36_[1][x] = Pixel(ip);
      else if (row >= 0) {
        YcToRgb(r, g, b, y36_[x], d36_[1][x], Pixel(ip));
        Put(x, row, r, g, b);
        if (mode == smR24) Put(x, row + 1, r, g, b);
      }
    } else {
      const int d = Limit(level + 128);
      if (scottie) {  // red comes first, after the sync pulse in mid-line
        if (part == 0) {
          if (row >= 0) Put(x, row, d, d36_[0][x], d36_[1][x]);
        } else
          d36_[part - 1][x] = d;
      } else if (part < 2)
        d36_[part][x] = d;
      else if (row < 0)
        continue;
      else if (martin)
        Put(x, row, d, d36_[0][x], d36_[1][x]);
      else
        Put(x, row, d36_[0][x], d36_[1][x], d);
    }
  }
  return true;
}

// Called once per line: true when the sync pulses have been gone for a while
bool Receiver::LostSignal() {
  strength_ +=
      0.2 * (std::min(1.0, (sync_max_ - sync_min_) / 16384.0) - strength_);
  if (SSTVSET.m_Mode == smAVT) return false;
  const int mult = std::max(1, int(SSTVSET.m_TW / 320.0));
  int pos = sync_pos_ - int(SSTVSET.m_OFP);
  if (pos > SSTVSET.m_TW / 2) pos -= SSTVSET.m_TW;
  if (stop_n_ >= 8) {
    int near = 0;
    for (int p : stop_pos_)
      if (std::abs(pos - p) <= (stop_n_ >= 16 ? 14 : 10) * mult) near++;
    if (near < 4) {
      if (near < 2 || sync_max_ - sync_min_ < 8192) stop_count_++;
      if (stop_count_ >= 8) return true;
    } else
      stop_count_ = std::max(0, stop_count_ - 2);
  }
  stop_n_++;
  memmove(stop_pos_, stop_pos_ + 1, sizeof(stop_pos_) - sizeof(int));
  stop_pos_[15] = pos;
  return false;
}

// Finds the sender's sampling rate from the drift of the sync pulses
bool Receiver::CorrectSlant() {
  if (lines_ < 16 || SSTVSET.m_Mode == smAVT) return false;
  const double start = SSTVSET.m_SampFreq;
  int lw = SSTVSET.m_TW * 0.1;
  for (int z = 0; z < 5; z++) {
    const double tw = SSTVSET.m_TW;
    std::vector<int> sum(int(tw), 0);
    const size_t first = std::min<size_t>(sync_.size(), 32 * SSTVSET.m_WD);
    for (size_t i = 0; i < first; i++) sum[i % sum.size()] += sync_[i];
    double bpos = std::max_element(sum.begin(), sum.end()) - sum.begin();

    int y = 0, max = 0, min = 16384, n = 0, m = 0;
    double ps = 0, t = 0, l = 0, tt = 0, tl = 0;
    for (size_t base = 0; base < sync_.size(); base++) {
      const int yy = base / tw;
      const double xx = fmod(base, tw);
      if (yy != y) {
        // The pulse may wrap around the edge of the line
        bool skip = false;
        if (bpos < 0) {
          if (ps >= tw / 4)
            ps -= tw;
          else if (ps >= tw / 8)
            break;
        } else if (bpos >= tw) {
          if (ps < tw * 3 / 4)
            ps += tw;
          else if (ps < tw * 7 / 8)
            break;
        } else if (bpos >= tw * 3 / 4) {
          if (ps < tw / 4) ps += tw;
        } else if (bpos <= tw / 4) {
          if (ps >= tw * 3 / 4) ps -= tw;
        }
        if (!skip && max - min >= 4800 && fabs(ps - bpos) <= lw) {
          bpos = ps;
          if (n >= 2) {
            t += y;
            l += ps;
            tt += double(y) * y;
            tl += y * ps;
            m++;
          }
          if (++n >= lines_) break;
        }
        y = yy;
        max = 0;
        min = 16384;
        ps = 0;
      }
      if (max < sync_[base]) {
        max = sync_[base];
        ps = xx;
      }
      if (min > sync_[base]) min = sync_[base];
    }
    double fq = SSTVSET.m_SampFreq;
    if (m >= 6) {
      const double k0 = (m * tl - l * t) / (m * tt - t * t);
      fq += k0 * fq / tw;
      fq = int(fq * 100 + 0.5) / 100.0;
    }
    const bool settled =
        fabs(fq - SSTVSET.m_SampFreq) < 0.1 / 11025.0 * SSTVSET.m_SampFreq;
    // Sound cards are never off by more than this; it is noise
    if (fabs(fq / SampFreq - 1) > 0.02) fq = start;
    SSTVSET.m_SampFreq = fq;
    SSTVSET.SetSampFreq();
    if (settled) break;
    lw *= 0.5;
  }
  return SSTVSET.m_SampFreq != start;
}

static int AdjustSync(int n, int lines) {
  const double ms = SSTVSET.m_SampFreq / 1000.0;
  const int m = SSTVSET.m_Mode;
  n = -int(n - SSTVSET.m_OFP);
  switch (m) {
    case smSCT1:
    case smSCT2:
    case smSCTDX:
      if (n < 0) n += int(SSTVSET.m_TW);
      break;
    case smMRT1:
    case smSC2_180:
    case smSC2_120:
    case smP3:
    case smP5:
    case smP7:
    case smMC110:
    case smMC140:
    case smMC180:
      n += 0.45 * ms;
      break;
    case smMRT2:
    case smSC2_60:
      n += (lines < 20 ? 0.30 : 0.40) * ms;
      break;
    case smR36:
    case smR72:
      n += 0.16 * ms;
      break;
    case smR24:
    case smRM8:
    case smRM12:
      n += 0.5 * ms;
      break;
    default:
      if ((m >= smMR73 && m <= smML320) || (m >= smMN73 && m <= smMN140))
        n += 0.2 * ms;
  }
  return n;
}

void Receiver::Redraw() {
  if (!lines_) return;
  if (SSTVSET.m_Mode != smAVT) {
    std::vector<int> sum(int(SSTVSET.m_TW) + 2, 0);
    const size_t first = std::min<size_t>(sync_.size(), 32 * SSTVSET.m_WD);
    for (size_t i = 0; i < first; i++)
      sum[int(fmod(i, SSTVSET.m_TW))] += sync_[i];
    int n = std::max_element(sum.begin(), sum.end()) - sum.begin();
    n = AdjustSync(n, lines_);
    if (dem_->m_Type == 2) n -= dem_->m_hill.m_htap / 4;
    SSTVSET.m_IOFS = SSTVSET.m_OFS = n;
  }
  dem_->m_rBase = SSTVSET.m_OFS;
  ax_ = -1;
  dsel_ = 0;
  mark_sum_ = mark_count_ = 0;
  alternation_ = 0;
  // picture_level() looks a few samples past the line
  data_.resize(data_.size() + 1024, -16384);
  const int last = ay_;
  for (int i = 0; i < lines_; i++) {
    Draw(&data_[i * SSTVSET.m_WD], &sync_[i * SSTVSET.m_WD], false);
    dem_->m_rBase += SSTVSET.m_WD;
  }
  data_.resize(data_.size() - 1024);
  (void)last;
  sync_pos_ = -1;
  stop_n_ = 0;  // the pulses are now elsewhere in the line
  sink_->PictureRows(rgb_, 0, h_);
  dirty_first_ = INT_MAX;
  dirty_last_ = 0;
}

// ------------------------------------------------------------- transmitter

Transmitter::Transmitter()
    : mode_(0), w_(0), h_(0), footer_done_(true), total_(1), sent_(0) {}
Transmitter::~Transmitter() {}

double Transmitter::progress() const { return std::min(1.0, sent_ / total_); }

double Transmitter::scan() const {
  const auto next = std::upper_bound(
      line_starts_.begin(), line_starts_.end(), sent_,
      [](double at, const auto &line) { return at < line.first; });
  if (next == line_starts_.begin() || next == line_starts_.end()) return -1;
  const auto &line = *(next - 1);
  const double part = (sent_ - line.first) / (next->first - line.first);
  const double row = line.second + part * (next->second - line.second);
  return std::min(1.0, row / h_);
}

void Transmitter::Start(int mode, const Rgb &rgb, const std::string &call) {
  mode_ = mode;
  PictureSize(mode, &w_, &h_);
  rgb_ = rgb;
  rgb_.resize(w_ * h_ * 3, 0);
  call_.clear();
  for (char c : call) {  // the identification has six bits per character
    c = toupper(c);
    if (c > ' ' && c < 0x60 && call_.size() < 16) call_ += c;
  }
  SSTVSET.SetTxMode(mode);
  mod_.reset(new CSSTVMOD);
  mod_->OpenTXBuf(14);
  mod_->InitTXBuf();
  mod_->CalcFilter();
  footer_done_ = false;
  line_starts_.clear();
  const int steps =
      SSTVSET.m_TL / ((mode >= smPD50 && mode <= smPD290) ||
                              (mode >= smMP73 && mode <= smMP175) ||
                              (mode >= smMN73 && mode <= smMN140) ||
                              (mode >= smR24 && mode <= smRM12)
                          ? 2
                          : 1);
  sent_ = 0;
  Header();
  total_ = mod_->GetBufCnt() + steps * SSTVSET.m_TTW + kSampleRate;
}

int Transmitter::Read(double *buf, int n) {
  if (!mod_) return 0;
  while (mod_->GetBufCnt() < 3 * kSampleRate && mod_->m_wLine < SSTVSET.m_TL) {
    line_starts_.push_back({sent_ + mod_->GetBufCnt(), mod_->m_wLine});
    Line();
  }
  if (mod_->m_wLine >= SSTVSET.m_TL && !footer_done_) {
    line_starts_.push_back({sent_ + mod_->GetBufCnt(), mod_->m_wLine});
    Footer();
    footer_done_ = true;
  }
  int i = 0;
  for (; i < n && mod_->GetBufCnt() > 0; i++)
    buf[i] = mod_->Do() / mod_->m_outgain;
  sent_ += i;
  return i;
}

static int VisCode(int mode) {
  switch (mode) {
    case smR36:
      return 0x88;
    case smR72:
      return 0x0c;
    case smAVT:
      return 0x44;
    case smSCT1:
      return 0x3c;
    case smSCT2:
      return 0xb8;
    case smSCTDX:
      return 0xcc;
    case smMRT1:
      return 0xac;
    case smMRT2:
      return 0x28;
    case smSC2_180:
      return 0xb7;
    case smSC2_120:
      return 0x3f;
    case smSC2_60:
      return 0xbb;
    case smPD50:
      return 0xdd;
    case smPD90:
      return 0x63;
    case smPD120:
      return 0x5f;
    case smPD160:
      return 0xe2;
    case smPD180:
      return 0x60;
    case smPD240:
      return 0xe1;
    case smPD290:
      return 0xde;
    case smP3:
      return 0x71;
    case smP5:
      return 0x72;
    case smP7:
      return 0xf3;
    case smMR73:
      return 0x4523;
    case smMR90:
      return 0x4623;
    case smMR115:
      return 0x4923;
    case smMR140:
      return 0x4a23;
    case smMR175:
      return 0x4c23;
    case smMP73:
      return 0x2523;
    case smMP115:
      return 0x2923;
    case smMP140:
      return 0x2a23;
    case smMP175:
      return 0x2c23;
    case smML180:
      return 0x8523;
    case smML240:
      return 0x8623;
    case smML280:
      return 0x8923;
    case smML320:
      return 0x8a23;
    case smR24:
      return 0x84;
    case smRM8:
      return 0x82;
    case smRM12:
      return 0x86;
  }
  return 0;
}

void Transmitter::Header() {
  CSSTVMOD &m = *mod_;
  if (SSTVSET.m_fTxNarrow) {
    for (int f : {1900, 2300, 1900, 2300}) m.Write(f, 100);
    m.Write(1900, 300);
    m.Write(FSKSPACE, FSKGARD);
    m.Write(1900, FSKINTVAL);
    m.WriteFSK(0x2d);
    m.WriteFSK(0x15);
    const BYTE d = mode_ == smMN73    ? 0x02
                   : mode_ == smMN110 ? 0x04
                   : mode_ == smMN140 ? 0x05
                   : mode_ == smMC110 ? 0x14
                   : mode_ == smMC140 ? 0x15
                                      : 0x16;
    m.WriteFSK(d);
    m.WriteFSK(BYTE(d ^ 0x15));
    return;
  }
  for (int f : {1900, 1500, 1900, 1500, 2300, 1500, 2300, 1500})
    m.Write(f, 100);
  for (int n = 0; n < (mode_ == smAVT ? 3 : 1); n++) {
    m.Write(1900, 300);
    m.Write(1200, 10);
    m.Write(1900, 300);
    m.Write(1200, 30);
    int d = VisCode(mode_);
    for (int i = d >= 0x100 ? 16 : 8; i > 0; i--, d >>= 1)
      m.Write(d & 1 ? 1100 : 1300, 30);
    m.Write(1200, 30);
  }
  if (mode_ == smAVT) {
    int sd = 0x5fa0;
    for (int i = 0; i < 32; i++) {
      m.Write(1900, 9.7646);
      for (int n = 0, d = sd; n < 16; n++, d <<= 1)
        m.Write(d & 0x8000 ? 1600 : 2200, 9.7646);
      sd = ((sd & 0xff00) - 0x0100) | ((sd & 0x00ff) + 0x0001);
    }
    m.Write(0, 0.30514375);
  } else if (mode_ == smSCT1 || mode_ == smSCT2 || mode_ == smSCTDX)
    m.Write(1200, 9.0);
}

void Transmitter::Footer() {
  CSSTVMOD &m = *mod_;
  if (call_.empty()) {
    m.WriteC(SSTVSET.m_fTxNarrow ? 1900 : 1500,
             std::min<double>(kSampleRate / 2, SSTVSET.m_TW));
    if (!SSTVSET.m_fTxNarrow)
      for (int f : {1900, 1500, 1900, 1500}) m.Write(f, 100);
    return;
  }
  m.Write(SSTVSET.m_fTxNarrow ? 1900 : 1500, 300);
  m.Write(FSKSPACE, FSKGARD);
  m.Write(1900, FSKINTVAL);
  m.WriteFSK(0x2a);
  BYTE sum = 0;
  for (char ch : call_) {
    const BYTE c = ch - 0x20;
    sum ^= c;
    m.WriteFSK(c);
  }
  m.WriteFSK(0x01);
  m.WriteFSK(sum);
  m.Write(FSKSPACE, FSKGARD);
}

static int Freq(int d) { return d * (2300 - 1500) / 256 + 1500; }
static int FreqNarrow(int d) { return d * NARROW_BW / 256 + NARROW_LOW; }

void Transmitter::Line() {
  CSSTVMOD &m = *mod_;
  const int w = w_;
  std::vector<int> y(w), ry(w), by(w);
  int (*const tone)(int) = SSTVSET.m_fTxNarrow ? FreqNarrow : Freq;
  auto row = [&](int l) { return &rgb_[std::min(l, h_ - 1) * w * 3]; };
  auto luma = [&]() {
    const unsigned char *p = row(m.m_wLine);
    for (int x = 0; x < w; x++, p += 3) RgbToYc(y[x], ry[x], by[x], p);
  };
  auto send = [&](const std::vector<int> &v, double ms) {
    for (int d : v) m.Write(tone(d), ms / w);
  };
  auto colour = [&](int c, double ms) {
    const unsigned char *p = row(m.m_wLine) + c;
    for (int x = 0; x < w; x++, p += 3) m.Write(tone(*p), ms / w);
  };
  auto scottie = [&](double tw) {
    m.Write(1500, 1.5);
    colour(1, tw);
    m.Write(1500, 1.5);
    colour(2, tw);
    m.Write(1200, 9);
    m.Write(1500, 1.5);
    colour(0, tw);
  };
  auto martin = [&](double tw) {
    m.Write(1200, 4.862);
    for (int c : {1, 2, 0}) {
      m.Write(1500, 0.572);
      colour(c, tw);
    }
    m.Write(1500, 0.572);
  };
  auto sc2 = [&](double s, double tw) {
    m.Write(1200, s);
    m.Write(1500, 0.5);
    for (int c : {0, 1, 2}) colour(c, tw);
  };
  auto pasokon = [&](double s, double p, double c) {
    m.Write(1200, s);
    for (int i : {0, 1, 2}) {
      m.Write(1500, p);
      colour(i, c);
    }
    m.Write(1500, p);
  };
  auto two_lines = [&](int sync, double ts, int porch, double tp,
                       double tw) {  // PD, MP, MN
    m.Write(sync, ts);
    m.Write(porch, tp);
    luma();
    send(y, tw);
    send(ry, tw);
    send(by, tw);
    m.m_wLine++;
    luma();
    send(y, tw);
  };
  auto mr = [&](double tw) {
    m.Write(1200, 9);
    m.Write(1500, 1);
    luma();
    send(y, tw);
    m.Write(tone(y[w - 1]), 0.1);
    send(ry, tw / 2);
    m.Write(tone(ry[w - 1]), 0.1);
    send(by, tw / 2);
    m.Write(tone(by[w - 1]), 0.1);
  };
  auto mono = [&](double tw) {
    m.Write(1200, 6);
    m.Write(1500, 2);
    luma();
    const std::vector<int> first = y;
    m.m_wLine++;
    luma();
    for (int x = 0; x < w; x++) y[x] = (y[x] + first[x]) / 2;
    send(y, tw);
  };
  auto mc = [&](double tw) {
    m.Write(NARROW_SYNC, 8.0);
    m.Write(NARROW_LOW, 0.5);
    for (int c : {0, 1, 2}) colour(c, tw);
  };

  switch (mode_) {
    case smR24:
      m.Write(1200, 6);
      m.Write(1500, 2);
      luma();
      send(y, 92);
      m.Write(1500, 3);
      m.Write(1900, 1);
      send(ry, 46);
      m.Write(2300, 3);
      m.Write(1900, 1);
      send(by, 46);
      m.m_wLine++;
      break;
    case smR36:
      m.Write(1200, 9);
      m.Write(1500, 3);
      luma();
      send(y, 88);
      m.Write(m.m_wLine & 1 ? 2300 : 1500, 4.5);
      m.Write(1900, 1.5);
      send(m.m_wLine & 1 ? by : ry, 44);
      break;
    case smR72:
      m.Write(1200, 9);
      m.Write(1500, 3);
      luma();
      send(y, 138);
      m.Write(1500, 4.5);
      m.Write(1900, 1.5);
      send(ry, 69);
      m.Write(2300, 4.5);
      m.Write(1900, 1.5);
      send(by, 69);
      break;
    case smAVT:
      for (int c : {0, 1, 2}) colour(c, 125);
      break;
    case smSCT1:
      scottie(138.24);
      break;
    case smSCT2:
      scottie(88.064);
      break;
    case smSCTDX:
      scottie(345.6);
      break;
    case smMRT1:
      martin(146.432);
      break;
    case smMRT2:
      martin(73.216);
      break;
    case smSC2_180:
      sc2(5.5437, 235.0);
      break;
    case smSC2_120:
      sc2(5.52248, 156.5);
      break;
    case smSC2_60:
      sc2(5.5006, 78.128);
      break;
    case smPD50:
      two_lines(1200, 20, 1500, 2.08, 91.520);
      break;
    case smPD90:
      two_lines(1200, 20, 1500, 2.08, 170.240);
      break;
    case smPD120:
      two_lines(1200, 20, 1500, 2.08, 121.600);
      break;
    case smPD160:
      two_lines(1200, 20, 1500, 2.08, 195.584);
      break;
    case smPD180:
      two_lines(1200, 20, 1500, 2.08, 183.040);
      break;
    case smPD240:
      two_lines(1200, 20, 1500, 2.08, 244.480);
      break;
    case smPD290:
      two_lines(1200, 20, 1500, 2.08, 228.800);
      break;
    case smP3:
      pasokon(5.208, 1.042, 133.333);
      break;
    case smP5:
      pasokon(7.813, 1.562375, 200.000);
      break;
    case smP7:
      pasokon(10.417, 2.083, 266.667);
      break;
    case smMR73:
      mr(138.0);
      break;
    case smMR90:
      mr(171.0);
      break;
    case smMR115:
      mr(220.0);
      break;
    case smMR140:
      mr(269.0);
      break;
    case smMR175:
      mr(337.0);
      break;
    case smML180:
      mr(176.5);
      break;
    case smML240:
      mr(236.5);
      break;
    case smML280:
      mr(277.5);
      break;
    case smML320:
      mr(317.5);
      break;
    case smMP73:
      two_lines(1200, 9, 1500, 1, 140.0);
      break;
    case smMP115:
      two_lines(1200, 9, 1500, 1, 223.0);
      break;
    case smMP140:
      two_lines(1200, 9, 1500, 1, 270.0);
      break;
    case smMP175:
      two_lines(1200, 9, 1500, 1, 340.0);
      break;
    case smRM8:
      mono(58.89709);
      break;
    case smRM12:
      mono(92.0);
      break;
    case smMN73:
      two_lines(NARROW_SYNC, 9, NARROW_LOW, 1, 140.0);
      break;
    case smMN110:
      two_lines(NARROW_SYNC, 9, NARROW_LOW, 1, 212.0);
      break;
    case smMN140:
      two_lines(NARROW_SYNC, 9, NARROW_LOW, 1, 270.0);
      break;
    case smMC110:
      mc(140.0);
      break;
    case smMC140:
      mc(180.0);
      break;
    case smMC180:
      mc(232.0);
      break;
  }
  m.m_wLine++;
}

}  // namespace sstv
