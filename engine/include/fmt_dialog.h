// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement for the frequency measurement panel: the frequency
// under the cursor is measured and reported as a status message.
#ifndef FLDIGI_HEADLESS_INCLUDE_FMT_DIALOG_H_
#define FLDIGI_HEADLESS_INCLUDE_FMT_DIALOG_H_

#include <string>

#include "fl_digi.h"
#include "fmt.h"
#include "headless/fl_stubs.h"
#include "plot_xy.h"

#ifdef __ANDROID__  // has no thread cancellation; the recording thread is not
                    // started
#define PTHREAD_CANCEL_ASYNCHRONOUS 0
static inline int pthread_setcanceltype(int, int *) { return 0; }
#endif

struct fmt_plot_t {
  void show_1(bool) {}
  void show_2(bool) {}
};
struct fmt_enable {
  bool on;
  bool value() const { return on; }
  void value(bool) {}
  void redraw() {}
};

static fmt_plot_t fmt_plot_, *fmt_plot = &fmt_plot_;
static fmt_enable fmt_on = {true}, fmt_off = {false};
static fmt_enable *btn_unk_enable = &fmt_on, *btn_ref_enable = &fmt_off,
                  *btn_fmt_record = &fmt_off, *btn_fmt_record_wav = &fmt_off,
                  *btn_fmt_autorecord = &fmt_off;
static Fl_Widget fmt_widget, *cnt_fmt_auto_record_time = &fmt_widget,
                             *qsoFreqDisp = &fmt_widget;
struct fmt_box {
  void color(int) {}
  void redraw() {}
};
static fmt_box fmt_box_, *box_fmt_recording = &fmt_box_;
struct fmt_output {
  void value(const char *) {}
};
static fmt_output fmt_output_, *txt_fmt_wav_filename = &fmt_output_;

static std::string fmt_value;
static void put_unk_value(const char *msg) { fmt_value = msg; }
static void put_unk_amp(const char *msg) {
  put_status((fmt_value + " Hz  " + msg + " dB").c_str());
}
static void put_ref_value(const char *) {}
static void put_ref_amp(const char *) {}
static void set_fmt_scope() {}
static void clear_ref_scope() {}
static void clear_unk_scope() {}

#endif  // FLDIGI_HEADLESS_INCLUDE_FMT_DIALOG_H_
