// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement for the GUI request queues. Everything that touches a
// modem runs on the engine thread and there is no GUI thread to defer to, so
// a request is a direct call.
#ifndef FLDIGI_HEADLESS_QRUNNER_H_
#define FLDIGI_HEADLESS_QRUNNER_H_

#include <functional>

#include "threads.h"

#define REQ(...) std::bind(__VA_ARGS__)()
#define REQ_SYNC REQ
#define REQ_DROP REQ
#define REQ_FLUSH(t_) ((void)0)
#define QRUNNER_DROP(v_) ((void)0)

#endif  // FLDIGI_HEADLESS_QRUNNER_H_
