// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement for FTextRXTX.h: only the style enum is needed.
#ifndef FLDIGI_HEADLESS_TEXTIO_H_
#define FLDIGI_HEADLESS_TEXTIO_H_

class FTextBase {
 public:
  enum TEXT_ATTR { RECV, XMIT, CTRL, SKIP, ALTR, FSQ_TX, FSQ_DIR, FSQ_UND };
};

#endif  // FLDIGI_HEADLESS_TEXTIO_H_
