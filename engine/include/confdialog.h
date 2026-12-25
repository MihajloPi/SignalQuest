// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless replacement for the generated configuration dialog. The modems
// mirror a few settings into its widgets; those writes go nowhere here.
#ifndef FLDIGI_HEADLESS_INCLUDE_CONFDIALOG_H_
#define FLDIGI_HEADLESS_INCLUDE_CONFDIALOG_H_

#include "configuration.h"
#include "globals.h"
#include "headless/fl_stubs.h"
#include "modem.h"

extern Fl_Counter2 *cntCWbandwidth;
extern Fl_Counter2 *cntcwsbandwidth;
extern Fl_Value_Slider2 *sldrHellBW;
extern Fl_Value_Slider2 *sldrCWxmtWPM;
extern Fl_Counter2 *cntr_nanoCW_WPM;
extern Fl_Widget *cntCW_WPM, *out_CATkeying_test_result,
    *out_CATkeying_compensation, *cwio_test_result, *btn_cw_dtr_calibrate;

#endif  // FLDIGI_HEADLESS_INCLUDE_CONFDIALOG_H_
