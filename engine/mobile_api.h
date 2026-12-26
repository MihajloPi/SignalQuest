// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/* C interface to the engine for foreign-language front ends (dart:ffi).
 *
 * Results are polled: the engine thread stores them and the UI collects them
 * at its own pace. All functions may be called from one UI thread. */
#ifndef FLDIGI_HEADLESS_MOBILE_API_H_
#define FLDIGI_HEADLESS_MOBILE_API_H_

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FD_WF_WIDTH 750  /* pixels of a row */
#define FD_WF_HZ 20000   /* kept with 1 Hz each */
#define FD_WF_HEIGHT 160 /* newest row first */

typedef struct {
  double frequency;
  double metric; /* signal quality, 0 .. 100 */
  double peak;   /* input level, 0 .. 1 */
  int32_t state; /* 0 stopped, 1 receiving, 2 transmitting, 3 tuning */
  int32_t mode;
  int32_t bandwidth;
  int32_t input_ok;
  int32_t output_ok;
  int32_t waterfall_seq; /* changes when there is a new image */
  int32_t raster_seq;
  int32_t picture_seq;
  int32_t picture_width;
  int32_t picture_height;
  int32_t saved_seq; /* changes when a picture is complete */
  int32_t saved_width;
  int32_t saved_height;
  int32_t cw_rx_wpm;     /* 0 while not certain */
  int32_t tx_percent;    /* of the picture being sent */
  int32_t saved_source;  /* 0 the chosen mode, 1 SSTV, 2 KG-STV */
  int32_t picture_count; /* changes when a new picture begins */
  double snr;            /* dB in 2500 Hz; -100 while there is no signal */
  double tx_scan;        /* part of the picture rows sent, or -1 */
} FdStatus;

int32_t FdModeCount(void);
int32_t FdModeId(int32_t index);
const char *FdModeName(int32_t index);
const char *FdModeGroup(int32_t index);
int32_t FdModeCanTransmit(int32_t index);
const char *FdModeAdif(int32_t index); /* ADIF MODE, "" if none */
const char *FdModeAdifSubmode(int32_t index);

/// Device ids: 0 = system default, -1 = none.
void FdStart(int32_t input_device, int32_t output_device);
void FdStop(void); /* returns when audio is released */
/* A JPEG file of at most max_bytes from Android's RGBA pixels, or null. info
   gets its size, width, height and quality. Free it with FdFreeJpeg(). */
uint8_t *FdMakeJpeg(const uint8_t *rgba, int32_t width, int32_t height,
                    int32_t max_bytes, int32_t progressive, int32_t *info);
void FdFreeJpeg(uint8_t *jpeg);
void FdSetAudioDevices(int32_t input, int32_t output);
/* Play on the left side only, for devices with several loudspeakers. */
void FdSetOneSide(int32_t on);
/* Whether the phone has a microphone source without processing. */
void FdSetUnprocessed(int32_t on);

void FdSetMode(int32_t mode);
void FdSetFrequency(double hz);
void FdSetCallsign(const char *call); /* sent by FSQ */
/* WEFAX: start receiving a picture now (1), or wait for the next one (0) */
void FdFax(int32_t receive);
void FdTransmit(const char *utf8, int32_t end);
/* The size of the pictures that a mode sends. Returns 0 if it sends none. */
int32_t FdPictureSize(int32_t mode, int32_t *width, int32_t *height);
/* Sends a picture of this size, SSTV and KG-STV only. */
void FdTransmitPicture(const uint8_t *rgba, int32_t size);
/* Adds a picture to the next radiogram. samples_per_byte is 8, 4 or 2. */
void FdAddPicture(const uint8_t *rgba, int32_t width, int32_t height,
                  int32_t color, int32_t samples_per_byte);
/* Sends text with the added pictures in the places of the characters 0x05.
 * Only for MFSK-16, 32, 64 and 128. */
void FdTransmitRadiogram(const char *utf8);
void FdTune(void);
void FdReceive(int32_t immediate);
/* squelch_on, squelch, afc, reverse, tx_level, rsid_rx, rsid_tx, cw_wpm,
 * kgstv_scale (0 finest to 15), rtty_baud, rtty_shift, rtty_bits (indices, for
 * "RTTY custom"). Returns 0 for an unknown name. */
int32_t FdSetOption(const char *name, double value);

void FdGetStatus(FdStatus *out);
/* Next run of text of one kind: 0 rx, 1 tx echo, 2 control, 3 secondary,
 * 4 status message, 5 callsign, 6 the number of the last characters of kinds 0
 * and 2 that better ones will replace. Returns its length, 0 if there is none.
 * Never splits a UTF-8 sequence. */
int32_t FdReadText(uint8_t *buf, int32_t size, int32_t *kind);
/* The newest rows, up to FD_WF_HEIGHT, each of FD_WF_WIDTH * 4 bytes. Returns
 * waterfall_seq, which counts all rows, for exactly these rows. A pixel is the
 * strongest of its frequencies; the first one begins at first_hz. */
int32_t FdGetWaterfall(uint8_t *rgba, int32_t rows, double first_hz,
                       double hz_per_pixel);
/* The signal strength in the newest row, FD_WF_WIDTH bytes: 0 is 3 dB below the
 * noise and 255 is 42 dB above it. The frequencies are those of the waterfall.
 */
void FdGetSpectrum(uint8_t *levels, double first_hz, double hz_per_pixel);
/* 256 colors of 3 bytes, from no signal to the strongest one */
void FdSetWaterfallColors(const uint8_t *rgb);
/* Feld Hell: takes whole columns of *height grey bytes; returns the count */
int32_t FdReadRaster(uint8_t *buf, int32_t size, int32_t *height);
void FdGetPicture(uint8_t *rgba, int32_t size);
void FdGetSavedPicture(uint8_t *rgba, int32_t size);
/* Both channels of the APT picture that arrives, or of the last complete one:
   1818 grey pixels in a row. Returns their number, 0 for other pictures. What
   is known about the format is written to about, for the functions below. */
int32_t FdAptChannels(int32_t saved, uint8_t *grey, int32_t size,
                      int32_t *about);
/* Makes FdAptWidth() RGBA pixels in a row from them. */
int32_t FdAptWidth(int32_t about, int32_t color);
void FdRenderApt(const uint8_t *grey, int32_t rows, int32_t about,
                 int32_t color, uint8_t *rgba);

#ifdef __cplusplus
}
#endif
#endif  // FLDIGI_HEADLESS_MOBILE_API_H_
