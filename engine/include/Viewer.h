// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement for the multi-channel signal browser.
#ifndef FLDIGI_HEADLESS_INCLUDE_VIEWER_H_
#define FLDIGI_HEADLESS_INCLUDE_VIEWER_H_
#include "headless/fl_stubs.h"
extern Fl_Double_Window *dlgViewer;
extern void viewaddchr(int ch, int freq, char c, int md);
extern void viewclearchannel(int ch);
#endif  // FLDIGI_HEADLESS_INCLUDE_VIEWER_H_
