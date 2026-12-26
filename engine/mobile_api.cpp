// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "mobile_api.h"

#include <config.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>
#include <thread>

#include "android_audio.h"
#include "configuration.h"
#include "dsp/sound_spectrum.h"
#include "fl_digi.h"
#include "headless/engine.h"
#include "monitor.h"
#include "photo.h"
#include "picture_modems.h"
#include "snr_meter.h"
#include "status.h"
#include "trx.h"
#include "wefax.h"

#define API extern "C" __attribute__((visibility("default")))

namespace {

struct Run {
  int kind;
  std::string text;
};
const size_t kMaxText = 256 * 1024;

struct Store : headless::Listener {
  std::mutex m;
  FdStatus st;
  std::deque<Run> text;
  size_t text_bytes = 0;
  // Signal strength from 0 to 255, drawn with the colors of `palette`
  std::vector<uint8_t> wf = std::vector<uint8_t>(FD_WF_HZ * FD_WF_HEIGHT);
  uint8_t palette[256][4];  // RGBA
  int wf_top = 0;           // ring buffer row holding the newest line
  double floor_db = -60;
  double tx_top_db = -100;
  std::vector<uint8_t> raster;
  int raster_height = 0;
  std::vector<uint8_t> picture, saved;  // RGB
  // Of APT pictures
  std::vector<uint8_t> channels, saved_channels;
  apt::Announcement about, saved_about;

  Store() {
    memset(&st, 0, sizeof(st));
    st.output_ok = 1;
    st.tx_scan = -1;
    for (int i = 0; i < 256; i++) {
      palette[i][0] = palette[i][1] = palette[i][2] = i;
      palette[i][3] = 255;
    }
  }

  void Add(int kind, const std::string &s) {
    std::lock_guard<std::mutex> l(m);
    if (!text.empty() && text.back().kind == kind && kind < 4 &&
        text.back().text.size() < 1024)
      text.back().text += s;
    else
      text.push_back(Run{kind, s});
    text_bytes += s.size();
    while (text_bytes > kMaxText) {
      text_bytes -= text.front().text.size();
      text.pop_front();
    }
  }
  void OnText(headless::Text k, const std::string &s) {
    Add((int)k, s);
    if ((k == headless::Text::kRx || k == headless::Text::kTx) &&
        monitor.enabled())
      monitor.AddText(k == headless::Text::kRx ? 'r' : 't', s);
  }
  // Engine thread only.
  Monitor monitor;
  int monitored_seq = 0;
  void UpdateMonitor() {
    if (!monitor.enabled()) return;
    monitor.FlushText();
    const char *name = "";
    for (const auto &mode : headless::Modes())
      if (mode.id == st.mode) name = mode.name;
    monitor.Status(st.state, st.frequency, st.snr, name);
    if (st.picture_seq != monitored_seq) {
      monitored_seq = st.picture_seq;
      monitor.Picture(st.picture_count, st.picture_width, st.picture_height,
                      picture, false);
    }
  }
  void OnTextUndo(int characters) {
    if (characters > 0) Add(6, std::to_string(characters));
  }
  void OnStatus(const std::string &s) {
    if (!s.empty()) Add(4, s);
  }
  void OnMode(int v) {
    std::lock_guard<std::mutex> l(m);
    st.mode = v;
    raster.clear();
  }
  void OnFrequency(double f) {
    std::lock_guard<std::mutex> l(m);
    st.frequency = f;
  }
  void OnBandwidth(int b) {
    std::lock_guard<std::mutex> l(m);
    st.bandwidth = b;
  }
  void OnMetric(double v) {
    std::lock_guard<std::mutex> l(m);
    st.metric = v;
  }
  void OnCwSpeed(int w) {
    std::lock_guard<std::mutex> l(m);
    st.cw_rx_wpm = w;
  }
  void OnState(headless::State s) {
    std::lock_guard<std::mutex> l(m);
    st.state = (int)s;
    st.tx_scan = -1;
    if (s != headless::State::kReceiving) {
      st.metric = st.peak = 0;
      st.snr = SnrMeter::kNoSignal;
    }
  }

  void OnSnr(double snr) {
    std::lock_guard<std::mutex> l(m);
    st.snr = snr;
  }

  // Only for the level; the waterfall shows more than the modems hear.
  void OnSpectrum(const std::vector<double> &, double peak) {
    std::lock_guard<std::mutex> l(m);
    st.peak = peak;
    UpdateMonitor();
  }

  // Adds a row to the waterfall. Has the power of each frequency.
  void AddRow(const float *power) {
    // The brightness depends on the noise where the modems listen.
    const int kNoiseHz = 3000;
    const int kStep = 4;
    static float strongest[kNoiseHz / kStep];
    float *end = strongest;
    for (int i = 0; i < kNoiseHz; i += kStep)
      *end++ = *std::max_element(power + i, power + i + kStep);
    std::lock_guard<std::mutex> l(m);
    double bottom;
    if (st.state >= (int)headless::State::kTransmitting) {
      // The own signal has no noise; show the range below its strongest part.
      tx_top_db =
          std::max<double>(*std::max_element(strongest, end), tx_top_db - 0.2);
      bottom = tx_top_db - 40;
    } else {
      // Follow the noise floor so that the display suits any input level
      float *middle = strongest + (end - strongest) / 2;
      std::nth_element(strongest, middle, end);
      floor_db += 0.05 * (*middle - floor_db);
      bottom = floor_db;
      tx_top_db = -100;
    }

    wf_top = (wf_top + FD_WF_HEIGHT - 1) % FD_WF_HEIGHT;
    uint8_t *p = &wf[wf_top * FD_WF_HZ];
    const float scale = 255 / 45.0f, offset = (3 - bottom) * scale + 0.5f;
    for (int i = 0; i < FD_WF_HZ; i++)
      p[i] = std::min(255.0f, std::max(0.0f, power[i] * scale + offset));
    st.waterfall_seq++;
  }
  void OnRaster(const int *d, int len) {
    std::lock_guard<std::mutex> l(m);
    if (len != raster_height) {
      raster.clear();
      raster_height = len;
    }
    if (raster.size() > (size_t)len * 4000) raster.clear();
    for (int i = 0; i < len; i++)
      raster.push_back(std::min(255, std::max(0, d[i])));
    st.raster_seq++;
  }
  void OnImageBegin(int w, int h) {
    std::lock_guard<std::mutex> l(m);
    st.picture_count++;
    st.picture_width = w;
    st.picture_height = h;
    picture.assign((size_t)w * h * 3, 0);
    channels.clear();
    st.picture_seq++;
  }
  void OnImageResize(int h) {
    std::lock_guard<std::mutex> l(m);
    st.picture_height = h;
    picture.resize((size_t)st.picture_width * h * 3, 0);
    st.picture_seq++;
  }
  void OnImageByte(int pos, unsigned char v) {
    std::lock_guard<std::mutex> l(m);
    if (pos < 0 || (size_t)pos >= picture.size()) return;
    picture[pos] = v;
    if (pos % (st.picture_width * 3) == 0) st.picture_seq++;
  }
  void OnImageBlock(int pos, const unsigned char *data, int size) {
    std::lock_guard<std::mutex> l(m);
    if (pos < 0 || (size_t)(pos + size) > picture.size()) return;
    memcpy(&picture[pos], data, size);
    st.picture_seq++;
  }
  void OnImageChannels(int row, const std::vector<unsigned char> &grey,
                       const apt::Announcement &a) {
    std::lock_guard<std::mutex> l(m);
    about = a;
    channels.resize(row * grey.size());
    channels.insert(channels.end(), grey.begin(), grey.end());
  }
  void OnTransmitProgress(double part, double scan) {
    std::lock_guard<std::mutex> l(m);
    st.tx_percent = (int)(100 * part);
    st.tx_scan = scan;
  }
  void OnImageDone(headless::ImageSource source) {
    std::lock_guard<std::mutex> l(m);
    saved = picture;
    saved_channels = channels;
    saved_about = about;
    saved_channels.resize(std::min(
        channels.size(), (size_t)st.picture_height * 2 * apt::kChannelWidth));
    st.saved_width = st.picture_width;
    st.saved_height = st.picture_height;
    st.saved_source = (int)source;
    st.saved_seq++;
    if (monitor.enabled())
      monitor.Picture(st.picture_count, st.picture_width, st.picture_height,
                      picture, true);
  }
};

Store store;
dsp::SoundSpectrum *sound_spectrum = 0;  // engine thread only
AndroidAudio *audio = 0;
std::thread engine;

}  // namespace

API int32_t FdModeCount(void) { return headless::Modes().size(); }
API int32_t FdModeId(int32_t i) { return headless::Modes().at(i).id; }
API const char *FdModeName(int32_t i) { return headless::Modes().at(i).name; }
API const char *FdModeGroup(int32_t i) { return headless::Modes().at(i).group; }

API int32_t FdModeCanTransmit(int32_t i) {
  return headless::Modes().at(i).can_transmit;
}
API const char *FdModeAdif(int32_t i) {
  return mode_info[headless::Modes().at(i).id % headless::kVariantStep]
      .export_mode;
}
API const char *FdModeAdifSubmode(int32_t i) {
  return mode_info[headless::Modes().at(i).id % headless::kVariantStep]
      .export_submode;
}

API void FdStart(int32_t input_device, int32_t output_device) {
  if (engine.joinable()) return;
  if (!audio) {
    audio = new AndroidAudio;
    sound_spectrum =
        new dsp::SoundSpectrum([](const float *db) { store.AddRow(db); });
    audio->on_sound = [](const float *samples, int count, int rate) {
      sound_spectrum->Process(samples, count, rate);
    };
  }
  audio->input_device = input_device;
  audio->output_device = output_device;
  headless::SetAudio(audio);
  headless::SetListener(&store);
  engine = std::thread([] {
    headless::Run();
    audio->Close();
  });
}

API void FdStop(void) {
  if (!engine.joinable()) return;
  headless::Post(
      [] { headless::Quit(); });  // queued, so it cannot precede run()
  engine.join();
}

API uint8_t *FdMakeJpeg(const uint8_t *rgba, int32_t width, int32_t height,
                        int32_t max_bytes, int32_t progressive, int32_t *info) {
  const JpegPhoto jpeg =
      MakeJpeg(rgba, width, height, max_bytes, progressive != 0);
  if (jpeg.bytes.empty()) return nullptr;
  uint8_t *copy = static_cast<uint8_t *>(malloc(jpeg.bytes.size()));
  if (!copy) return nullptr;
  memcpy(copy, jpeg.bytes.data(), jpeg.bytes.size());
  info[0] = jpeg.bytes.size();
  info[1] = jpeg.width;
  info[2] = jpeg.height;
  info[3] = jpeg.quality;
  return copy;
}
API void FdFreeJpeg(uint8_t *jpeg) { free(jpeg); }

API void FdSetAudioDevices(int32_t input, int32_t output) {
  if (!audio) return;
  audio->input_device = input;
  audio->output_device = output;
}
API void FdSetOneSide(int32_t on) {
  if (audio) audio->one_side = on != 0;
}
API void FdSetUnprocessed(int32_t on) {
  if (audio) audio->unprocessed = on != 0;
}
API void FdSetMode(int32_t mode) { headless::SetMode(mode); }
API void FdSetFrequency(double hz) { headless::SetFrequency(hz); }
API void FdTransmit(const char *s, int32_t end) { headless::Transmit(s, end); }
API void FdSetCallsign(const char *s) {
  const std::string call(s);
  headless::Post([=] { progdefaults.myCall = call; });
}
API void FdFax(int32_t on) {
  headless::Post([=] {
    if (!active_modem) return;
    const trx_mode m = active_modem->get_mode();
    if (m != MODE_WEFAX_576 && m != MODE_WEFAX_288) return;
    wefax *w = static_cast<wefax *>(active_modem);
    w->end_reception();
    if (on) {
      w->skip_apt();
      w->skip_phasing(true);
    }
  });
}
API int32_t FdPictureSize(int32_t mode, int32_t *width, int32_t *height) {
  return headless::PictureSize(mode, width, height);
}
static std::vector<uint8_t> Rgb(const uint8_t *rgba, int32_t size) {
  std::vector<uint8_t> rgb;
  rgb.reserve(size / 4 * 3);
  for (int32_t i = 0; i + 3 < size; i += 4) {
    rgb.insert(rgb.end(), rgba + i, rgba + i + 3);
  }
  return rgb;
}
API void FdTransmitPicture(const uint8_t *rgba, int32_t size) {
  headless::TransmitPicture(Rgb(rgba, size));
}
static std::vector<headless::RadiogramPicture> radiogram_pictures;
API void FdAddPicture(const uint8_t *rgba, int32_t width, int32_t height,
                      int32_t color, int32_t samples_per_byte) {
  radiogram_pictures.push_back({width, height, color != 0, samples_per_byte,
                                Rgb(rgba, width * height * 4)});
}
API void FdTransmitRadiogram(const char *s) {
  headless::TransmitRadiogram(s, std::move(radiogram_pictures));
  radiogram_pictures.clear();
}
API void FdTune(void) { headless::Tune(); }
API void FdReceive(int32_t immediate) { headless::Receive(immediate); }

API int32_t FdSetOption(const char *name, double v) {
  const std::string n(name);
  std::function<void()> f;
  if (n == "auto_mode")
    f = [=] { headless::WatchPictures(v != 0, v == 1); };
  else if (n == "squelch_on")
    f = [=] { progStatus.sqlonoff = v != 0; };
  else if (n == "squelch")
    f = [=] { progStatus.sldrSquelchValue = v; };
  else if (n == "afc")
    f = [=] { progStatus.afconoff = v != 0; };
  else if (n == "tx_level")
    f = [=] { progStatus.txlevel = std::min(0.0, v); };
  else if (n == "rsid_rx")
    f = [=] { progdefaults.rsid = v != 0; };
  else if (n == "rsid_repeats")
    f = [=] { headless::RepeatRsidOnce((int)v); };
  else if (n == "rsid_tx")
    f = [=] { progdefaults.TransmitRSid = v != 0; };
  else if (n == "cw_wpm")
    f = [=] { progdefaults.CWspeed = std::min(100.0, std::max(5.0, v)); };
  else if (n == "cw_search")
    f = [=] { headless::SetCwSearch(v); };
  else if (n == "sstv_detector")
    f = [=] { headless::SstvModem::SetDetector((int)v); };
  else if (n == "sstv_differentiator")
    f = [=] { headless::SstvModem::SetDifferentiator(v != 0); };
  else if (n == "apt_ssb")
    f = [=] {
      headless::AptModem::SetSsb(v != 0);
      if (active_modem && active_modem->get_mode() == MODE_APT)
        active_modem->set_freq(0);
    };
  else if (n == "kgstv_scale")
    f = [=] { headless::KgstvModem::SetScale((int)v); };
  else if (n == "rtty_baud" || n == "rtty_shift" || n == "rtty_bits") {
    static int r[3] = {1, 3, 0};
    r[n == "rtty_baud" ? 0 : n == "rtty_shift" ? 1 : 2] = (int)v;
    headless::SetCustomRtty(r[0], r[1], r[2]);
    return 1;
  } else if (n == "reverse")
    f = [=] {
      wf->Reverse(v != 0);
      if (active_modem) active_modem->set_reverse(v != 0);
    };
  else
    return 0;
  headless::Post(f);
  return 1;
}

API void FdGetStatus(FdStatus *out) {
  std::lock_guard<std::mutex> l(store.m);
  *out = store.st;
  out->input_ok = audio && audio->input_ok;
  out->output_ok = !audio || audio->output_ok;
}

API int32_t FdReadText(uint8_t *buf, int32_t size, int32_t *kind) {
  std::lock_guard<std::mutex> l(store.m);
  if (store.text.empty()) return 0;
  Run &r = store.text.front();
  *kind = r.kind;
  size_t n = std::min<size_t>(size, r.text.size());
  while (n > 0 && n < r.text.size() &&
         ((unsigned char)r.text[n] & 0xC0) == 0x80)
    n--;
  memcpy(buf, r.text.data(), n);
  store.text_bytes -= n;
  if (n == r.text.size())
    store.text.pop_front();
  else
    r.text.erase(0, n);
  return n;
}

// The frequencies of each pixel, at least one.
struct PixelRanges {
  PixelRanges(double first_hz, double hz_per_pixel) {
    for (int x = 0; x < FD_WF_WIDTH; x++) {
      from[x] = std::clamp((int)(first_hz + x * hz_per_pixel), 0, FD_WF_HZ - 1);
      to[x] = std::clamp((int)(first_hz + (x + 1) * hz_per_pixel), from[x] + 1,
                         FD_WF_HZ);
    }
  }
  uint8_t Strongest(const uint8_t *row, int x) const {
    return *std::max_element(row + from[x], row + to[x]);
  }
  int from[FD_WF_WIDTH], to[FD_WF_WIDTH];
};

API int32_t FdGetWaterfall(uint8_t *rgba, int32_t rows, double first_hz,
                           double hz_per_pixel) {
  const PixelRanges ranges(first_hz, hz_per_pixel);
  std::lock_guard<std::mutex> l(store.m);
  for (int row = 0; row < std::min(rows, FD_WF_HEIGHT); row++) {
    const uint8_t *p =
        &store.wf[(store.wf_top + row) % FD_WF_HEIGHT * FD_WF_HZ];
    for (int x = 0; x < FD_WF_WIDTH; x++, rgba += 4)
      memcpy(rgba, store.palette[ranges.Strongest(p, x)], 4);
  }
  return store.st.waterfall_seq;
}

API void FdGetSpectrum(uint8_t *levels, double first_hz, double hz_per_pixel) {
  const PixelRanges ranges(first_hz, hz_per_pixel);
  std::lock_guard<std::mutex> l(store.m);
  const uint8_t *row = &store.wf[store.wf_top * FD_WF_HZ];
  for (int x = 0; x < FD_WF_WIDTH; x++) levels[x] = ranges.Strongest(row, x);
}

API void FdSetWaterfallColors(const uint8_t *rgb) {
  std::lock_guard<std::mutex> l(store.m);
  for (int i = 0; i < 256; i++) memcpy(store.palette[i], rgb + 3 * i, 3);
}

API int32_t FdReadRaster(uint8_t *buf, int32_t size, int32_t *height) {
  std::lock_guard<std::mutex> l(store.m);
  *height = store.raster_height;
  if (!store.raster_height) return 0;
  const size_t n =
      std::min<size_t>(size, store.raster.size()) / store.raster_height;
  const size_t bytes = n * store.raster_height;
  memcpy(buf, store.raster.data(), bytes);
  store.raster.erase(store.raster.begin(), store.raster.begin() + bytes);
  return n;
}

static void CopyRgba(const std::vector<uint8_t> &rgb, uint8_t *rgba,
                     int32_t size) {
  const size_t n = std::min<size_t>(size / 4, rgb.size() / 3);
  for (size_t i = 0; i < n; i++) {
    memcpy(rgba + 4 * i, &rgb[3 * i], 3);
    rgba[4 * i + 3] = 255;
  }
}

API void FdGetPicture(uint8_t *rgba, int32_t size) {
  std::lock_guard<std::mutex> l(store.m);
  CopyRgba(store.picture, rgba, size);
}

API int32_t FdAptChannels(int32_t saved, uint8_t *grey, int32_t size,
                          int32_t *about) {
  std::lock_guard<std::mutex> l(store.m);
  const std::vector<uint8_t> &c = saved ? store.saved_channels : store.channels;
  const apt::Announcement &a = saved ? store.saved_about : store.about;
  *about = (int)a.format + 16 * a.quarters;
  if (grey)
    std::copy_n(c.begin(), std::min<size_t>(size < 0 ? 0 : size, c.size()),
                grey);
  return c.size();
}

static apt::Announcement Unpack(int32_t about) {
  apt::Announcement a;
  a.format = (apt::Format)std::min(2, about & 15);
  a.quarters = std::min(4, about >> 4 & 15);
  return a;
}

API int32_t FdAptWidth(int32_t about, int32_t color) {
  return apt::RenderedWidth(Unpack(about), color != 0);
}

API void FdRenderApt(const uint8_t *grey, int32_t rows, int32_t about,
                     int32_t color, uint8_t *rgba) {
  const int width = FdAptWidth(about, color);
  std::vector<uint8_t> rgb(3 * width);
  for (int y = 0; y < rows; y++) {
    apt::RenderRow(grey + (size_t)y * 2 * apt::kChannelWidth, Unpack(about),
                   color != 0, rgb.data());
    CopyRgba(rgb, rgba + (size_t)y * 4 * width, 4 * width);
  }
}

API void FdGetSavedPicture(uint8_t *rgba, int32_t size) {
  std::lock_guard<std::mutex> l(store.m);
  CopyRgba(store.saved, rgba, size);
}
