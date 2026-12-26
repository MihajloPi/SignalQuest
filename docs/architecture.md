# Architecture

    app/       Flutter app (Dart) and a little Kotlin
    engine/    C++ around the modems: audio, pictures, C interface
    fldigi/    the modem sources of fldigi 4.2.13, only the files needed
    docs/      documentation
    tools/     scripts that make data files, icons and music

## From the microphone to the screen

    AAudio  ->  engine thread  ->  modem (fldigi, SSTV, KG-STV or APT)
                      |                       |
                 waterfall, SNR          text, pictures
                      \______ mobile_api ______/
                                  |  polled through dart:ffi
                             Controller  ->  widgets

Sending goes the other way, and the sent audio also feeds the waterfall.

**One thread owns the modem.** Everything else asks it to do work with
`headless::Post()`. The Dart side never waits for it: it polls the status and
queues several times a second.

## engine/

| File | Purpose |
| --- | --- |
| `engine.cpp` | Receive and transmit loop, choice of modem, Auto |
| `mobile_api.h` | The C functions used by the app |
| `android_audio.cpp` | Input and output with AAudio |
| `picture_modems.cpp` | SSTV, KG-STV and APT as fldigi modems |
| `sstv/`, `third_party/mmsstv/` | SSTV, with MMSSTV's demodulator |
| `apt/` | APT of the NOAA satellites, with colour and for SSB |
| `kgstv/` | KG-STV, a C++ port of Open KG-STV |
| `waterfall.cpp`, `snr_meter.h`, `cw_speed.h` | Measurements |
| `cw_afc.h` | Width of the CW filter, and finding the CW signal |
| `cw_memory.h` | Decoding the beginning of a CW station again |
| `dsp/sound_spectrum.cpp` | The spectrum for the waterfall, from the 48 kHz of the sound card |
| `dsp/channel_picker.h` | Takes the better one of two microphones |
| `dsp/` | Array math with VOLK, or plain C++ without it; see [Performance](performance.md) |
| `zeroed_memory.cpp` | New objects start as zeros, because several modems read unset members |
| `platform_stubs.cpp`, `include/` | Replace fldigi's windows |

`FdStatus` in `mobile_api.h` and its copy in `app/lib/engine.dart` must have the
same fields in the same order.

## fldigi/

The files come from fldigi 4.2.13 (commit `e7c3ab37`). Changes are inside
`#ifdef FLDIGI_HEADLESS`, except an added `#include` in `scamp_protocol.h`, a
corrected read beyond a buffer in `jalocha/pj_mfsk.h`, the RSID search in
`rsid.cpp` and the filter sum in `filters.h`, so they can be compared and merged easily.
`engine/include` comes first in the include path and shadows fldigi's headers for
windows and settings. The style of these files is left alone.

To take over a new fldigi version, copy the same files, apply the
`FLDIGI_HEADLESS` parts again and run all engine tests.

## app/lib/

| File | Purpose |
| --- | --- |
| `controller.dart` | State of the app; the only user of the engine |
| `engine.dart` | dart:ffi bindings |
| `platform.dart`, `positioning.dart` | Calls to Kotlin |
| `home.dart`, `*_page.dart`, `picture_*.dart` | Screens |
| `file_transfer.dart`, `reed_solomon.dart` | Files over the air |
| `macros.dart`, `station.dart`, `logbook.dart` | Station data |
| `locator.dart`, `world.dart`, `satellite_view.dart` | Position and maps |

The Kotlin code opens Android's camera, gallery and share dialogs, saves
pictures, reads positions and satellites, lists audio devices, and runs
`ReceptionService` for reception in the background.
