// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement: no nanoIO keyer.
#ifndef FLDIGI_HEADLESS_INCLUDE_NANOIO_H_
#define FLDIGI_HEADLESS_INCLUDE_NANOIO_H_
extern bool use_nanoIO;
extern bool nanoIO_isCW;
extern void nano_send_char(int c);
extern void nano_PTT(int val);
extern void set_nanoIO();
extern void set_nanoCW();
extern void set_nanoWPM(int wpm);
extern void set_nano_dash2dot(float wt);
#endif  // FLDIGI_HEADLESS_INCLUDE_NANOIO_H_
