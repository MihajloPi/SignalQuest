// Headless replacement: there are no pop-up windows.
#ifndef FLDIGI_HEADLESS_INCLUDE_FLMISC_H_
#define FLDIGI_HEADLESS_INCLUDE_FLMISC_H_
struct notify_dialog {
  void notify(const char *, double) {}
};
static inline void show_notifier(notify_dialog *) {}
#endif  // FLDIGI_HEADLESS_INCLUDE_FLMISC_H_
