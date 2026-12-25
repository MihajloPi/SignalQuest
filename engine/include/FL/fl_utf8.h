// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include <stdio.h>
#include <unistd.h>
#define fl_fopen fopen
#define fl_access access
/// ISO 8859-1 to UTF-8; returns the length
static inline int fl_utf8froma(char *dst, unsigned size, const char *src,
                               unsigned len) {
  unsigned n = 0;
  for (unsigned i = 0; i < len && n + 2 < size; i++) {
    unsigned char c = src[i];
    if (c < 128)
      dst[n++] = c;
    else {
      dst[n++] = 0xC0 | (c >> 6);
      dst[n++] = 0x80 | (c & 63);
    }
  }
  if (size) dst[n] = 0;
  return n;
}
