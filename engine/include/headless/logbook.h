// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement for the logbook window. The record type is the real
// one; writing to the desktop log is off (WEFAX_AdifLog, NVTX_AdifLog).
#ifndef FLDIGI_HEADLESS_LOGBOOK_H_
#define FLDIGI_HEADLESS_LOGBOOK_H_

#include <string>

#include "field_def.h"
#include "qso_db.h"
#include "threads.h"

struct cAdifIO {
  int writeLog(const char *, cQsoDb *, bool = true) { return 0; }
};
extern cQsoDb qsodb;
extern cAdifIO adifFile;
extern std::string logbook_filename;
extern void loadBrowser(bool keep_pos = false);

#endif  // FLDIGI_HEADLESS_LOGBOOK_H_
