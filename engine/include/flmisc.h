// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement: there are no pop-up windows.
#ifndef FLDIGI_HEADLESS_INCLUDE_FLMISC_H_
#define FLDIGI_HEADLESS_INCLUDE_FLMISC_H_
struct notify_dialog {
  void notify(const char *, double) {}
};
static inline void show_notifier(notify_dialog *) {}
#endif  // FLDIGI_HEADLESS_INCLUDE_FLMISC_H_
