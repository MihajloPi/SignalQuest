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
/// Black lines before the picture, in which receivers find the start.
constexpr int kLeadLines = 8;
/// Black lines after it, because receivers lose the last ones.
constexpr int kTailLines = 3;

class Transmitter {
 public:
  /// Takes RGB pixels, kChannelWidth in a row and any number of rows. Without
  /// color both channels hold the picture in black and white.
  ///
  /// The standard signal reaches from 320 to 4480 Hz. The one for SSB radios
  /// has only the lower sideband, which holds the whole picture, and reaches
  /// from 220 to 2600 Hz.
  void Start(std::vector<uint8_t> rgb, bool color, bool ssb);
  /// Writes up to count samples between -1 and 1. Returns 0 at the end.
  int Read(double* samples, int count);
  /// From 0 to 1.
  double progress() const;
  /// The part of the picture's rows sent so far, or -1 before them.
  double scan() const;

 private:
  void MakeLine(int line, uint8_t* words) const;

  std::vector<uint8_t> rgb_;
  bool color_ = false;
  int rows_ = 0;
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
    /// Color pictures are kChannelWidth wide, others show both channels side by
    /// side.
    virtual void PictureBegin(int width) = 0;
    virtual void PictureRow(int row, const std::vector<uint8_t>& rgb) = 0;
    virtual void PictureEnd(int rows) = 0;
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

 private:
  float At(double position) const;
  // How well the pattern that begins each channel fits at this sample, from -1
  // to 1.
  float MatchSync(double position, bool channel_b) const;
  // The same for a whole line, with the patterns of both channels. Other
  // signals can imitate one, but not both.
  float MatchLine(double start, double samples) const;
  void Search();
  void Lock(double start);
  void FollowLine();
  void DecodeLine(double start);
  void Emit(const std::vector<float>& words);
  void End();

  Sink* const sink_;
  Demodulator demodulator_;
  std::vector<float> level_;  // of the tone
  int64_t level_start_ = 0;   // number of the first sample in level_

  // While searching: how well the last lines fitted at each place in a line.
  std::vector<float> matches_;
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
  float black_ = 0, white_ = 0;
  float grey_ = 0;  // of the color channels, where there is no color
  double quality_ = 0;

  // Lines until it is known whether they are in color.
  std::vector<std::vector<float>> waiting_;
  bool begun_ = false;
  bool color_ = false;
  int row_ = 0;
};

}  // namespace apt

#endif  // SIGNALQUEST_APT_APT_CODEC_H_
