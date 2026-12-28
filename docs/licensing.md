# Licensing

This is a practical overview, not legal advice.

## The licence of SignalQuest

SignalQuest as a whole is under the **GNU General Public License, version 3 or
later** ([LICENSE](../LICENSE)). This is not a free choice: it contains the
modems of fldigi, which are under this licence, so every program built from them
must be too.

You may use, change, share and sell it. If you give the app to anybody, you must
also give them the source code of that version under the same licence.

## Included work

| Work | Where | Licence | Text |
| --- | --- | --- | --- |
| [fldigi](https://sourceforge.net/projects/fldigi/) 4.2.13, Dave Freese W1HKJ and [others](../fldigi/AUTHORS) | `fldigi/` | GPL-3.0-or-later (a few files GPL-2.0-or-later or LGPL-3.0-or-later) | [GPL-3.0](../app/assets/licenses/GPL-3.0.txt) |
| MMSSTV modem, Makoto Mori JE3HHT and Nobuyuki Oba | `engine/third_party/mmsstv/` | LGPL-3.0-or-later | [LGPL-3.0](../app/assets/licenses/LGPL-3.0.txt) |
| [Open KG-STV](https://github.com/DH5DAX/open-kgstv), Michael Beck DH5DAX and contributors, ported to C++ | `engine/kgstv/` | MIT | [text](../app/assets/licenses/open-kgstv.txt) |
| MFSK code for Olivia and Contestia, Pawel Jalocha | `fldigi/src/include/jalocha/` | Part of fldigi; the files name only their copyright | see below |
| tiniconv | `fldigi/src/libtiniconv/` | LGPL-2.0-only | [LGPL-2.0](../app/assets/licenses/LGPL-2.0.txt) |
| Locator functions of Hamlib | `fldigi/src/misc/locator.cpp` | LGPL-2.0-or-later | [LGPL-2.0](../app/assets/licenses/LGPL-2.0.txt) |
| SCAMP protocol, Daniel Marks | `fldigi/src/scamp/scamp_protocol.cpp` | zlib-style | [text](../app/assets/licenses/scamp.txt) |
| PortAudio ring buffer, Ross Bencina and Phil Burk | `fldigi/src/include/ringbuffer.h` | MIT | [text](../app/assets/licenses/portaudio-ringbuffer.txt) |
| [libsamplerate](https://github.com/libsndfile/libsamplerate) 0.2.2 | downloaded by CMake | BSD-2-Clause | [text](../app/assets/licenses/libsamplerate.txt) |
| [PFFFT](https://github.com/marton78/pffft) 1.3.2, Julien Pommier, Hayati Ayguen, Dario Mambro and UCAR | downloaded by CMake | BSD-like (FFTPACK) | [text](../app/assets/licenses/pffft.txt) |
| [libjpeg-turbo](https://libjpeg-turbo.org) 3.2.2 | downloaded by CMake | IJG and BSD-3-Clause | [text](../app/assets/licenses/libjpeg-turbo.txt) |
| [VOLK](https://www.libvolk.org) 3.3.0, GNU Radio project | downloaded by CMake; `libvolk.so`, a library of its own | LGPL-3.0-or-later | [LGPL-3.0](../app/assets/licenses/LGPL-3.0.txt) |
| [cpu_features](https://github.com/google/cpu_features), Google | part of `libvolk.so` | Apache-2.0, some files BSD | [text](../app/assets/licenses/cpu_features.txt) |
| [Mako](https://www.makotemplates.org) 1.4.3 and MarkupSafe 3.0.4 | used while building VOLK, not in the app | MIT, BSD-3-Clause | |
| LLVM libc++ (Android NDK) | linked into the native library | Apache-2.0 with LLVM exception | [text](../app/assets/licenses/llvm-libcxx.txt) |
| Flutter and its Dart packages | linked into the app | BSD-3-Clause, Apache-2.0, MIT and others | "Licences" page in the app |
| AndroidX, Kotlin, Guava, Okio, ReLinker, JSpecify | linked into the app | Apache-2.0 | [text](../app/assets/licenses/Apache-2.0.txt) |
| Protocol Buffers, Google | part of AndroidX DataStore | BSD-3-Clause | [text](../app/assets/licenses/protobuf.txt) |
| [GeoNames](https://www.geonames.org) cities and regions | `app/assets/cities.tsv`, `places.bin`, `regions.txt` | CC BY 4.0 | [notice](../app/assets/licenses/data.txt) |
| Waterfall color maps of [SDR++](https://github.com/AlexandreRouma/SDRPlusPlus), Alexandre Rouma; made by Youssef Touil, Paul PD0SWL, Ryzerth, csete, B.I.D.S., Yaroslav Andrianov and Google AI, as each file says | `app/assets/waterfall/`, unchanged data files; no code of SDR++ is used | GPL-3.0-only: SDR++ does not say "or later" | [notice](../app/assets/licenses/data.txt), [GPL-3.0](../app/assets/licenses/GPL-3.0.txt) |
| [Earth from Meteosat-12](https://commons.wikimedia.org/wiki/File:Meteosat-12-fci-march-equinox-2025-noon.jpg), EUMETSAT | Screenshots in `docs/images/`, not in the app | Free use with attribution | Named in [screenshots.md](screenshots.md#credits) |
| [Earth from DSCOVR](https://commons.wikimedia.org/wiki/File:Africa_and_Europe_from_a_Million_Miles_Away.png), NASA, and [aurora](https://commons.wikimedia.org/wiki/File:Aurora_borealis_over_Eielson_Air_Force_Base,_Alaska.jpg), United States Air Force | Screenshots in `docs/images/`, not in the app | Public domain | Named in [screenshots.md](screenshots.md#credits) |
| Texts of Wikipedia | The same screenshots | CC BY-SA 4.0 | Named in [screenshots.md](screenshots.md#credits) |
| Photos of a [spring garden](https://commons.wikimedia.org/wiki/File:Colorful_spring_garden.jpg) by Anita Martinz, of the [Eiffel Tower](https://commons.wikimedia.org/wiki/File:Tour_Eiffel_Wikimedia_Commons.jpg) by Benh Lieu Song and of [Hopetoun Falls](https://commons.wikimedia.org/wiki/File:Hopetoun_falls.jpg) by Diliff | Screenshots in `docs/images/` and videos in `docs/video/`, not in the app | [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/), public domain, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) | Named in [screenshots.md](screenshots.md#credits) |
| Roboto font, Google | Titles in the videos in `docs/video/`, not in the app | Apache-2.0 | |
| Music of the videos in `docs/video/` | Calculated by programs written for SignalQuest, the one of 1.1.0 by `tools/make_music.py`, without recordings of others | GPL-3.0-or-later, as SignalQuest | |
| [Natural Earth](https://www.naturalearthdata.com) map | `app/assets/world.txt` | public domain | [notice](../app/assets/licenses/data.txt) |

The color maps of SDR++ are under version 3 of the GPL only, so the app with them can
be passed on under version 3. Without them, the rest allows later versions too.

tiniconv allows only version 2 of the GNU *Library* GPL, but section 3 of that
licence lets anybody use it under any later version of the ordinary GPL, so it
fits in a GPL-3 program.

Five files of fldigi name no licence (`fsq_varicode.cpp`, `ifkp_varicode.cpp`,
`audio_alert.h`, `crc8.h` and `pj_mfsk.h`), and seven more in `jalocha/` name only
their copyright. They are used under the licence of fldigi as a whole, which has
distributed them that way for years.

The files written for SignalQuest are copyright (C) 2026 MihajloPi and SignalQuest
contributors, under the GPL, version 3 or later. Every source file names its
licence in an `SPDX-License-Identifier` line or a copyright notice; files that
name none are under the GPL, version 3 or later, too.

Ideas, but no code, came from [apt-encoder](https://github.com/tom2238/apt-encoder)
(GPL-2.0): sending colours with APT. How SignalQuest does it is its own.

## What must be in place to publish

| Requirement | Reason | Status |
| --- | --- | --- |
| Full GPL text with the source | GPL section 4 | `LICENSE` |
| Source of every published APK available to everyone who can get the APK | GPL section 6 | The repository is public, and each release has the tag of its source |
| Licences and copyright notices inside the app | GPL, LGPL, BSD, MIT, Apache | Settings > SignalQuest |
| "No warranty" and "free software" shown in the app | GPL section 5d | Settings > SignalQuest |
| Statement that fldigi and MMSSTV were changed, and when | GPL and LGPL | Below |
| Naming GeoNames, its licence and the changes | CC BY 4.0 | In the app and here |
| Not including OpenWeather's icons: no clear licence was found, so the app downloads them | Copyright | Kept on the phone only |
| Naming OpenWeather with a link and its logo where its data is used | OpenWeather's terms (ODbL) | On the weather page; the logo is downloaded. Check the terms of your plan |

If you give away a changed version, you have the same duties, even if your repository
is private. Publishing in a store does not change them, and no extra terms may
restrict them.

Not needed: a licence from the authors of the modes. fldigi, MMSSTV and Open
KG-STV already allow this use under the conditions above.

## Changes to included work

Made in December 2026 for SignalQuest:

- **fldigi 4.2.13**, commit `e7c3ab37`: only the files needed by the modems are
  included. Parts that use the desktop windows are left out with
  `#ifdef FLDIGI_HEADLESS` in `cw.cpp`, `feld.cpp`, `fmt.cpp`, `fsq.cpp`,
  `globals.cpp`, `ifkp.cpp`, `mfsk.cpp`, `rsid.cpp`, `thor.cpp`, `fl_digi.h`,
  `globals.h`, `logbook.h`, `qrunner.h` and `waterfall.h`. `scamp_protocol.h`
  includes `stdint.h`. A read beyond the end of a buffer, used by Olivia and
  Contestia, is corrected in `pj_mfsk.h`.
  All files are reformatted in Google's style, and the endings `.cxx` and `.H` are
  changed to `.cpp` and `.h`; the compiled code is the same.
- **MMSSTV**: only the modem and its filters are included, without the Windows
  interface, repeater, scopes and notch filters. Memory is set to zero at the
  start and released correctly. The files are reformatted.
- **Open KG-STV**: rewritten from Python in C++.

## Name and logo

The SignalQuest name and logo identify the app that MihajloPi publishes. The logo was
made with Google Gemini. Its copyright, as far as there is one, is under the GPL,
version 3 or later, like the app.

The GPL covers copyright only. As its section 7(e) allows, no rights under trademark
law are granted for the name and the logo:

- You may pass on unchanged copies of the app with its name and logo.
- You may say that your work is based on SignalQuest or works with it.
- Give a changed version another name, logo and application ID, and do not suggest that
  MihajloPi made or endorses it. A fork for sending changes back may keep them.

The name is not registered as a trademark. fldigi, MMSSTV and KG-STV are named only to
say where the code and modes come from.

## Portrait

`app/assets/brand/developer.jpg`, also visible in `docs/images/support.png`, shows the
developer. It is Copyright (C) MihajloPi and not under the GPL. You may pass it on
unchanged as part of unchanged copies of SignalQuest. Leave it out of changed versions,
and do not use it for anything else.
