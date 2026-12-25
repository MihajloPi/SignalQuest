// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Desktop facilities that have no headless equivalent: serial keyers, rig
// control, KISS/ARQ, logging of SYNOP reports, picture files. The settings
// that would enable them stay off, so these are link-time placeholders.
#include <config.h>

#include <cstdarg>
#include <cstdio>
#include <string>

#ifdef __ANDROID__
#include <android/log.h>
#endif

#include "ICOMkeying.h"
#include "KYkeying.h"
#include "Nav.h"
#include "YAESUkeying.h"
#include "audio_alert.h"
#include "configuration.h"
#include "data_io.h"
#include "debug.h"
#include "digiscope.h"
#include "globals.h"
#include "main.h"
#include "modem.h"
#include "nanoIO.h"
#include "notify.h"
#include "picture.h"
#include "serial.h"
#include "sound.h"
#include "synop.h"
#include "winkeyer.h"

// Needs globals.h.
#include "arq_io.h"

// --- logging ---
debug::level_e debug::level = debug::ERROR_LEVEL;
unsigned int debug::mask = ~0u;

void debug::log(level_e, const char *func, const char *, int line,
                const char *format, ...) {
  char buf[1024];
  va_list ap;
  va_start(ap, format);
  vsnprintf(buf, sizeof(buf), format, ap);
  va_end(ap);
#ifdef __ANDROID__
  __android_log_print(ANDROID_LOG_INFO, "fldigi", "%s:%d %s", func, line, buf);
#else
  fprintf(stderr, "%s:%d %s\n", func, line, buf);
#endif
}
void debug::elog(const char *func, const char *srcf, int line,
                 const char *text) {
  log(ERROR_LEVEL, func, srcf, line, "%s: %s", text, strerror(errno));
}

// --- directories and mode flags ---
// Cannot be opened: the frequency analysis would log to a file there
std::string AnalysisDir = "/dev/null/", FMTDir = "/dev/null/";
std::string HomeDir, TempDir, PicsDir, AvatarDir, DebugDir;
bool mailserver = false, mailclient = false;
int data_io_enabled = DISABLED_IO;
PTT *push2talk = 0;
Caudio_alert *audio_alert = new Caudio_alert;
void center_rxfilt_at_track() {}

// --- keyers and rig control ---
bool use_nanoIO = false, nanoIO_isCW = false, use_Nav = false;
bool use_KYkeyer = false, use_ICOMkeyer = false, use_FTkeyer = false;
void nano_send_char(int) {}
void nano_PTT(int) {}
void set_nanoIO() {}
void set_nanoCW() {}
void set_nanoWPM(int) {}
void set_nano_dash2dot(float) {}
void Nav_send_char(int) {}
void set_KYkeyer() {}
void set_ICOMkeyer() {}
void set_FTkeyer() {}
void KYkeyer_send_char(int) {}
void ICOMkeyer_send_char(int) {}
void FTkeyer_send_char(int) {}
int WK_send_char(int) { return 0; }
void WK_set_wpm() {}
void WK_set_comp() {}
void WK_reset_timing() {}
void WKFSK_send_char(int) {}
void flrig_cwio_send_text(std::string) {}
void flrig_fskio_send_text(std::string) {}
void flrig_get_baud() {}
void flrig_get_idles() {}
void flrig_get_stopbits() {}
Cserial rigio;

Cserial::Cserial() : fd(-1) {}
Cserial::~Cserial() {}
bool Cserial::OpenPort() { return false; }
void Cserial::ClosePort() {}
void Cserial::SetDTR(bool) {}
void Cserial::SetRTS(bool) {}
void Cserial::SetPTT(bool) {}
bool Cserial::ReadByte(unsigned char &) { return false; }
int Cserial::ReadBuffer(unsigned char *, int) { return 0; }
int Cserial::WriteBuffer(unsigned char *, int) { return 0; }
void Cserial::FlushBuffer() {}
int configuration::BaudRate(size_t) { return 1200; }

// --- PSKmail / KISS ---
void pskmail_notify_rsid(trx_mode) {}
void pskmail_notify_s2n(double, double, double) {}
bool bcast_rsid_kiss_frame(int, int, int, int, int) { return false; }

// --- SYNOP weather decoding (needs the desktop station database) ---
namespace {
struct no_synop : synop {
  void init() {}
  void cleanup() {}
  void add(char) {}
  void flush(bool) {}
  bool enabled(void) const { return false; }
} no_synop_;
}  // namespace
const synop_callback *synop::ptr_callback = 0;
synop *synop::instance() { return &no_synop_; }
bool SynopDB::Init(const std::string &) { return false; }

// --- pictures: pixels go to the engine listener, nothing is drawn or saved ---
picture::picture(int x, int y, int w, int h, int)
    : Fl_Widget(x, y, w, h), vidbuf(0), bufsize(0) {}
picture::~picture() {}
int picture::handle(int) { return 0; }
void picture::draw() {}
void picture::resize(int, int, int, int) {}
int picture::save_png(const char *, bool, const char *) { return 0; }

// --- audio files (libsndfile is not linked) ---
SoundBase::SoundBase()
    : sample_frequency(0),
      txppm(0),
      rxppm(0),
      tx_src_state(0),
      rx_src_state(0),
      wrt_buffer(0),
      ofCapture(0),
      ifPlayback(0),
      ofGenerate(0),
      capture_state(0),
      playback_state(0),
      generate_state(0) {}
SoundBase::~SoundBase() {}
int SoundBase::startGenerate(std::string, int) { return 0; }
void SoundBase::pauseGenerate() {}
void SoundBase::stopGenerate() {}
int SoundBase::startPlayback(std::string, int) { return 0; }
void SoundBase::pausePlayback() {}
void SoundBase::stopPlayback() {}
int SoundBase::startCapture(std::string, int) { return 0; }
void SoundBase::pauseCapture() {}
void SoundBase::stopCapture() {}
int SoundBase::Audio(std::string) { return 0; }

// --- logbook, KML and downloaded station lists ---
#include "headless/logbook.h"
#include "kmlserver.h"
#include "record_loader.h"
cQsoDb qsodb;
cAdifIO adifFile;
std::string logbook_filename;
void loadBrowser(bool) {}
QsoHelper::QsoHelper(int) : qso_rec(0) {}
QsoHelper::~QsoHelper() {}
void QsoHelper::Push(ADIF_FIELD_POS, const std::string &) {}
KmlServer *KmlServer::GetInstance() { return 0; }
void KmlServer::CustomDataT::Push(const char *, const std::string &) {}
RecordLoaderInterface::RecordLoaderInterface() {}
RecordLoaderInterface::~RecordLoaderInterface() {}
int RecordLoaderInterface::LoadAndRegister() { return -1; }
std::string RecordLoaderInterface::base_filename() const { return ""; }
std::pair<std::string, bool> RecordLoaderInterface::storage_filename(
    bool) const {
  return std::make_pair(std::string(), false);
}

// Referenced by the NULL modem behind a null check
void Digiscope::mode(scope_mode) {}
