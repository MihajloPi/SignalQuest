<p align="center"><a href="https://ko-fi.com/mihajlopi"><img src="https://ko-fi.com/img/githubbutton_sm.svg" alt="Support me on Ko-fi"></a></p>

# SignalQuest

<p align="center"><img src="docs/images/hero.jpg" alt="SignalQuest on a phone, sending a picture, and on a tablet, receiving a radiogram"></p>

<p align="center">
  <a href="docs/video/signalquest-1.1.0.mp4"><img src="docs/video/signalquest-1.1.0.webp" width="720" alt="New in 1.1.0: APT in colour and wide, the spectrum on phones, SSTV and the four looks"></a><br>
  <a href="docs/video/signalquest-1.1.0.mp4">What is new in 1.1.0, with sound</a> (64 s) ·
  <a href="docs/video/signalquest-teaser.mp4">Tour of the app</a> (83 s). Long transmissions are sped up.
</p>

Digital modes for amateur radio on Android phones and tablets: text, pictures, radiograms
and small files. SignalQuest uses the modems of
[fldigi](https://sourceforge.net/projects/fldigi/) with a touch interface, and
adds SSTV, KG-STV and NOAA APT.

It works through the microphone and speaker, or through an audio cable on the
headphone jack or USB-C.

## Screenshots

| Text modes | Sending a picture | Choosing a mode |
| :---: | :---: | :---: |
| <img src="docs/images/main.png" width="250" alt="Main screen with waterfall, received and sent text"> | <img src="docs/images/sstv-sending.png" width="250" alt="SSTV picture with callsigns, a line shows the progress"> | <img src="docs/images/modes.png" width="250" alt="Modes divided into text, images, mixed and other"> |

[More screenshots](docs/screenshots.md): an SSTV contact, text and files between a
phone and a tablet, the map and the weather. The pictures and texts in them are
[credited there](docs/screenshots.md#credits).

## What it does

- **More than 200 modes**: PSK, RTTY, CW, Olivia, Contestia, MFSK, THOR,
  DominoEX, MT63, Throb, Hellschreiber, FSQ, IFKP, SCAMP, SSTV, KG-STV and APT, and
  reception of NAVTEX, SITOR-B, WEFAX and WWV. See [the mode list](docs/modes.md).
- **Auto**: waits for a signal, recognizes its mode, decodes it and waits again.
- **Pictures**: receive, edit, add callsigns and reports with layouts, send, and
  keep them in the gallery. APT sends them in colour, or up to 1818 pixels wide in black
  and white. Received pictures also appear in the text where they
  arrived.
- **Radiograms**: text with pictures in between, in MFSK.
- **Files** up to 64 KB with Reed-Solomon error correction, in any suitable mode.
  The receiver can ask for parts that were lost.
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
| [Screenshots](docs/screenshots.md) | What the app looks like |
| [Modes](docs/modes.md) | What each mode can do |
| [Privacy](docs/privacy.md) | Permissions, and what leaves the phone |
| [Building](docs/building.md) | Building the app and running the tests |
| [Architecture](docs/architecture.md) | How the code is organized |
| [Performance](docs/performance.md) | Processor time and memory, with and without VOLK |
| [File transfer format](docs/file-transfer.md) | Writing a compatible program |
| [Releasing](docs/releasing.md) | Signing key, GitHub workflow, versions |
| [Licensing](docs/licensing.md) | All licences and what they require |
| [Contributing](CONTRIBUTING.md) | Code style and rules |
| [Changelog](CHANGELOG.md) | Versions |

## Known limits

- Controlling a radio needs a computer with `rigctld` in the same network. Without it,
  use VOX on the radio or the interface.
- Not tested with a real radio, a USB audio interface or a wired headset yet.
- Tested on two phones and one tablet. Pictures in APT need a cable or a radio: through
  loudspeaker and microphone, the echoes of a room blur them.

## Support

SignalQuest is free. If it is useful to you, you can support its development on
[Ko-fi](https://ko-fi.com/mihajlopi). Thank you, and 73!

## Licence

Copyright (C) 2026 MihajloPi and SignalQuest contributors.

SignalQuest is free software under the
[GNU General Public License, version 3](LICENSE) or later. It comes with
absolutely no warranty. It contains work under other licences: see
[docs/licensing.md](docs/licensing.md).

The licence does not cover the use of the SignalQuest name and logo for changed
versions: see [name and logo](docs/licensing.md#name-and-logo).

SignalQuest is not made or endorsed by the authors of fldigi, MMSSTV or KG-STV.
