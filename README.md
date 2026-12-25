<p align="center"><img src="app/assets/brand/logo.png" width="220" alt="SignalQuest"></p>

# SignalQuest

Digital modes for amateur radio on Android phones and tablets: text, pictures, radiograms
and small files. SignalQuest uses the modems of
[fldigi](https://sourceforge.net/projects/fldigi/) with a touch interface, and
adds SSTV and KG-STV.

It works through the microphone and speaker, or through an audio cable on the
headphone jack or USB-C.

## Screenshots

| Text modes | Sending a picture | Choosing a mode |
| :---: | :---: | :---: |
| <img src="docs/images/main.png" width="250" alt="Main screen with waterfall, received and sent text"> | <img src="docs/images/sstv-sending.png" width="250" alt="SSTV picture with callsigns, a line shows the progress"> | <img src="docs/images/modes.png" width="250" alt="Modes divided into text, images, mixed and other"> |

| Map and signal paths | Weather and storm warning | Files with error correction |
| :---: | :---: | :---: |
| <img src="docs/images/map.png" width="250" alt="Globe with short and long path to Tokyo"> | <img src="docs/images/weather.png" width="250" alt="Current weather and thunderstorm check"> | <img src="docs/images/files.png" width="250" alt="Sending and receiving files"> |

A tablet in **Auto** recognizes the picture that the phone above is sending through
its loudspeaker, here Robot 36 with the echoes of the room:

<img src="docs/images/tablet-receiving.png" width="800" alt="Tablet receiving an SSTV picture in landscape">

The Earth in the pictures: [Meteosat-12, EUMETSAT](https://commons.wikimedia.org/wiki/File:Meteosat-12-fci-march-equinox-2025-noon.jpg). YT3ALT is an
invented callsign.

## What it does

- **More than 200 modes**: PSK, RTTY, CW, Olivia, Contestia, MFSK, THOR,
  DominoEX, MT63, Throb, Hellschreiber, FSQ, IFKP, SCAMP, SSTV and KG-STV, and
  reception of NAVTEX, SITOR-B, WEFAX and WWV. See [the mode list](docs/modes.md).
- **Auto**: waits for a signal, recognizes its mode, decodes it and waits again.
- **Pictures**: receive, edit, add callsigns and reports with layouts, send, and
  keep them in the gallery. Received pictures also appear in the text where they
  arrived.
- **Radiograms**: text with pictures in between, in MFSK.
- **Files** up to 64 KB with Reed-Solomon error correction, in any suitable mode.
- **Reception in the background**, with a notification for each picture.
- **Station tools**: macros, logbook with ADIF export, locator from the mobile
  network or satellites, sky view, map and globe with short and long path,
  weather with a thunderstorm warning, SNR display, and CW that follows the speed of the other station.

## Install

Android 9 or later on a 64-bit ARM phone or tablet. Take `SignalQuest-arm64.apk` from the
Releases page, or from the newest successful run of the "Android APK" workflow,
and open it on the phone.

You need an amateur radio licence to transmit on the air. Receiving needs none in
most countries.

## Documentation

| Document | For |
| --- | --- |
| [User guide](docs/user-guide.md) | Operating the app |
| [Modes](docs/modes.md) | What each mode can do |
| [Privacy](docs/privacy.md) | Permissions, and what leaves the phone |
| [Building](docs/building.md) | Building the app and running the tests |
| [Architecture](docs/architecture.md) | How the code is organized |
| [File transfer format](docs/file-transfer.md) | Writing a compatible program |
| [Releasing](docs/releasing.md) | Signing key, GitHub workflow, versions |
| [Licensing](docs/licensing.md) | All licences and what they require |
| [Contributing](CONTRIBUTING.md) | Code style and rules |
| [Changelog](CHANGELOG.md) | Versions |

## Known limits

- There is no PTT or rig control. Use VOX on the radio or the interface.
- Not tested with a real radio, a USB audio interface or a wired headset yet.
- Tested on one phone (Android 17) and one tablet (Android 14).

## Licence

Copyright (C) 2026 MihajloPi and SignalQuest contributors.

SignalQuest is free software under the
[GNU General Public License, version 3](LICENSE) or later. It comes with
absolutely no warranty. It contains work under other licences: see
[docs/licensing.md](docs/licensing.md).

SignalQuest is not made or endorsed by the authors of fldigi, MMSSTV or KG-STV.
