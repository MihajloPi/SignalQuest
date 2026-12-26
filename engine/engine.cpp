// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless transmit/receive engine: the counterpart of fldigi's trx.cxx plus
// the parts of its fl_digi.cxx that connect modems to the user interface.
#include "headless/engine.h"

#include <config.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdarg>
#include <ctime>
#include <deque>
#include <mutex>

#include "Viewer.h"
#include "analysis.h"
#include "charsetdistiller.h"
#include "confdialog.h"
#include "configuration.h"
#include "contestia.h"
#include "cw.h"
#include "cw_afc.h"
#include "cw_memory.h"
#include "cw_speed.h"
#include "dominoex.h"
#include "feld.h"
#include "fl_digi.h"
#include "fmt.h"
#include "fsq.h"
#include "ifkp.h"
#include "mfsk.h"
#include "misc.h"
#include "mt63.h"
#include "navtex.h"
#include "nullmodem.h"
#include "olivia.h"
#include "outputencoder.h"
#include "picture_modems.h"
#include "psk.h"
#include "qrunner.h"
#include "rtty.h"
#include "scamp.h"
#include "snr_meter.h"
#include "soundconf.h"
#include "ssb.h"
#include "status.h"
#include "test_signal.h"
#include "thor.h"
#include "threads.h"
#include "throb.h"
#include "trx.h"
#include "wefax.h"
#include "wwv.h"

// ---------------------------------------------------------------------------
// Globals the modems expect. As in the desktop build they are owned by the
// transceiver thread.
// ---------------------------------------------------------------------------
#define ELEM_PROGDEFAULTS(type_, var_, tag_, doc_, ...) __VA_ARGS__,
#undef ELEM_
#define ELEM_ ELEM_PROGDEFAULTS
configuration progdefaults = {CONFIG_LIST};
status progStatus;

state_t trx_state = STATE_RX;
modem *active_modem = 0;
cRsId *ReedSolomon = 0;
SoundBase *RXscard = 0, *TXscard = 0;
bool bHistory = false, bHighSpeed = false;
waterfall *wf = 0;
bool PERFORM_CPS_TEST = false;

static Fl_Widget no_widget;
Fl_Double_Window *dlgViewer = &no_widget;
Fl_Double_Window *test_signal_window = 0, *fl_digi_main = 0;
Digiscope *digiscope = 0;
Fl_Counter2 *noiseDB = &no_widget;
Fl_Check_Button *btnNoiseOn = &no_widget, *btnOffsetOn = &no_widget,
                *btn_imd_on = &no_widget;
Fl_Counter *ctrl_freq_offset = &no_widget;
Fl_Counter2 *xmtimd = &no_widget;
Fl_Counter2 *cntCWbandwidth = &no_widget, *cntcwsbandwidth = &no_widget;
Fl_Value_Slider2 *sldrHellBW = &no_widget, *sldrCWxmtWPM = &no_widget;
Fl_Counter2 *cntr_nanoCW_WPM = &no_widget;
Fl_Widget *cntCW_WPM = &no_widget;
Fl_Widget *out_CATkeying_test_result = &no_widget;
Fl_Widget *out_CATkeying_compensation = &no_widget;
Fl_Widget *cwio_test_result = &no_widget;
Fl_Widget *btn_cw_dtr_calibrate = &no_widget;

namespace headless {

static Listener null_listener;
static Listener *listener = &null_listener;
static AudioIO *audio = 0;

static std::atomic<bool> quitting(false);
static std::mutex work_mutex;
static std::deque<std::function<void()> > work;

static int pending_mode = -1;
static int pending_freq = 0;
static int mode_id = -1;  // see ModeInfo

// Speeds that the desktop offers in its menus or settings rather than as
// modes. The first variant of a mode has the plain mode id.
struct Variant {
  int id;
  const char *name;
  int a, b, c;
};
static int custom_rtty[3] = {1, 3, 0};
#define V(mode_, n_) (mode_ + (n_) * kVariantStep)
static const Variant kVariants[] = {
    // RTTY: index of baud, shift, bits
    {V(MODE_RTTY, 0), "RTTY-45", 1, 3, 0},
    {V(MODE_RTTY, 1), "RTTY-50", 2, 3, 0},
    {V(MODE_RTTY, 2), "RTTY-75N", 4, 3, 0},
    {V(MODE_RTTY, 3), "RTTY-75W", 4, 9, 0},
    {V(MODE_RTTY, 4), "RTTY-100", 5, 3, 0},
    {V(MODE_RTTY, 5), "RTTY custom", -1, 0, 0},
    {V(MODE_FSQ, 1), "FSQ-1.5", 15, 0, 0},  // ten times the baud
    {V(MODE_FSQ, 2), "FSQ-2", 20, 0, 0},
    {V(MODE_FSQ, 3), "FSQ-3", 30, 0, 0},
    {V(MODE_FSQ, 0), "FSQ-4.5", 45, 0, 0},
    {V(MODE_FSQ, 4), "FSQ-6", 60, 0, 0},
    {V(MODE_IFKP, 1), "IFKP-0.5", 0, 0, 0},
    {V(MODE_IFKP, 0), "IFKP-1", 1, 0, 0},
    {V(MODE_IFKP, 2), "IFKP-2", 2, 0, 0},
};
#undef V

static void ForgetCwSpeed();

struct KgstvFormat {
  const char *name;
  bool four_level;
  bool fec;
};
static const KgstvFormat kKgstvFormats[] = {
    {"KG-STV MSK", false, false},
    {"KG-STV MSK+FEC", false, true},
    {"KG-STV 4L-FSK", true, false},
    {"KG-STV 4L-FSK+FEC", true, true},
};

static void ApplyVariant(int id) {
  const int variant = id / kVariantStep;
  if (id % kVariantStep == MODE_APT) AptModem::SetTransmitFormat(static_cast<apt::Format>(variant));
  if (id % kVariantStep == MODE_SSTV) SstvModem::SetTransmitFormat(variant);
  if (id % kVariantStep == MODE_KGSTV) {
    const KgstvFormat &format = kKgstvFormats[variant];
    KgstvModem::SetTransmitFormat(format.four_level, format.fec);
  }
  for (auto &v : kVariants) {
    if (v.id != id) continue;
    const int *r = v.a < 0 ? custom_rtty : &v.a;
    switch (id % kVariantStep) {
      case MODE_RTTY:
        progdefaults.rtty_baud = r[0];
        progdefaults.rtty_shift = r[1];
        progdefaults.rtty_bits = r[2];
        break;
      case MODE_FSQ:
        progdefaults.fsqbaud = v.a / 10.0;
        break;
      case MODE_IFKP:
        progdefaults.ifkp_baud = v.a;
        break;
    }
  }
}

/// The id for a mode set by RSID, which changes the settings itself
static int CurrentId(trx_mode m) {
  for (auto &v : kVariants) {
    if (v.id % kVariantStep != m) continue;
    if (m == MODE_RTTY
            ? v.a == progdefaults.rtty_baud && v.b == progdefaults.rtty_shift &&
                  v.c == progdefaults.rtty_bits
        : m == MODE_FSQ ? v.a == (int)(progdefaults.fsqbaud * 10 + 0.5)
                        : v.a == progdefaults.ifkp_baud)
      return v.id;
  }
  return m;
}

static bool CanTransmit(trx_mode m) {
  switch (m) {
    case MODE_WEFAX_576:
    case MODE_WEFAX_288:
    case MODE_WWV:
    case MODE_ANALYSIS:
    case MODE_FMT:
    case MODE_SSB:
    case MODE_NULL:
      return false;
    default:
      return true;
  }
}

// transmit text, one UTF-8 sequence per element; engine thread only
static std::deque<std::string> tx_text;
static bool tx_end = false;
static OutputEncoder tx_encoder;
static CharsetDistiller rx_chars, echo_chars;
static CwMemory cw_memory;
static void Emit(CharsetDistiller &d, unsigned int c, Text kind);
static std::deque<RadiogramPicture> tx_pictures;
static time_t tx_last_activity = 0;

void SetAudio(AudioIO *a) { audio = a; }
void SetListener(Listener *l) { listener = l ? l : &null_listener; }
// Bytes missing until a picture of a known size is complete; 0 if it reports
// its end itself.
static int image_missing = 0;

void ImageBegin(int w, int h, bool counted) {
  image_missing = counted ? w * h * 3 : 0;
  listener->OnImageBegin(w, h);
}
void ImageByte(int pos, unsigned char data) {
  listener->OnImageByte(pos, data);
  // MFSK ends one pixel early.
  if (image_missing > 0 && --image_missing <= 3) {
    image_missing = 0;
    ImageDone();
  }
}
void ImageBlock(int pos, const unsigned char *data, int size) {
  listener->OnImageBlock(pos, data, size);
}
void ImageChannels(int row, const std::vector<unsigned char> &grey,
                   const apt::Announcement &about) {
  listener->OnImageChannels(row, grey, about);
}
void TransmitProgress(double part, double scan) {
  listener->OnTransmitProgress(part, scan);
}
void ImageDone(ImageSource source) { listener->OnImageDone(source); }
bool ImagePending() { return image_missing > 0; }
void ImageResize(int h) { listener->OnImageResize(h); }
void EmitText(Text k, const std::string &s) { listener->OnText(k, s); }

void Post(std::function<void()> f) {
  std::lock_guard<std::mutex> l(work_mutex);
  work.push_back(f);
}

static void DoWork() {
  for (;;) {
    std::function<void()> f;
    {
      std::lock_guard<std::mutex> l(work_mutex);
      if (work.empty()) return;
      f = work.front();
      work.pop_front();
    }
    f();
  }
}

// After a request to stop, modems still send what is in their interleavers, up
// to 20 seconds, and NAVTEX the rest of the message. Only this much is played.
static const double kMaxTailSeconds = 1;
static double tail_seconds = -1;  // left to play; negative: not stopping

static void StopTransmitting() {
  if (trx_state != STATE_TX) return;
  active_modem->set_stopflag(true);
  if (tail_seconds < 0) tail_seconds = kMaxTailSeconds;
}

/// The sound card as seen by the modems
// Transmits the samples and shows them in the waterfall.
static void Play(const double *data, const float *samples, size_t n, int rate) {
  // In small parts, so that the waterfall moves evenly in slow modes too
  const size_t part = rate / 16;
  for (size_t i = 0; i < n; i += part) {
    const size_t length = std::min(part, n - i);
    audio->Write(samples + i, length, rate);
    if (wf->process(data + i, length, rate))
      listener->OnSpectrum(wf->spectrum(), wf->peak());
  }
}

class Sound : public SoundBase {
  std::vector<float> buf_;

 public:
  int Open(int, int freq) {
    sample_frequency = freq;
    return 0;
  }
  void Close(unsigned) {}
  void Abort(unsigned) {}
  void flush(unsigned) {}
  bool must_close(int) { return false; }
  size_t resample_write(float *, size_t n) { return n; }
  size_t Read(float *, size_t) { return 0; }
  size_t Write(double *data, size_t n) {
    DoWork();  // so that stop requests act during long characters
    // When quitting, let the modem finish at full speed and in silence
    if (quitting) return n;
    size_t audible = n;
    if (tail_seconds >= 0) {
      const size_t left = tail_seconds * sample_frequency;
      audible = std::min(n, left);
      tail_seconds = static_cast<double>(left - audible) / sample_frequency;
    }
    if (!audible) return n;
    buf_.assign(data, data + audible);
    Play(data, buf_.data(), audible, sample_frequency);
    return n;
  }
  size_t Write_stereo(double *left, double *, size_t n) {
    return Write(left, n);
  }
};

static modem *CreateModem(trx_mode m) {
  if (m == MODE_CW) return new cw;
  if (m == MODE_RTTY) return new rtty(m);
  if (m >= MODE_CONTESTIA && m <= MODE_CONTESTIA_LAST) return new contestia(m);
  if (m >= MODE_DOMINOEX_FIRST && m <= MODE_DOMINOEX_LAST)
    return new dominoex(m);
  if (m >= MODE_HELL_FIRST && m <= MODE_HELL_LAST) return new feld(m);
  if (m >= MODE_MFSK_FIRST && m <= MODE_MFSK_LAST) return new mfsk(m);
  if (m >= MODE_MT63_FIRST && m <= MODE_MT63_LAST) return new mt63(m);
  if (m >= MODE_OLIVIA_FIRST && m <= MODE_OLIVIA_LAST) return new olivia(m);
  if (m >= MODE_SCAMP_FIRST && m <= MODE_SCAMP_LAST) return new scamp(m);
  if (m >= MODE_THOR_FIRST && m <= MODE_THOR_LAST) return new thor(m);
  if (m >= MODE_THROB_FIRST && m <= MODE_THROB_LAST) return new throb(m);
  if ((m >= MODE_PSK_FIRST && m <= MODE_8PSK_LAST) ||
      (m >= MODE_PSKR_FIRST && m <= MODE_PSKR_LAST))
    return new psk(m);
  switch (m) {
    case MODE_FSQ:
      return new fsq(m);
    case MODE_IFKP:
      return new ifkp(m);
    case MODE_NAVTEX:
    case MODE_SITORB:
      return new navtex(m);
    case MODE_WEFAX_576:
    case MODE_WEFAX_288:
      return new wefax(m);
    case MODE_WWV:
      return new wwv;
    case MODE_ANALYSIS:
      return new anal;
    case MODE_FMT:
      return new fmt;
    case MODE_SSTV:
      return new SstvModem;
    case MODE_KGSTV:
      return new KgstvModem;
    case MODE_APT:
      return new AptModem;
    case MODE_SSB:
      return new ssb;
    case MODE_NULL:
      return new NULLMODEM;
    default:
      break;
  }
  return 0;
}

const std::vector<ModeInfo> &Modes() {
  static std::vector<ModeInfo> list;
  if (!list.empty()) return list;
  struct {
    int first, last;
    const char *name;
  } groups[] = {
      {MODE_CW, MODE_CW, "CW"},
      {MODE_RTTY, MODE_RTTY, "RTTY"},
      {MODE_PSK_FIRST, MODE_PSK_LAST, "PSK"},
      {MODE_PSKR_FIRST, MODE_PSKR_LAST, "PSKR"},
      {MODE_QPSK_FIRST, MODE_QPSK_LAST, "QPSK"},
      {MODE_8PSK_FIRST, MODE_8PSK_LAST, "8PSK"},
      {MODE_OLIVIA_FIRST, MODE_OLIVIA_LAST, "Olivia"},
      {MODE_CONTESTIA, MODE_CONTESTIA_LAST, "Contestia"},
      {MODE_MFSK_FIRST, MODE_MFSK_LAST, "MFSK"},
      {MODE_THOR_FIRST, MODE_THOR_LAST, "THOR"},
      {MODE_DOMINOEX_FIRST, MODE_DOMINOEX_LAST, "DominoEX"},
      {MODE_MT63_FIRST, MODE_MT63_LAST, "MT63"},
      {MODE_THROB_FIRST, MODE_THROB_LAST, "Throb"},
      {MODE_HELL_FIRST, MODE_HELL_LAST, "Hell"},
      {MODE_FSQ, MODE_FSQ, "FSQ"},
      {MODE_IFKP, MODE_IFKP, "IFKP"},
      {MODE_SCAMP_FIRST, MODE_SCAMP_LAST, "SCAMP"},
      {MODE_NAVTEX, MODE_NAVTEX, "NAVTEX/SITOR-B"},
      {MODE_SITORB, MODE_SITORB, "NAVTEX/SITOR-B"},
      {MODE_WEFAX_576, MODE_WEFAX_576, "WEFAX"},
      {MODE_WEFAX_288, MODE_WEFAX_288, "WEFAX"},
      {MODE_WWV, MODE_WWV, "Measurement"},
      {MODE_ANALYSIS, MODE_ANALYSIS, "Measurement"},
      {MODE_FMT, MODE_FMT, "Measurement"},
      {MODE_SSB, MODE_SSB, "Waterfall only"},
      {MODE_NULL, MODE_NULL, "Waterfall only"},
  };
  for (int i = 0; i < sstv::FormatCount(); ++i) {
    list.push_back(ModeInfo{MODE_SSTV + i * kVariantStep,
                            sstv::FormatName(sstv::FormatAt(i)), "SSTV", true});
  }
  for (const KgstvFormat &format : kKgstvFormats) {
    const int i = &format - kKgstvFormats;
    list.push_back(
        ModeInfo{MODE_KGSTV + i * kVariantStep, format.name, "KG-STV", true});
  }
  list.push_back(ModeInfo{MODE_APT, "NOAA APT", "APT", true});
  list.push_back(
      ModeInfo{MODE_APT + kVariantStep, "APT colour", "APT", true});
  list.push_back(
      ModeInfo{MODE_APT + 2 * kVariantStep, "APT wide", "APT", true});
  for (auto &g : groups)
    for (int m = g.first; m <= g.last; m++) {
      bool found = false;
      for (auto &v : kVariants)
        if (v.id % kVariantStep == m) {
          list.push_back(ModeInfo{v.id, v.name, g.name, true});
          found = true;
        }
      if (!found)
        list.push_back(ModeInfo{m, mode_info[m].name, g.name, CanTransmit(m)});
    }
  return list;
}

/// The frequency test tracks from the frequency under the cursor
static void Tuned() {
  if (active_modem->get_mode() != MODE_FMT) return;
  progStatus.FMT_unk_freq = active_modem->get_freq();
  static_cast<fmt *>(active_modem)->reset_unknown();
}

static void ModeChanged(int id) {
  rx_chars.reset();
  ForgetCwSpeed();
  cw_memory.Reset();
  mode_id = id;
  listener->OnMode(id);
}

static void ApplyPendingMode() {
  const int id = pending_mode;
  trx_mode m = id % kVariantStep;
  int freq = pending_freq;
  pending_mode = -1;
  pending_freq = 0;

  // The receiver usually misses the first sync word of the two fast SCAMP
  // modes, so repeat it every few frames.
  progdefaults.ScampResync = m == MODE_SCAMPOOK || m == MODE_SCFSKFST ? 4 : 0;

  if (active_modem && active_modem->get_mode() == m) {
    if (freq) active_modem->set_freq(freq);
    active_modem->restart();
  } else {
    modem *next = CreateModem(m);
    if (!next) return;
    int keep = active_modem ? active_modem->get_freq() : wf->Carrier();
    if (active_modem) {
      modem *old = active_modem;
      active_modem = 0;
      *mode_info[old->get_mode()].modem = 0;
      delete old;
    }
    *mode_info[m].modem = active_modem = next;
    next->init();
    // These listen on a standard frequency
    if (!freq && (m == MODE_WEFAX_576 || m == MODE_WEFAX_288))
      freq = progdefaults.WEFAX_Center;
    if (m == MODE_WWV) freq = 1000;
    next->set_freq(freq ? freq : keep);
    if (m >= MODE_PSK_FIRST && m <= MODE_PSK_LAST)
      next->set_sigsearch(SIGSEARCH);
  }
  active_modem->rx_init();
  Tuned();
  ModeChanged(id);
}

static CwSpeed cw_speed;
static SnrMeter snr_meter;
static double cw_tracked = 0;  // what the decoder follows, noise included
static int cw_reported = 0;

static void ReportCwSpeed(int wpm) {
  if (wpm != cw_reported) listener->OnCwSpeed(cw_reported = wpm);
}

static void ForgetCwSpeed() {
  cw_speed.Reset();
  ReportCwSpeed(0);
}

static void SetState(state_t s) {
  trx_state = s;
  listener->OnState(s == STATE_TX     ? State::kTransmitting
                    : s == STATE_TUNE ? State::kTuning
                                      : State::kReceiving);
}

static PictureWatch picture_watch;
static bool watch_pictures = false;
static bool follow_pictures = false;

void WatchPictures(bool on, bool follow) {
  if (on != watch_pictures) picture_watch.Reset();
  watch_pictures = on;
  follow_pictures = on && follow;
}

/// Changes to the mode of a picture without interrupting it.
static void FollowPicture() {
  int id;
  std::unique_ptr<PictureModem> next = picture_watch.Take(&id);
  if (!next) return;
  modem *old = active_modem;
  *mode_info[old->get_mode()].modem = 0;
  active_modem = next.release();
  *mode_info[active_modem->get_mode()].modem = active_modem;
  delete old;
  static_cast<PictureModem *>(active_modem)->Adopt();
  active_modem->set_freq(0);
  ApplyVariant(id);
  ModeChanged(id);
}

/// Picture modes receive all of their formats. The one that arrives becomes the
/// chosen one, so that the answer is sent in it.
static void FollowFormat() {
  static int followed = -1;
  const trx_mode m = active_modem->get_mode();
  // In APT the choice only concerns sending, and a weak color picture can look
  // like a black and white one.
  const int id = m == MODE_SSTV || m == MODE_KGSTV
                     ? static_cast<PictureModem *>(active_modem)->received_mode()
                     : -1;
  if (id == followed) return;
  followed = id;
  if (id < 0 || id == mode_id || pending_mode >= 0) return;
  ApplyVariant(id);
  ModeChanged(id);
}

static int reported_bandwidth = -1;

// Many modems set their bandwidth without reporting it, and CW tells only the
// waterfall.
static void ReportBandwidth() {
  const int bandwidth = active_modem->get_bandwidth();
  if (bandwidth != wf->Bandwidth() || bandwidth != reported_bandwidth)
    put_Bandwidth(bandwidth);
}

static CwAfc cw_afc;

/// Fits the filter to the speed, and finds the signal it is meant for.
static void TuneCw(const double *buf, size_t n, int rate) {
  progdefaults.CWbandwidth = CwFilterWidth(progdefaults.CWspeed);
  if (!progStatus.afconoff) return;
  const double now = active_modem->get_freq();
  const double found = cw_afc.Add(buf, n, now, rate, progdefaults.CWbandwidth);
  if (found == now) return;
  active_modem->set_freq(found);
  cw_afc.Accept(active_modem->get_freq());
  cw_memory.LearnAgain();
}

void SetCwSearch(double hz) { cw_afc.SetRange(hz); }

struct CwText {
  unsigned int data;
  int style;
};
// Takes the text of the decoder while remembered sound is decoded.
static std::vector<CwText> *cw_capture = 0;

/// Decodes the last seconds again, now that the decoder knows the station.
static void DecodeCwAgain(int rate) {
  std::vector<CwText> text;
  cw_capture = &text;
  // Silence ends the character that is being received; it comes again.
  dsp::Buffer silence(SCBLOCKSIZE, 0.0);
  const double pause = 9.6 / std::max(5.0, cw_tracked);
  for (double t = 0; t < pause; t += (double)SCBLOCKSIZE / rate)
    active_modem->rx_process(silence.data(), SCBLOCKSIZE);
  text.clear();
  size_t taken = 0;
  const int replaced =
      cw_memory.Replay(SCBLOCKSIZE, [&](const double *samples, size_t size) {
        active_modem->rx_process(samples, size);
        for (; taken < text.size(); taken++)
          cw_memory.AddAgain(text[taken].data,
                             text[taken].style == FTextBase::RECV);
      });
  cw_capture = 0;
  if (replaced < 0) return;

  listener->OnTextUndo(replaced);
  rx_chars.reset();
  for (const CwText &c : text)
    Emit(rx_chars, c.data & 0xFF,
         c.style == FTextBase::RECV ? Text::kRx : Text::kCtrl);
}

static void receive_block() {
  static float fbuf[SCBLOCKSIZE];
  static double buf[SCBLOCKSIZE];

  const int rate = active_modem->get_samplerate();
  size_t n = 0;
  while (n < SCBLOCKSIZE && !quitting) {
    size_t got = audio->Read(fbuf + n, SCBLOCKSIZE - n, rate);
    if (!got) break;
    n += got;
  }
  if (!n) return;
  std::copy(fbuf, fbuf + n, buf);

  if (wf->process(buf, n, rate)) {
    listener->OnSpectrum(wf->spectrum(), wf->peak());
    ReportBandwidth();
    const int half = wf->Bandwidth() / 2;
    listener->OnSnr(snr_meter.Add(wf->spectrum(), wf->Carrier() - half,
                                  wf->Carrier() + half));
  }
  const bool cw = active_modem->get_mode() == MODE_CW;
  if (cw) {
    TuneCw(buf, n, rate);
    cw_memory.AddSamples(buf, n, rate);
    // The decoder starts anew at another speed of its own.
    static int own_speed = 0;
    if (own_speed != (int)progdefaults.CWspeed) cw_memory.LearnAgain();
    own_speed = progdefaults.CWspeed;
  }
  active_modem->rx_process(buf, n);
  FollowFormat();
  if (cw && cw_memory.TakeDue()) DecodeCwAgain(rate);
  if (watch_pictures) {
    picture_watch.Listen(fbuf, n, rate, active_modem->get_mode());
    if (follow_pictures && pending_mode < 0) FollowPicture();
  }
  if (progdefaults.rsid) ReedSolomon->receive(fbuf, n);
}

static bool TransmitTimedOut() {
  return progdefaults.tx_timeout > 0 &&
         time(0) - tx_last_activity > progdefaults.tx_timeout * 60;
}

static void LeaveTransmit() {
  audio->EndTx();
  tx_pictures.clear();
  tx_text.clear();
  while (tx_encoder.pop() != (unsigned)-1) {
  }
  tx_end = false;
  SetState(STATE_RX);
  audio->BeginRx();
  wf->reset();
  snr_meter.Reset();
  active_modem->rx_init();
  cw_memory.Reset();
  picture_watch.Reset();
}

static int rsid_repeats = 1;

void RepeatRsidOnce(int times) {
  rsid_repeats = std::min(5, std::max(1, times));
}

static void TransmitLoop() {
  TXscard->Open(0, active_modem->get_samplerate());
  audio->BeginTx();
  wf->reset();
  start_deadman();
  active_modem->set_stopflag(false);
  tail_seconds = -1;
  active_modem->tx_init();
  ReportBandwidth();

  // Morse code needs no announcement: people recognize it by ear.
  const bool rsid = progdefaults.TransmitRSid &&
                    active_modem->get_mode() != MODE_CW &&
                    ReedSolomon->assigned(active_modem->get_mode());
  for (int i = 0; rsid && i < rsid_repeats; i++) ReedSolomon->send(true);
  rsid_repeats = 1;

  while (trx_state == STATE_TX) {
    DoWork();
    if (quitting || TransmitTimedOut()) {
      tx_text.clear();
      active_modem->set_stopflag(true);
    }
    if (active_modem->tx_process() < 0) {
      active_modem->cwid();
      break;
    }
  }
  if (rsid && progdefaults.rsid_post) ReedSolomon->send(false);
  LeaveTransmit();
}

static void TuneLoop() {
  const int rate = active_modem->get_samplerate();
  const double step = TWOPI * active_modem->get_txfreq_woffset() / rate;
  const double amp = std::min(1.0, pow(10, progStatus.txlevel / 20.0));
  const int ramp = rate / 100;
  std::vector<float> buf(SCBLOCKSIZE);
  double phase = 0;
  int gain = 0;

  audio->BeginTx();
  wf->reset();
  start_deadman();
  while (true) {
    DoWork();
    const bool on = trx_state == STATE_TUNE && !quitting && !TransmitTimedOut();
    if (!on && gain == 0) break;
    for (auto &s : buf) {
      gain = on ? std::min(ramp, gain + 1) : std::max(0, gain - 1);
      s = amp * gain / ramp * sin(phase);
      phase = fmod(phase + step, TWOPI);
    }
    const std::vector<double> data(buf.begin(), buf.end());
    Play(data.data(), buf.data(), buf.size(), rate);
  }
  LeaveTransmit();
}

static void Initialise() {
  static bool done = false;
  if (done) return;
  done = true;

  progStatus.carrier = 1500;
  progStatus.noCATfreq = 14070000ULL;
  progStatus.lastmode = MODE_PSK31;
  progStatus.sldrSquelchValue = 5.0;
  progStatus.sldrPwrSquelchValue = 5.0;
  progStatus.VIEWER_psksquelch = progStatus.VIEWER_cwsquelch = 3.0;
  progStatus.VIEWER_rttysquelch = -6.0;
  progStatus.afconoff = true;
  progStatus.sqlonoff = true;
  progStatus.txlevel = -6.0;
  progStatus.repeatMacro = -1;
  progStatus.contestiatones = progdefaults.contestiatones;
  progStatus.contestiabw = progdefaults.contestiabw;
  progStatus.contestiamargin = progdefaults.contestiasmargin;
  progStatus.contestiainteg = progdefaults.contestiasinteg;
  progStatus.contestia8bit = progdefaults.contestia8bit;
  progStatus.oliviatones = progdefaults.oliviatones;
  progStatus.oliviabw = progdefaults.oliviabw;
  progStatus.oliviamargin = progdefaults.oliviasmargin;
  progStatus.oliviainteg = progdefaults.oliviasinteg;
  progStatus.olivia8bit = progdefaults.olivia8bit;
  progStatus.shaped_rtty = true;
  progStatus.WK_stopbits = 2;
  progStatus.psk8DCDShortFlag = progdefaults.psk8DCDShortFlag;

  // The transmit monitor and the multi-channel browser are desktop displays
  progdefaults.viewXmtSignal = false;
  progdefaults.report_when_visible = true;
  // Nothing is written to files
  progdefaults.fsq_enable_heard_log = progdefaults.fsq_enable_audit_log = false;
  progdefaults.ifkp_enable_heard_log = progdefaults.ifkp_enable_audit_log =
      false;
  // There is no dialog to confirm an RSID; the engine reports it instead
  for (auto &m : Modes()) {
    progdefaults.rsid_rx_modes.set(m.id % kVariantStep);
    progdefaults.rsid_tx_modes.set(m.id % kVariantStep);
  }
  progdefaults.rsid_tx_modes.set(MODE_EOT);
  // Follow every station that identifies its mode, wherever it is.
  progdefaults.rsidWideSearch = true;
  progdefaults.rsid_auto_disable = false;
  progdefaults.rsid_notify_only = false;
  progdefaults.disable_rsid_freq_change = false;

  wf = new waterfall;
  wf->Carrier(progStatus.carrier);
  RXscard = new Sound;
  TXscard = new Sound;
  ReedSolomon = new cRsId;
}

void Run() {
  SET_THREAD_ID(TRX_TID);
  Initialise();
  quitting = false;

  if (pending_mode < 0 && !active_modem) pending_mode = MODE_PSK31;
  if (!audio) return;
  SetState(STATE_RX);
  audio->BeginRx();
  while (!quitting) {
    DoWork();
    if (pending_mode >= 0) ApplyPendingMode();
    if (!active_modem) {
      MilliSleep(20);
      continue;
    }
    if (trx_state == STATE_TX)
      TransmitLoop();
    else if (trx_state == STATE_TUNE)
      TuneLoop();
    else
      receive_block();
  }
  listener->OnState(State::kStopped);
}

void Quit() { quitting = true; }

void SetMode(int m, int freq) {
  Post([=] {
    ApplyVariant(m);
    pending_mode = m;
    pending_freq = freq;
    if (trx_state != STATE_RX) {
      tx_text.clear();
      if (trx_state == STATE_TX) {
        StopTransmitting();
      } else {
        trx_state = STATE_RX;
      }
    }
  });
}

void SetFrequency(double f) {
  Post([=] {
    if (active_modem) {
      // A small step corrects the tuning to the same station.
      if (std::fabs(f - active_modem->get_freq()) > 50)
        cw_memory.ForgetText();
      else
        cw_memory.LearnAgain();
      active_modem->set_freq(f);
      Tuned();
      ForgetCwSpeed();
    }
  });
}

// A request to send applies to the mode that was chosen before it, also if the
// receive loop has not changed to that mode yet.
static void FinishModeChange() {
  if (trx_state == STATE_RX && pending_mode >= 0) ApplyPendingMode();
}

void Transmit(const std::string &s, bool end) {
  Post([=] {
    FinishModeChange();
    // An SSTV or APT picture has to be chosen first
    if (!active_modem || active_modem->get_mode() == MODE_SSTV ||
        active_modem->get_mode() == MODE_APT ||
        !CanTransmit(active_modem->get_mode()))
      return;
    for (size_t i = 0; i < s.size();) {
      size_t n = 1;
      while (i + n < s.size() && (s[i + n] & 0xC0) == 0x80) n++;
      tx_text.push_back(s.substr(i, n));
      i += n;
    }
    tx_end = end;
    if (trx_state == STATE_RX && active_modem) SetState(STATE_TX);
  });
}

// More than an hour of APT.
static const size_t kMaxRows = 10000;

bool PictureSize(int mode, int *width, int *height) {
  switch (mode % kVariantStep) {
    case MODE_SSTV:
      sstv::PictureSize(sstv::FormatAt(mode / kVariantStep), width, height);
      return true;
    case MODE_KGSTV:
      *width = 320;
      *height = 240;
      return true;
    case MODE_APT:
      *width = apt::PictureWidth(
          static_cast<apt::Format>(mode / kVariantStep));
      *height = 0;
      return true;
    default:
      return false;
  }
}

void TransmitRadiogram(const std::string &s,
                       std::vector<RadiogramPicture> pictures) {
  Post([pictures] {
    FinishModeChange();
    if (trx_state != STATE_RX || !active_modem ||
        !(active_modem->get_cap() & modem::CAP_IMG) ||
        active_modem->get_mode() < MODE_MFSK_FIRST ||
        active_modem->get_mode() > MODE_MFSK_LAST) {
      return;
    }
    tx_pictures.clear();
    for (const RadiogramPicture &p : pictures) {
      const bool valid =
          p.width > 0 && p.height > 0 && p.width < 4096 && p.height < 4096 &&
          p.rgb.size() == static_cast<size_t>(p.width) * p.height * 3 &&
          (p.samples_per_byte == 8 || p.samples_per_byte == 4 ||
           p.samples_per_byte == 2);
      if (!valid) {
        tx_pictures.clear();
        return;
      }
      tx_pictures.push_back(p);
    }
  });
  Transmit(s, true);
}

void TransmitPicture(std::vector<unsigned char> rgb) {
  Post([rgb] {
    FinishModeChange();
    int width;
    int height;
    if (trx_state != STATE_RX || !PictureSize(mode_id, &width, &height) ||
        rgb.empty()) {
      return;
    }
    const size_t row = width * 3;
    if (height > 0 ? rgb.size() != row * height
                   : rgb.size() % row != 0 || rgb.size() > row * kMaxRows) {
      return;
    }
    static_cast<PictureModem *>(active_modem)->set_picture(rgb);
    SetState(STATE_TX);
  });
}

void Tune() {
  Post([] {
    FinishModeChange();
    if (trx_state == STATE_RX && active_modem) SetState(STATE_TUNE);
  });
}

void SetCustomRtty(int baud, int shift, int bits) {
  Post([=] {
    custom_rtty[0] = std::min(9, std::max(0, baud));
    custom_rtty[1] = std::min(9, std::max(0, shift));
    custom_rtty[2] = std::min(2, std::max(0, bits));
    const int id = MODE_RTTY + 5 * kVariantStep;
    if (mode_id == id && trx_state == STATE_RX) {
      ApplyVariant(id);
      pending_mode = id;
    }
  });
}

void Receive(bool immediate) {
  Post([=] {
    tx_end = true;
    if (trx_state == STATE_TUNE) trx_state = STATE_RX;
    if (immediate) {
      tx_text.clear();
      StopTransmitting();
    }
  });
}

static void Emit(CharsetDistiller &d, unsigned int c, Text kind) {
  d.rx((unsigned char)c);
  if (d.data_length() > 0) {
    listener->OnText(kind, d.data());
    d.clear();
  }
}

}  // namespace headless

// ---------------------------------------------------------------------------
// The interface declared in headless/fl_digi.h
// ---------------------------------------------------------------------------
using namespace headless;

int get_tx_char() {
  unsigned int c = tx_encoder.pop();
  if (c != (unsigned)-1) return c;
  if (tx_text.empty()) {
    // NAVTEX reads a whole message at once and only stops at "no data"
    const trx_mode m = active_modem->get_mode();
    if (m == MODE_NAVTEX || m == MODE_SITORB) return GET_TX_CHAR_NODATA;
    return tx_end ? GET_TX_CHAR_ETX : GET_TX_CHAR_NODATA;
  }
  std::string s = tx_text.front();
  tx_text.pop_front();
  start_deadman();
  if (s[0] == kPictureMark) {
    if (tx_pictures.empty()) return GET_TX_CHAR_NODATA;
    LoadMfskPicture(active_modem, tx_pictures.front());
    tx_pictures.pop_front();
    return kPictureMark;
  }
  tx_encoder.push(s == "\n" ? "\r\n" : s);
  c = tx_encoder.pop();
  return c == (unsigned)-1 ? GET_TX_CHAR_NODATA : (int)c;
}

int get_secondary_char() {
  static size_t pos = 0;
  const std::string &s = progdefaults.secText;
  if (s.empty()) return '\r';
  if (pos >= s.size()) {
    pos = 0;
    return '\r';
  }
  return (unsigned char)s[pos++];
}

void put_rx_char(unsigned int data, int style) {
  if (cw_capture) {
    cw_capture->push_back({data, style});
    return;
  }
  Emit(rx_chars, data & 0xFF,
       style == FTextBase::RECV ? Text::kRx : Text::kCtrl);
  // Prosigns arrive as control text, e.g. "<BT>"
  if (!active_modem || active_modem->get_mode() != MODE_CW ||
      trx_state != STATE_RX)
    return;
  const bool plain = style == FTextBase::RECV;
  if (plain) ReportCwSpeed(cw_speed.Add(data, cw_tracked));
  cw_memory.AddText(data, plain, cw_tracked);
}
void put_echo_char(unsigned int data, int) {
  Emit(echo_chars, data & 0xFF, Text::kTx);
}
void put_sec_char(char c) {
  listener->OnText(Text::kSecondary, std::string(1, c));
}
void put_rx_data(int *data, int len) { listener->OnRaster(data, len); }

void put_status(const char *msg, double, status_timeout) {
  listener->OnStatus(msg);
}
void put_Status1(const char *msg, double, status_timeout) {
  listener->OnStatus(msg);
}
void put_Status2(const char *msg, double, status_timeout) {
  if (active_modem && active_modem->get_mode() == MODE_ANALYSIS)
    listener->OnStatus(std::string(msg) + " Hz");
}
void put_MODEstatus(const char *, ...) {}
void put_MODEstatus(trx_mode) {}
void put_freq(double f) {
  wf->Carrier((int)(f + 0.5));
  listener->OnFrequency(f);
}
void put_Bandwidth(int bw) {
  wf->Bandwidth(bw);
  headless::reported_bandwidth = bw;
  listener->OnBandwidth(bw);
}
void put_cwRcvWPM(double wpm) { headless::cw_tracked = wpm; }
void callback_set_metric(double m) { listener->OnMetric(m); }
void set_CWwpm() {}

void set_scope_mode(Digiscope::scope_mode) {}
void set_scope(double *, int, bool) {}
void set_phase(double, double, bool) {}
void set_rtty(double, double, double) {}
void set_video(double *d, int len, bool) {
  // WWV: one second per column, dark where the tick is
  const int step = 5;
  std::vector<int> column(len / step, 255);
  for (size_t i = 0; i < column.size(); i++)
    for (int k = 0; k < step; k++)
      column[i] = std::min(column[i], 255 - (int)d[i * step + k]);
  listener->OnRaster(column.data(), column.size());
}
void set_zdata(cmplx *, int) {}
void set_scope_xaxis_1(double) {}
void set_scope_xaxis_2(double) {}
void set_scope_clear_axis() {}
void viewaddchr(int, int, char, int) {}
void viewclearchannel(int) {}

// Called by the RSID detector while it is still using the modem, so the
// change is applied by run() once the current block is finished.
void init_modem(trx_mode m, int freq) {
  pending_mode = CurrentId(m);
  pending_freq = freq;
}
void init_modem_squelch(trx_mode m, int freq) { init_modem(m, freq); }
void notify_rsid(trx_mode m, int freq) {
  char s[80];
  snprintf(s, sizeof(s), "RSID: %s @ %d Hz", mode_info[m].name, freq);
  listener->OnStatus(s);
}
void notify_rsid_eot(trx_mode, int) {
  listener->OnStatus("RSID: end of transmission");
}
void rsid_eot_squelch() {}
void toggleRSID() { progdefaults.rsid = !progdefaults.rsid; }
void note_qrg(bool, const char *, const char *, trx_mode, unsigned long long,
              int) {}
void set_rtty_tab_widgets() {}
void set_olivia_tab_widgets() {}
void set_dominoex_tab_widgets() {}
void set_contestia_tab_widgets() {}
void activate_mfsk_image_item(bool) {}
void activate_thor_image_item(bool) {}
void activate_wefax_image_item(bool) {}
// Only automatic replies call this; the operator starts every transmission
void start_tx() {}
time_t secs() { return time(0); }

static const char *Utc(const char *format) {
  static thread_local char s[4][16];
  static thread_local int next = 0;
  char *p = s[next++ % 4];
  time_t now = time(0);
  struct tm tm;
  gmtime_r(&now, &tm);
  strftime(p, 16, format, &tm);
  return p;
}
const char *zdate(void) { return Utc("%Y%m%d"); }
const char *ztime(void) { return Utc("%H%M%S"); }

const unsigned long zmsec(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1000UL + ts.tv_nsec / 1000000UL;
}

void start_deadman() { tx_last_activity = time(0); }
void stop_deadman() { tx_last_activity = time(0); }

void trx_xmit_wfall_queue(int, const double *, size_t) {}
void trx_transmit() {
  if (trx_state == STATE_RX) SetState(STATE_TX);
}
void trx_receive() {
  if (active_modem) active_modem->set_stopflag(true);
}
