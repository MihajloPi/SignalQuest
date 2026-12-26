// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Automatic Picture Transmission, as sent by the NOAA weather satellites: an
// amplitude modulated tone of 2400 Hz with 4160 words in a second. Each of the
// two lines in a second holds a synchronization pattern, a picture and
// calibration values, twice: for channel A and channel B.
//
// Color is an addition. Channel A stays the picture in black and white, which
// any program for APT shows. Channel B holds Cb in its left half and Cr in its
// right half. Its space, which is black or white otherwise, is grey.
#ifndef SIGNALQUEST_APT_APT_CODEC_H_
#define SIGNALQUEST_APT_APT_CODEC_H_

#include <complex>
#include <cstdint>
#include <vector>

#include "apt/apt_demodulator.h"
#include "dsp/kernels.h"

namespace apt {

constexpr int kSampleRate = 11025;
constexpr double kCarrierHz = 2400;
/// Lower for SSB radios, so that the end of their filter is further away.
constexpr double kSsbCarrierHz = 2300;
constexpr double kWordsPerSecond = 4160;
constexpr int kLineWords = 2080;
/// Pixels of one channel in a line.
constexpr int kChannelWidth = 909;
/// Lines before the picture, in which receivers find the signal and settle.
/// They carry the preamble, see apt_codec.cpp.
constexpr int kLeadLines = 16;
/// Lines after it with the postamble, for receivers that missed the preamble.
constexpr int kTailLines = 8;

enum class Format {
  kMono = 0,   // the same picture in both channels, as in satellite pictures
  kColor = 1,  // brightness in channel A, color in channel B
  kWide = 2,   // the left half in channel A, the right half in channel B
};

/// Pixels in a row of a picture to send.
constexpr int PictureWidth(Format format) {
  return format == Format::kWide ? 2 * kChannelWidth : kChannelWidth;
}

/// What a receiver knows about a picture.
struct Announcement {
  Format format = Format::kMono;
  /// Width of the picture in quarters of the full one, between black margins.
  /// 0 without a preamble: then the format is a guess.
  int quarters = 0;
};
inline bool operator==(const Announcement& a, const Announcement& b) {
  return a.format == b.format && a.quarters == b.quarters;
}

/// Pixels in a row of a received picture that is shown in color or not. If its
/// format was announced and is shown, that is the picture without margins.
/// Otherwise both channels are side by side when it is not in color.
int RenderedWidth(const Announcement& a, bool color);
/// Makes such a row from both channels of a line, 2 * kChannelWidth values.
void RenderRow(const uint8_t* channels, const Announcement& a, bool color,
               uint8_t* rgb);

class Transmitter {
 public:
  /// Takes RGB pixels, PictureWidth() in a row and any number of rows.
  ///
  /// The standard signal reaches from 320 to 4480 Hz. The one for SSB radios
  /// has only the lower sideband, which holds the whole picture, and reaches
  /// from 220 to 2600 Hz.
  void Start(std::vector<uint8_t> rgb, Format format, bool ssb);
  /// Writes up to count samples between -1 and 1. Returns 0 at the end.
  int Read(double* samples, int count);
  /// From 0 to 1.
  double progress() const;
  /// The part of the picture's rows sent so far, or -1 before them.
  double scan() const;

 private:
  void MakeLine(int line, uint8_t* words) const;

  std::vector<uint8_t> rgb_;
  Format format_ = Format::kMono;
  int rows_ = 0;
  int quarters_ = 4;  // what is not black, see Announcement
  // Three lines, because each sample depends on the words around it.
  std::vector<uint8_t> words_;
  int first_line_ = 0;  // of words_
  int64_t sample_ = 0;
  int64_t sample_count_ = 0;
  dsp::FloatBuffer taps_, past_;  // for SSB
};

class Receiver {
 public:
  class Sink {
   public:
    virtual ~Sink() = default;
    virtual void PictureBegin(const Announcement& a) = 0;
    /// Both channels of a line, for RenderRow().
    virtual void PictureRow(int row, const std::vector<uint8_t>& channels) = 0;
    /// Its postamble may tell more than was known at the beginning.
    virtual void PictureEnd(int rows, const Announcement& a) = 0;
  };

  explicit Receiver(Sink* sink);

  void Process(const double* samples, int count);
  /// Ends the picture.
  void Reset();
  /// How well the synchronization fits, from 0 to 1.
  double quality() const { return quality_; }
  bool receiving() const { return begun_; }
  bool single_sideband() const { return demodulator_.single_sideband(); }
  double offset_hz() const { return demodulator_.offset_hz(); }

  /// The contents of a line before or after the picture.
  struct Preamble {
    Announcement about;
    bool after = false;  // the picture
    int left = 0;        // lines that follow
    int rows = 0;        // of the picture, or 0
  };

 private:
  // The brightness, found in one of two ways.
  struct Level {
    std::vector<float> samples;
    // While searching: how well the last lines fitted at each place in a line.
    std::vector<float> matches;
    float match = 0;                   // of the last lines, averaged
    float black = 0, white = 0;        // from the synchronization
    float darkest = 0, brightest = 0;  // of the picture, without outliers
  };

  static float At(const Level& level, int64_t first, double position);
  // How well the pattern that begins each channel fits at this sample, from -1
  // to 1.
  float MatchSync(const Level& level, double position, bool channel_b) const;
  // The same for a whole line, with the patterns of both channels. Other
  // signals can imitate one, but not both.
  float MatchLine(const Level& level, double start, double samples) const;
  void Search();
  void Lock(double start);
  void FollowLine();
  void Choose(double start);
  void Calibrate(const std::vector<float>& words, Level* level) const;
  std::vector<float> ReadWords(const Level& level, double start) const;
  void DecodeLine(double start);
  bool FindPostamble(const Preamble& p);
  void Begin(const Announcement& a);
  void Emit(const std::vector<float>& words);
  void End();

  Sink* const sink_;
  Demodulator demodulator_;
  Level levels_[2];          // from the demodulator, and the envelope
  int used_ = 0;             // the better one of levels_
  int64_t level_start_ = 0;  // number of the first sample in levels_

  int64_t search_ = 0;  // next sample to compare
  double best_start_ = 0;
  float best_match_ = 0;

  bool locked_ = false;
  double line_start_ = 0;
  double line_samples_ = 0;
  // Lines that did not fit, since two in a row did.
  int missed_ = 0;
  bool fits_ = false;  // the current line
  int good_ = 0;
  float grey_ = 0;  // of the color channels, where there is no color
  double quality_ = 0;
  Announcement about_;
  // The first line of a postamble that was read, and where the picture ended.
  Preamble postamble_;
  int postamble_row_ = -1;
  int tail_left_ = kTailLines;

  // Lines until it is known whether they are in color.
  std::vector<std::vector<float>> waiting_;
  bool begun_ = false;
  bool color_ = false;
  int row_ = 0;

  // From the preamble.
  bool announced_ = false;
  int skip_ = 0;  // its lines that still follow
  int rows_ = 0;  // of the picture, or 0
  bool done_ = false;
  double oldest_ = 0;  // where the last picture ended
};

}  // namespace apt

#endif  // SIGNALQUEST_APT_APT_CODEC_H_
