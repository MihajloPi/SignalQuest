// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: LGPL-3.0-or-later

// The few Windows and MMSSTV names that the MMSSTV modem sources use.
#ifndef FLDIGI_HEADLESS_SSTV_COMPAT_H
#define FLDIGI_HEADLESS_SSTV_COMPAT_H

#include <ctype.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <new>

typedef uint32_t DWORD;
typedef uint8_t BYTE;
typedef uint16_t WORD, USHORT;
typedef uint32_t UINT;
typedef int BOOL;
typedef const char *LPCSTR;
#ifndef TRUE
#define TRUE 1
#define FALSE 0
#endif
#define __fastcall
#define ABS(c) ((c) < 0 ? -(c) : (c))

static const double SampFreq = 11025.0, SampBase = 11025.0;

// The constructors leave some members unset, so an object behaved according to
// what its memory held before. (Change for fldigi.)
struct ZeroFilled {
  static void *operator new(size_t size) {
    void *p = calloc(1, size);
    if (!p) throw std::bad_alloc();
    return p;
  }
  static void operator delete(void *p) { free(p); }
};

struct SstvSys {
  double m_SampFreq, m_TxSampOff;
  int m_bCQ100, m_TestDem, m_UseRxBuff, m_CWIDSpeed, m_CWIDFreq;
};
static const SstvSys sys = {SampFreq, 0, 0, 0, 1, 0, 1000};

#endif
