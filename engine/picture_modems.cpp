// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "picture_modems.h"

#include <config.h>

#include <algorithm>
#include <cstring>
#include <utility>

#include "configuration.h"
#include "fl_digi.h"
#include "headless/engine.h"
#include "kgstv/image_codec.h"
#include "kgstv/protocol.h"
#include "status.h"

// Referenced by the table of modes.
modem* sstv_modem = nullptr;
modem* kgstv_modem = nullptr;
modem* apt_modem = nullptr;

namespace headless {
namespace {

constexpr int kBlockSize = 512;
constexpr int kKgstvWidth = kgstv::kTilesX * kgstv::kTileSize;
constexpr int kKgstvHeight = kgstv::kTilesY * kgstv::kTileSize;
constexpr int kTileCount = kgstv::kTilesX * kgstv::kTilesY;
// A picture whose end packets were all missed ends after this silence. The
// longest packet takes seven seconds.
constexpr int kMaxIdleSamples = 15 * kgstv::kSampleRate;

// Noise can look like the start of a picture, but loses the synchronization
// after 16 rows.
constexpr int kConvincingRows = 24;

constexpr int kMinAptRows = 24;

int sstv_format = 0;
bool kgstv_four_level = false;
bool kgstv_fec = false;
int kgstv_scale = 10;
apt::Format apt_format = apt::Format::kMono;
bool apt_ssb = false;
sstv::Detector detector = sstv::Detector::kHilbert;
bool differentiator = false;

// KG-STV text is Shift JIS. Converts what fits into one byte.
std::string ShiftJisToUtf8(const std::string& text) {
  std::string utf8;
  for (size_t i = 0; i < text.size(); ++i) {
    const uint8_t c = text[i];
    if (c == '\r' || c == '\0') continue;
    if (c < 0x80) {
      utf8 += static_cast<char>(c);
    } else if (c >= 0xA1 && c <= 0xDF) {  // Half-width katakana.
      const int code = 0xFF61 + c - 0xA1;
      utf8 += static_cast<char>(0xE0 | (code >> 12));
      utf8 += static_cast<char>(0x80 | ((code >> 6) & 0x3F));
      utf8 += static_cast<char>(0x80 | (code & 0x3F));
    } else {
      ++i;
      utf8 += '?';
    }
  }
  return utf8;
}

}  // namespace

PictureModem::PictureModem(trx_mode picture_mode, int sample_rate,
                           double center, double width)
    : center_(center), buffer_(kBlockSize) {
  mode = picture_mode;
  samplerate = sample_rate;
  symlen = kBlockSize;
  bandwidth = width;
  cap |= CAP_RX | CAP_TX;
}

void PictureModem::init() {
  modem::init();
  set_bandwidth(bandwidth);
  rx_init();
}

void PictureModem::Adopt() {
  modem::init();
  set_bandwidth(bandwidth);
}

void PictureModem::set_freq(double) {
  // The one of fldigi moves signals that are too wide for an SSB radio.
  frequency = tx_frequency = center_;
  put_freq(center_);
}

int PictureModem::rx_process(const double* samples, int count) {
  display_metric(100 * Receive(samples, count));
  return 0;
}

int PictureModem::tx_process() {
  if (get_stopflag()) return -1;
  const int count = Generate(buffer_.data(), kBlockSize);
  if (count == 0) return -1;
  start_deadman();  // The length of a picture is limited anyway.
  TransmitProgress(progress(), scan());
  ModulateXmtr(buffer_.data(), count);
  return 0;
}

SstvModem::SstvModem()
    : PictureModem(MODE_SSTV, sstv::kSampleRate, 1900, 800), receiver_(this) {}

void SstvModem::SetTransmitFormat(int index) {
  sstv_format = sstv::FormatAt(index);
}

void SstvModem::SetDetector(int value) {
  if (value >= 0 && value <= 2) detector = static_cast<sstv::Detector>(value);
}

void SstvModem::SetDifferentiator(bool on) { differentiator = on; }

int SstvModem::received_mode() const {
  if (!announced_) return -1;
  int index = 0;
  while (sstv::FormatAt(index) != format_) ++index;
  return MODE_SSTV + index * kVariantStep;
}

void SstvModem::rx_init() { receiver_.Reset(); }

void SstvModem::tx_init() {
  receiver_.Reset();
  transmitter_.Start(sstv_format, picture_, progdefaults.myCall);
}

double SstvModem::Receive(const double* samples, int count) {
  receiver_.SetDetector(detector, differentiator);
  receiver_.Process(samples, count);
  return receiver_.quality();
}

int SstvModem::Generate(double* samples, int count) {
  return transmitter_.Read(samples, count);
}

void SstvModem::PictureBegin(int format, int width, int height) {
  format_ = format;
  width_ = width;
  height_ = height;
  announced_ = false;
}

void SstvModem::PictureRows(const sstv::Rgb& rgb, int first, int last) {
  if (!announced_) {
    // The picture is also redrawn as a whole, even when it was a false start.
    const bool redrawn = last - first > 4;
    if (redrawn || last < kConvincingRows) return;
    announced_ = true;
    ImageBegin(width_, height_);
    put_status((std::string("Receiving ") + sstv::FormatName(format_)).c_str());
    first = 0;
  }
  const int stride = width_ * 3;
  ImageBlock(first * stride, &rgb[first * stride], (last - first) * stride);
}

void SstvModem::PictureEnd(int rows) {
  if (!announced_) return;
  announced_ = false;
  put_status("End of picture");
  // Shorter ones are not worth keeping.
  if (rows >= height_ / 8) ImageDone(ImageSource::kSstv);
}

void SstvModem::Callsign(const std::string& callsign) {
  put_status(("Picture from " + callsign).c_str());
  EmitText(Text::kCallsign, callsign);
}

KgstvModem::KgstvModem()
    : PictureModem(MODE_KGSTV, kgstv::kSampleRate, 1500, 1200),
      receiver_([this](const kgstv::Frame& frame) { OnFrame(frame); }) {}

void KgstvModem::SetTransmitFormat(bool four_level, bool fec) {
  kgstv_four_level = four_level;
  kgstv_fec = fec;
}

void KgstvModem::SetScale(int scale) {
  kgstv_scale = std::min(kgstv::kScaleCount - 1, std::max(0, scale));
}

void KgstvModem::rx_init() {
  receiver_.Reset();
  received_mode_ = -1;
  FinishPicture();
}

void KgstvModem::tx_init() {
  std::string callsign = progdefaults.myCall;
  if (!picture_.empty()) {
    transmitter_.Start(
        kgstv::MakeImageFrames(picture_, callsign.empty() ? "NOCALL" : callsign,
                               kgstv_four_level, kgstv_fec, kgstv_scale));
    picture_.clear();
    return;
  }
  std::string text = callsign.empty() ? "" : callsign + ">";
  int c;
  while ((c = get_tx_char()) != GET_TX_CHAR_ETX && c != GET_TX_CHAR_NODATA) {
    if (c != '\r') text += static_cast<char>(c);
  }
  while (!text.empty() && text.back() == '\n') text.pop_back();
  for (char echo : text + "\n") put_echo_char(echo);
  transmitter_.Start({kgstv::MakeTextFrame(kgstv::Command::kText, text,
                                           kgstv_four_level, kgstv_fec)});
}

int KgstvModem::Generate(double* samples, int count) {
  return transmitter_.Read(samples, count);
}

double KgstvModem::Receive(const double* samples, int count) {
  idle_samples_ += count;
  receiver_.Process(samples, count);
  if (idle_samples_ > kMaxIdleSamples) FinishPicture();
  const bool active = idle_samples_ < kgstv::kSampleRate * 8;
  return active ? receiver_.quality() : 0;
}

void KgstvModem::OnFrame(const kgstv::Frame& frame) {
  idle_samples_ = 0;
  if (!frame.crc_ok) return;
  // In the order of the list of modes.
  received_mode_ =
      MODE_KGSTV +
      (2 * frame.header.four_level + frame.header.fec) * kVariantStep;
  switch (frame.header.command) {
    case kgstv::Command::kCallsign: {
      const std::string callsign = ShiftJisToUtf8(frame.Text());
      if (callsign == callsign_) return;
      FinishPicture();
      callsign_ = callsign;
      put_status(("Receiving from " + callsign).c_str());
      EmitText(Text::kCallsign, callsign);
      break;
    }
    case kgstv::Command::kText:
      EmitText(Text::kRx, ShiftJisToUtf8(frame.Text()) + "\n");
      break;
    case kgstv::Command::kImage:
    case kgstv::Command::kRepair:
      OnTile(frame);
      break;
    case kgstv::Command::kRequest:
      put_status((callsign_ + " asks for missing parts").c_str());
      break;
    case kgstv::Command::kEnd:
    case kgstv::Command::kAbort:
      FinishPicture();
      callsign_.clear();
      break;
  }
}

void KgstvModem::OnTile(const kgstv::Frame& frame) {
  const kgstv::Header& header = frame.header;
  if (!receiving_picture_) {
    // A repair completes the last picture of the same station.
    if (header.command == kgstv::Command::kRepair &&
        (tiles_.empty() || callsign_ != picture_callsign_)) {
      return;
    }
    if (header.command == kgstv::Command::kImage) {
      ImageBegin(kKgstvWidth, kKgstvHeight);
      tiles_.assign(kTileCount, false);
      picture_callsign_ = callsign_;
    }
    receiving_picture_ = true;
  }
  kgstv::Tile tile;
  if (!kgstv::DecodeTile(frame.payload, header.scale, &tile)) return;
  for (int row = 0; row < kgstv::kTileSize; ++row) {
    const int y = header.y * kgstv::kTileSize + row;
    const int x = header.x * kgstv::kTileSize;
    ImageBlock((y * kKgstvWidth + x) * 3, &tile[row * kgstv::kTileSize * 3],
               kgstv::kTileSize * 3);
  }
  tiles_[header.y * kgstv::kTilesX + header.x] = true;
  const int received = std::count(tiles_.begin(), tiles_.end(), true);
  put_status((picture_callsign_ + ": " + std::to_string(received) + " of " +
              std::to_string(kTileCount) + " parts")
                 .c_str());
}

void KgstvModem::FinishPicture() {
  if (!receiving_picture_) return;
  receiving_picture_ = false;
  if (std::count(tiles_.begin(), tiles_.end(), true) >= kTileCount / 8) {
    ImageDone(ImageSource::kKgstv);
  }
}

AptModem::AptModem()
    : PictureModem(MODE_APT, apt::kSampleRate, apt::kCarrierHz,
                   apt::kWordsPerSecond),
      receiver_(this) {}

void AptModem::SetTransmitFormat(apt::Format format) { apt_format = format; }

void AptModem::SetSsb(bool on) { apt_ssb = on; }

void AptModem::set_freq(double) {
  frequency = tx_frequency = apt_ssb ? apt::kSsbCarrierHz : apt::kCarrierHz;
  put_freq(frequency);
}

void AptModem::rx_init() {
  receiver_.Reset();
  received_mode_ = -1;
}

void AptModem::tx_init() {
  receiver_.Reset();
  transmitter_.Start(std::move(picture_), apt_format, apt_ssb);
  picture_.clear();
}

double AptModem::Receive(const double* samples, int count) {
  receiver_.Process(samples, count);
  return receiver_.quality();
}

int AptModem::Generate(double* samples, int count) {
  return transmitter_.Read(samples, count);
}

void AptModem::PictureBegin(const apt::Announcement& a) {
  about_ = a;
  channels_.clear();
  received_mode_ = MODE_APT + static_cast<int>(a.format) * kVariantStep;
  const bool color = a.format == apt::Format::kColor;
  const int width = apt::RenderedWidth(a, color);
  rgb_.resize(3 * width);
  ImageBegin(width, 1);
  put_status(color                            ? "Receiving APT colour"
             : a.format == apt::Format::kWide ? "Receiving APT wide"
                                              : "Receiving APT");
}

void AptModem::PictureRow(int row, const std::vector<uint8_t>& channels) {
  apt::RenderRow(channels.data(), about_, about_.format == apt::Format::kColor,
                 rgb_.data());
  if (row > 0) ImageResize(row + 1);
  ImageBlock(row * rgb_.size(), rgb_.data(), rgb_.size());
  ImageChannels(row, channels, about_);
  channels_.insert(channels_.end(), channels.begin(), channels.end());
}

void AptModem::PictureEnd(int rows, const apt::Announcement& a) {
  if (!(a == about_)) {
    const std::vector<uint8_t> channels = std::move(channels_);
    const auto begin = channels.begin();
    constexpr int kRow = 2 * apt::kChannelWidth;
    PictureBegin(a);
    for (int row = 0; row < rows; ++row) {
      PictureRow(row, {begin + row * kRow, begin + (row + 1) * kRow});
    }
  }
  put_status("End of picture");
  // Shorter ones are not worth keeping.
  if (rows < kMinAptRows) return;
  ImageResize(rows);
  ImageDone(ImageSource::kApt);
}

PictureWatch::PictureWatch() {
  int error;
  for (Branch& branch : branches_) {
    // The other one weakens what is above 3.2 kHz.
    branch.resampler = src_new(
        branch.mode == MODE_APT ? SRC_SINC_MEDIUM_QUALITY : SRC_SINC_FASTEST, 1,
        &error);
  }
}

PictureWatch::~PictureWatch() {
  for (Branch& branch : branches_) src_delete(branch.resampler);
}

void PictureWatch::Reset() {
  for (Branch& branch : branches_) branch.active = false;
}

void PictureWatch::Listen(const float* samples, int count, int rate,
                          trx_mode chosen) {
  rate_ = rate;
  const Branch* receiving = nullptr;
  for (const Branch& branch : branches_) {
    if (branch.active && branch.modem->receiving()) receiving = &branch;
  }
  for (Branch& branch : branches_) {
    // A picture of the chosen mode must not be replaced by a false alarm.
    if (branch.mode == chosen || ImagePending() ||
        (receiving != nullptr && receiving != &branch)) {
      branch.active = false;
      continue;
    }
    // Only made here, because modems need the configuration. An SSTV receiver
    // must not be made while the engine uses another one.
    if (!branch.modem) {
      if (branch.mode == MODE_SSTV) {
        branch.modem.reset(new SstvModem);
      } else if (branch.mode == MODE_KGSTV) {
        branch.modem.reset(new KgstvModem);
      } else {
        branch.modem.reset(new AptModem);
      }
    }
    Feed(&branch, samples, count, rate);
  }
}

std::unique_ptr<PictureModem> PictureWatch::Take(int* mode) {
  for (Branch& branch : branches_) {
    if (!branch.active || branch.modem->received_mode() < 0) continue;
    *mode = branch.modem->received_mode();
    // The resampler still holds the last samples.
    Feed(&branch, nullptr, 0, rate_);
    branch.active = false;
    return std::move(branch.modem);
  }
  return nullptr;
}

void PictureWatch::Feed(Branch* branch, const float* samples, int count,
                        int rate) {
  if (!branch->active) {
    branch->active = true;
    src_reset(branch->resampler);
    branch->modem->rx_init();
  }
  constexpr int kMaxOutput = 512;
  float output[kMaxOutput];
  double block[kMaxOutput];
  SRC_DATA data = SRC_DATA();
  const float none = 0;
  data.end_of_input = samples == nullptr;
  data.src_ratio = branch->modem->get_samplerate() / static_cast<double>(rate);
  data.data_in = samples ? samples : &none;
  data.input_frames = count;
  data.data_out = output;
  data.output_frames = kMaxOutput;
  src_set_ratio(branch->resampler, data.src_ratio);
  do {
    if (src_process(branch->resampler, &data)) return;
    std::copy(output, output + data.output_frames_gen, block);
    if (data.output_frames_gen > 0)
      branch->modem->Receive(block, data.output_frames_gen);
    data.data_in += data.input_frames_used;
    data.input_frames -= data.input_frames_used;
  } while (data.input_frames > 0 || data.output_frames_gen == kMaxOutput);
}

}  // namespace headless
