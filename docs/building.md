# Building and testing

## Requirements

| Tool | Version used |
| --- | --- |
| Flutter | 3.50.4 |
| JDK | 21 (17 or later) |
| Android SDK platform | 37.0, build tools 37.0.0 |
| Android NDK | 28.2.13676358 |
| CMake from the Android SDK | 4.1.2 |
| Python | 3, to build VOLK |

For the modem tests on Linux: CMake 3.18 or later, a C++14 compiler and Python 3.
The first build downloads libsamplerate, libjpeg-turbo, VOLK and Mako, and checks
their hashes. `-DSIGNALQUEST_VOLK=OFF` builds without VOLK.

## The app

    cd app
    flutter pub get
    flutter run --release
    flutter build apk --release --target-platform android-arm64

The APK is in `app/build/app/outputs/flutter-apk/`. Use release builds: the modems
are always optimized, but the interface is slow in debug builds.

## Tests

    cd app
    flutter analyze
    flutter test

    cmake -S engine -B build/engine
    cmake --build build/engine -j
    ctest --test-dir build/engine --output-on-failure

The engine tests need no phone or sound card. They send with a modem, add noise
and decode the result:

| Test | Checks |
| --- | --- |
| `modes` | A text or picture in every mode |
| `radiogram` | Text and pictures in MFSK |
| `cw_speed` | Measuring the speed of a CW station |
| `dsp` | VOLK and the filters against plain C++ |

Programs for experiments, in `build/engine`:

    loopback --list                 all modes with their numbers
    loopback 1 0.5                  mode 1 with much noise
    loopback --rsid 99              recognition by RSID
    loopback --auto 99              recognition in the automatic mode
    loopback --watch 168            a picture received beside another mode
    sstv_test --file in.f32 out.ppm decode 11025 Hz float samples
    apt_test                        APT with noise, another clock and SSB radios
    apt_test --file in.f32 out.ppm  decode 11025 Hz float samples
    radiogram_test --receive MODE in.f32 8000 prefix
    rx_bench 62 in.f32 20           processor time and memory of receiving
    dsp_test x                      speed of VOLK

To search for memory errors, build with `-DCMAKE_BUILD_TYPE=Debug
-DFLDIGI_PLAIN_MEMORY=ON` and run `valgrind loopback 99`. Without that option
`zeroed_memory.cpp` hides members that a modem forgot to set.

To run one on a phone, build with the NDK's toolchain file and copy it to
`/data/local/tmp`.

## Watching the phone while testing

    adb shell setprop debug.fldigi.monitor 1
    adb logcat -v raw -s fldigi_mon

`engine/monitor.h` describes the lines.

## Data files

`tools/make_cities.py` makes the city list from GeoNames,
`tools/make_regions.py` the list of countries, states and counties, and
`tools/make_icons.py` the icons from the logo. `tools/make_music.py` makes the music of the
video. `app/assets/world.txt` holds the
land outlines (`L`) and borders of Natural Earth's 1:110m map, as longitude and
latitude.
