// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Headless counterpart of fl_digi.h: the functions through which modems
// report results and obtain transmit text. Implemented in headless/ui_port.cxx.
#ifndef FLDIGI_HEADLESS_FL_DIGI_H_
#define FLDIGI_HEADLESS_FL_DIGI_H_

#include <sys/time.h>
#include <time.h>

#include <string>

#include "FL/fl_utf8.h"
#include "Nav.h"
#include "Viewer.h"
#include "digiscope.h"
#include "globals.h"
#include "headless/fl_stubs.h"
#include "headless/textio.h"
#include "headless/waterfall.h"
#include "nanoIO.h"
#include "serial.h"
#include "util.h"
#include "winkeyer.h"

extern waterfall *wf;

enum status_timeout { STATUS_CLEAR, STATUS_DIM, STATUS_NUM };

// Negative values so that they cannot collide with transmit data
#define GET_TX_CHAR_NODATA -1  // no data available
#define GET_TX_CHAR_ETX -3     // end of transmission requested

extern int get_tx_char();
extern int get_secondary_char();
extern void put_echo_char(unsigned int data, int style = FTextBase::XMIT);
extern void put_rx_char(unsigned int data, int style = FTextBase::RECV);
extern void put_sec_char(char chr);
extern void put_rx_data(int *data, int len);

extern void put_status(const char *msg, double timeout = 0.0,
                       status_timeout action = STATUS_CLEAR);
extern void put_MODEstatus(const char *fmt, ...) format__(printf, 1, 2);
extern void put_MODEstatus(trx_mode mode);
extern void put_Status1(const char *msg, double timeout = 0.0,
                        status_timeout action = STATUS_CLEAR);
extern void put_Status2(const char *msg, double timeout = 0.0,
                        status_timeout action = STATUS_CLEAR);
extern void put_freq(double frequency);
extern void put_Bandwidth(int bandwidth);
extern void put_cwRcvWPM(double wpm);
extern void callback_set_metric(double metric);
extern void set_CWwpm();

extern void set_scope_mode(Digiscope::scope_mode md);
extern void set_scope(double *data, int len, bool autoscale = true);
extern void set_phase(double phase, double quality, bool highlight);
extern void set_rtty(double, double, double);
extern void set_video(double *, int, bool = true);
extern void set_zdata(cmplx *, int);
extern void set_scope_xaxis_1(double y1);
extern void set_scope_xaxis_2(double y2);
extern void set_scope_clear_axis();

// keying through flrig, see rigsupport.h
extern Cserial rigio;
extern void flrig_cwio_send_text(std::string);
extern void flrig_fskio_send_text(std::string s);
extern void flrig_get_baud();
extern void flrig_get_idles();
extern void flrig_get_stopbits();

extern void start_tx();
extern time_t secs();
extern Fl_Double_Window *fl_digi_main;
extern Digiscope *digiscope;

extern void init_modem(trx_mode mode, int freq = 0);
extern void init_modem_squelch(trx_mode mode, int freq = 0);
extern void rsid_eot_squelch();
extern void toggleRSID();
extern void note_qrg(bool no_dup = true, const char *prefix = " ",
                     const char *suffix = " ", trx_mode mode = NUM_MODES,
                     unsigned long long rfc = 0ULL, int afreq = 0);
extern void set_rtty_tab_widgets();
extern void set_olivia_tab_widgets();
extern void set_dominoex_tab_widgets();
extern void set_contestia_tab_widgets();

extern void start_deadman();
extern void stop_deadman();

extern const char *zdate(void);
extern const char *ztime(void);
extern const unsigned long zmsec(void);

extern void activate_mfsk_image_item(bool b);
extern void activate_thor_image_item(bool b);
extern void activate_wefax_image_item(bool b);

#endif  // FLDIGI_HEADLESS_FL_DIGI_H_
