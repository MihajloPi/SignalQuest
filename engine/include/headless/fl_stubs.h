// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// No-op stand-ins for the few FLTK names that leak into modem headers.
//
// They let the modem sources compile unmodified without FLTK. Nothing here
// draws: everything the user sees goes through headless/engine.h.
#ifndef FLDIGI_HEADLESS_FL_STUBS_H_
#define FLDIGI_HEADLESS_FL_STUBS_H_

typedef unsigned char uchar;
typedef unsigned int Fl_Color;
typedef int Fl_Font;
typedef int Fl_Align;

enum {
  FL_BLACK = 56,
  FL_RED = 88,
  FL_GREEN = 63,
  FL_YELLOW = 95,
  FL_BLUE = 216,
  FL_MAGENTA = 248,
  FL_CYAN = 223,
  FL_DARK_RED = 72,
  FL_DARK_GREEN = 60,
  FL_WHITE = 255,
  FL_FOREGROUND_COLOR = 0,
  FL_BACKGROUND_COLOR = 49,
  FL_BACKGROUND2_COLOR = 7,
  FL_SELECTION_COLOR = 15
};
enum { FL_HELVETICA = 0, FL_COURIER = 4, FL_TIMES = 8, FL_SCREEN = 13 };

enum { FL_NORMAL_SIZE = 14 };

struct Fl {
  static void awake() {}
  static void awake(void (*)(void *), void * = 0) {}
  static void add_timeout(double, void (*)(void *), void * = 0) {}
  static void repeat_timeout(double, void (*)(void *), void * = 0) {}
  static void remove_timeout(void (*)(void *), void * = 0) {}
  static void flush() {}
  static void lock() {}
  static void unlock() {}
};

class Fl_Widget {
 public:
  Fl_Widget() {}
  Fl_Widget(int, int, int, int, const char * = 0) {}
  virtual ~Fl_Widget() {}
  void show() {}
  void hide() {}
  void redraw() {}
  void activate() {}
  void deactivate() {}
  bool visible() const { return false; }
  void label(const char *) {}
  void image(void *) {}
  void column_widths(const int *) {}
  double value() const { return 0; }
  template <typename T>
  int value(T) {
    return 0;
  }
};

typedef Fl_Widget Fl_Group;
typedef Fl_Widget Fl_Double_Window;
typedef Fl_Widget Fl_Button;
typedef Fl_Widget Fl_Light_Button;
typedef Fl_Widget Fl_Check_Button;
typedef Fl_Widget Fl_Box;
class Fl_Choice : public Fl_Widget {};
typedef Fl_Widget Fl_Counter;
typedef Fl_Widget Fl_Browser;
typedef Fl_Widget Fl_Hold_Browser;
typedef Fl_Widget Fl_Value_Slider;
typedef Fl_Widget Fl_Counter2;
typedef Fl_Widget Fl_Value_Slider2;
typedef Fl_Widget Fl_Slider2;
typedef Fl_Widget Fl_Input2;
class Fl_Image;
class Fl_Shared_Image;

#endif  // FLDIGI_HEADLESS_FL_STUBS_H_
