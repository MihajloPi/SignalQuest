// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement for the desktop test-signal dialog (always hidden).
#ifndef FLDIGI_HEADLESS_INCLUDE_TEST_SIGNAL_H_
#define FLDIGI_HEADLESS_INCLUDE_TEST_SIGNAL_H_
#include "headless/fl_stubs.h"
extern Fl_Double_Window *test_signal_window;
extern Fl_Counter2 *noiseDB;
extern Fl_Check_Button *btnNoiseOn;
extern Fl_Counter *ctrl_freq_offset;
extern Fl_Check_Button *btnOffsetOn;
extern Fl_Counter2 *xmtimd;
extern Fl_Check_Button *btn_imd_on;
#endif  // FLDIGI_HEADLESS_INCLUDE_TEST_SIGNAL_H_
