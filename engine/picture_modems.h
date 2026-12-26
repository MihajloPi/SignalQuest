// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// SSTV, KG-STV and APT as fldigi modems. Desktop fldigi does not have them.
#ifndef FLDIGI_HEADLESS_PICTURE_MODEMS_H_
#define FLDIGI_HEADLESS_PICTURE_MODEMS_H_

#include <samplerate.h>

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

#include "apt/apt_codec.h"
#include "kgstv/modem.h"
#include "modem.h"
#include "sstv/sstv_codec.h"

namespace headless {

// A modem that sends one picture per transmission.
class PictureModem : public modem {
 public:
  // RGB pixels in the size that PictureSize() returns for the mode.
  void set_picture(std::vector<uint8_t> rgb) { picture_ = std::move(rgb); }

  void init() override;
  void restart() override {}
  // Like init(), but goes on with what is being received.
  void Adopt();
  int rx_process(const double* samples, int count) override;
  int tx_process() override;
  // They have fixed tones, wherever the user taps.
  void set_freq(double frequency) override;
  // The mode of the signal that is being received, or -1.
  virtual int received_mode() const = 0;

 protected:
  PictureModem(trx_mode picture_mode, int sample_rate, double center,
               double width);

  // Returns the signal quality from 0 to 1.
  virtual double Receive(const double* samples, int count) = 0;
  // Fills in up to count samples between -1 and 1. Returns 0 at the end.
  virtual int Generate(double* samples, int count) = 0;
  virtual double progress() const = 0;
  // True while a picture is arriving.
  virtual bool receiving() const = 0;
  // The part of the picture's rows sent so far, or -1.
  virtual double scan() const { return -1; }

  std::vector<uint8_t> picture_;

 private:
  friend class PictureWatch;

  const double center_;
  std::vector<double> buffer_;
};

class SstvModem : public PictureModem, private sstv::Receiver::Sink {
 public:
  SstvModem();

  // The format to send, by position in the list of formats. The receiver
  // recognizes the format itself.
  static void SetTransmitFormat(int index);
  static void SetDetector(int detector);
  static void SetDifferentiator(bool on);

  void rx_init() override;
  void tx_init() override;
  int received_mode() const override;

 private:
  double Receive(const double* samples, int count) override;
  int Generate(double* samples, int count) override;
  double progress() const override { return transmitter_.progress(); }
  double scan() const override { return transmitter_.scan(); }
  bool receiving() const override { return announced_; }

  void PictureBegin(int format, int width, int height) override;
  void PictureRows(const sstv::Rgb& rgb, int first, int last) override;
  void PictureEnd(int rows) override;
  void Callsign(const std::string& callsign) override;

  sstv::Receiver receiver_;
  sstv::Transmitter transmitter_;
  int format_ = 0;
  int width_ = 0;
  int height_ = 0;
  bool announced_ = false;  // Enough rows have arrived.
};

class KgstvModem : public PictureModem {
 public:
  KgstvModem();

  static void SetTransmitFormat(bool four_level, bool fec);
  // Index into kgstv::kScales.
  static void SetScale(int scale);

  void rx_init() override;
  void tx_init() override;
  int received_mode() const override { return received_mode_; }

 private:
  double Receive(const double* samples, int count) override;
  int Generate(double* samples, int count) override;
  double progress() const override { return transmitter_.progress(); }

  bool receiving() const override { return receiving_picture_; }
  void OnFrame(const kgstv::Frame& frame);
  void OnTile(const kgstv::Frame& frame);
  void FinishPicture();

  kgstv::Receiver receiver_;
  kgstv::Transmitter transmitter_;
  std::string callsign_;          // Of the station being received.
  std::string picture_callsign_;  // Of the last picture.
  std::vector<bool> tiles_;       // Received ones of the last picture.
  bool receiving_picture_ = false;
  int received_mode_ = -1;
  int idle_samples_ = 0;  // Since the last packet.
};

class AptModem : public PictureModem, private apt::Receiver::Sink {
 public:
  AptModem();

  static void SetTransmitFormat(apt::Format format);
  /// Sends what SSB radios let through, or else the standard signal.
  static void SetSsb(bool on);

  void rx_init() override;
  void tx_init() override;
  void set_freq(double frequency) override;
  int received_mode() const override { return received_mode_; }

 private:
  double Receive(const double* samples, int count) override;
  int Generate(double* samples, int count) override;
  double progress() const override { return transmitter_.progress(); }
  double scan() const override { return transmitter_.scan(); }
  bool receiving() const override { return receiver_.receiving(); }

  void PictureBegin(const apt::Announcement& a) override;
  void PictureRow(int row, const std::vector<uint8_t>& channels) override;
  void PictureEnd(int rows, const apt::Announcement& a) override;

  apt::Receiver receiver_;
  apt::Transmitter transmitter_;
  apt::Announcement about_;
  // Every row, because the end can tell that it is another kind of picture.
  std::vector<uint8_t> channels_;
  std::vector<uint8_t> rgb_;
  int received_mode_ = -1;
};

// Receives pictures of the other picture modes while a mode is chosen, for
// the automatic mode.
class PictureWatch {
 public:
  PictureWatch();
  ~PictureWatch();

  // The chosen mode receives its own pictures, so that one is left out: the
  // SSTV receiver has global state and cannot run twice.
  void Listen(const float* samples, int count, int rate, trx_mode chosen);
  void Reset();
  // Hands over the receiver of a recognized signal, or returns null. The sound
  // that follows has to be given to its rx_process().
  std::unique_ptr<PictureModem> Take(int* mode);

 private:
  // Converts the sample rate and feeds one receiver.
  struct Branch {
    const trx_mode mode;
    std::unique_ptr<PictureModem> modem;
    SRC_STATE* resampler = nullptr;
    bool active = false;
  };
  static void Feed(Branch* branch, const float* samples, int count, int rate);

  Branch branches_[3] = {{MODE_SSTV}, {MODE_KGSTV}, {MODE_APT}};
  int rate_ = 8000;
};

}  // namespace headless

#endif  // FLDIGI_HEADLESS_PICTURE_MODEMS_H_
