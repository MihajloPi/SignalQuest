#include <string.h>

#include "headless/fl_stubs.h"
static inline const char *fl_filename_name(const char *p) {
  const char *s = strrchr(p, '/');
  return s ? s + 1 : p;
}
