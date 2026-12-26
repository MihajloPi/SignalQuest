// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// UI-independent front end to the fldigi modems.
//
// Threading: run() owns the modem and executes everything that touches it.
// The public methods may be called from any thread; they queue work that
// run() performs between audio blocks. Listener and AudioIO are called on
// the run() thread.
#ifndef FLDIGI_HEADLESS_ENGINE_H_
#define FLDIGI_HEADLESS_ENGINE_H_

#include "apt/apt_codec.h"
#include <stddef.h>

#include <functional>
#include <string>
#include <vector>

class modem;

namespace headless {

enum class Text {
  kRx = 0,
  kTx = 1,
  kCtrl = 2,
  kSecondary = 3,
  // 4 is for status messages in the C API.
  kCallsign = 5  // of the station that sends a picture
};
// What received a picture: the chosen mode, or one of the receivers that
// listen for pictures in every mode.
enum class ImageSource { kMode = 0, kSstv = 1, kKgstv = 2, kApt = 3 };
enum class State {
  kStopped = 0,
  kReceiving = 1,
  kTransmitting = 2,
  kTuning = 3
};

class AudioIO {
 public:
  virtual ~AudioIO() {}
  /// Blocks for up to one buffer; may return fewer than n samples, or 0.
  virtual size_t Read(float *buf, size_t n, int samplerate) = 0;
  virtual void Write(const float *buf, size_t n, int samplerate) = 0;
  virtual void BeginRx() {}
  virtual void BeginTx() {}
  /// Returns once everything written has been played.
  virtual void EndTx() {}
};

class Listener {
 public:
  virtual ~Listener() {}
  virtual void OnText(Text, const std::string & /*utf8*/) {}
  /// The last characters of kRx and kCtrl were wrong. Better ones follow.
  virtual void OnTextUndo(int /*characters*/) {}
  virtual void OnStatus(const std::string &) {}
  virtual void OnMode(int /*mode*/) {}
  virtual void OnFrequency(double) {}
  virtual void OnBandwidth(int) {}
  virtual void OnMetric(double) {}
  virtual void OnState(State) {}
  /// Speed of the received Morse code in WPM; 0 while it is not certain
  virtual void OnCwSpeed(int) {}
  /// Power in each 1 Hz bin starting at 0 Hz, and the audio peak (0..1)
  virtual void OnSpectrum(const std::vector<double> &, double /*peak*/) {}
  /// Signal-to-noise ratio in dB in 2500 Hz, or SnrMeter::kNoSignal
  virtual void OnSnr(double) {}
  /// One column of Feld Hell video, 0..255
  virtual void OnRaster(const int *, int /*len*/) {}
  virtual void OnImageBegin(int /*w*/, int /*h*/) {}
  virtual void OnImageResize(int /*h*/) {}
  virtual void OnImageByte(int /*pos*/, unsigned char) {}
  virtual void OnImageBlock(int /*pos*/, const unsigned char *, int /*size*/) {}
  /// Both channels of a row of an APT picture, which can be shown in two ways
  virtual void OnImageChannels(int /*row*/, const std::vector<unsigned char> &,
                               const apt::Announcement &) {}
  /// How much of a picture has been sent, 0..1
  // Both are parts from 0 to 1; scan is -1 while no picture row is sent.
  virtual void OnTransmitProgress(double /*part*/, double /*scan*/) {}
  /// A picture is complete and worth keeping
  virtual void OnImageDone(ImageSource) {}
};

/// id is the trx_mode, plus kVariantStep * n for the preset speeds of a mode
struct ModeInfo {
  int id;
  const char *name;
  const char *group;
  bool can_transmit;
};
const int kVariantStep = 1000;
/// The modes this build can run, in menu order.
const std::vector<ModeInfo> &Modes();

void SetAudio(AudioIO *);
void SetListener(Listener *);

/// Runs the transmit/receive loop until quit() is called.
void Run();
void Quit();

void SetMode(int mode, int freq = 0);
/// Indices into rtty::BAUD, rtty::SHIFT and rtty::BITS
void SetCustomRtty(int baud, int shift, int bits);
void SetFrequency(double);
/// How far from the next frequency to look for the CW signal, in Hz
void SetCwSearch(double hz);
/// Queue text; transmission starts if necessary. With end = true the modem
/// returns to receive when the queue is empty.
void Transmit(const std::string &utf8, bool end);
/// Sends RGB pixels in the size of PictureSize(). Only for SSTV, KG-STV and APT.
void TransmitPicture(std::vector<unsigned char> rgb);
/// A picture between the text of an MFSK transmission.
struct RadiogramPicture {
  int width, height;
  bool color;
  /// 8, 4 or 2; fewer are faster and more sensitive to noise.
  int samples_per_byte;
  std::vector<unsigned char> rgb;
};
/// Stands for the next picture in the text for Transmit().
const char kPictureMark = 0x05;
/// Sends the pictures in the places of the marks. Only for the MFSK modes that
/// support pictures: 16, 32, 64 and 128.
void TransmitRadiogram(const std::string &utf8,
                       std::vector<RadiogramPicture> pictures);
/// The size of the pictures that a mode sends; false if it does not send any. A
/// height of 0 stands for any height.
bool PictureSize(int mode, int *width, int *height);
void Tune();
/// Finish sending. Immediate drops unsent text.
void Receive(bool immediate);
/// Run f on the engine thread, e.g. to change progdefaults.
void Post(std::function<void()> f);

// Called by the headless picture code
// A counted picture is done when all its bytes have been written once.
void ImageBegin(int w, int h, bool counted = false);
void ImageByte(int pos, unsigned char data);
void ImageBlock(int pos, const unsigned char *data, int size);
void ImageChannels(int row, const std::vector<unsigned char> &grey,
                   const apt::Announcement &about);
void ImageDone(ImageSource source = ImageSource::kMode);
// Receive SSTV and KG-STV pictures also while another mode is chosen, and with
// follow change to the mode of a recognized one; engine thread only.
void WatchPictures(bool on, bool follow = false);
// True while a counted picture is incomplete.
bool ImagePending();
// Prepares the picture that the modem sends after kPictureMark.
void LoadMfskPicture(modem *mfsk_modem, const RadiogramPicture &picture);
void TransmitProgress(double part, double scan);
void ImageResize(int h);  ///< same width, contents kept
void EmitText(Text, const std::string &utf8);

/// The next transmission begins with the RSID [times] times. For the engine
/// thread.
void RepeatRsidOnce(int times);

}  // namespace headless

#endif  // FLDIGI_HEADLESS_ENGINE_H_
