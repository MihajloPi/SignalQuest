<p align="center"><img src="docs/images/hero.jpg" alt="SignalQuest on a phone, sending a picture, and on a tablet, receiving a radiogram"></p>

<p align="center">
  <a href="docs/video/signalquest-teaser.mp4"><img src="docs/video/signalquest-teaser.webp" width="300" alt="Teaser: text, SSTV contact, logbook, radiogram and looks"></a><br>
  <a href="docs/video/signalquest-teaser.mp4">Watch the teaser with sound</a> (83 s; long transmissions are sped up)
</p>

<p align="center"><a href="https://ko-fi.com/mihajlopi">☕ Support SignalQuest on Ko-fi</a></p>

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

## On the air: phone and tablet

Everything below went from loudspeaker to microphone across a room, without a
cable; the stripes in the pictures are its echo. The phone is YT1GS in Nis, the
tablet plays AJ7GO in Florida.

### An SSTV contact

| | |
| --- | --- |
| 1. YT1GS calls CQ | <img src="docs/images/contact-1.png" alt="CQ picture sent by the phone and received by the tablet"> |
| 2. AJ7GO answers with a report | <img src="docs/images/contact-2.png" alt="Report sent by the tablet in landscape and received by the phone"> |
| 3. YT1GS returns the report | <img src="docs/images/contact-3.png" alt="Report sent by the phone and received by the tablet in portrait"> |
| 4. AJ7GO says 73 | <img src="docs/images/contact-4.png" alt="73 picture sent by the tablet in portrait and received by the phone"> |
| 5. YT1GS says 73, both log the contact | <img src="docs/images/contact-5.png" alt="The filled log form"> |

Slower formats show more detail. Robot 72 and PD120, with the format recognized by
the tablet:

<img src="docs/images/robot72.png" alt="Robot 72 picture on both devices">
<img src="docs/images/pd120.png" alt="PD120 picture on both devices">

### Text

BPSK-125 in both directions, the mode recognized by its RSID:

<img src="docs/images/text-phone-to-tablet.png" alt="Text from the phone to the tablet in portrait">
<img src="docs/images/text-tablet-to-phone.png" alt="Text from the tablet in landscape to the phone">

### Files

A text file in PSK-250R can be read while it arrives. If a part is lost, here
because the phone was muted for half a minute, the receiver asks for it and the
sender repeats only that:

<img src="docs/images/file.png" alt="A text file arriving on the tablet">
<img src="docs/images/file-missing.png" alt="The phone offers to send the missing part, and the complete file on the tablet">

Pictures: [the Earth from Meteosat-12](https://commons.wikimedia.org/wiki/File:Meteosat-12-fci-march-equinox-2025-noon.jpg),
EUMETSAT; [the Earth from DSCOVR](https://commons.wikimedia.org/wiki/File:Africa_and_Europe_from_a_Million_Miles_Away.png),
NASA; [aurora over Eielson Air Force Base](https://commons.wikimedia.org/wiki/File:Aurora_borealis_over_Eielson_Air_Force_Base,_Alaska.jpg),
United States Air Force. Texts: Wikipedia,
[Slow-scan television](https://en.wikipedia.org/wiki/Slow-scan_television) and
[Amateur radio](https://en.wikipedia.org/wiki/Amateur_radio),
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), shortened.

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

- There is no PTT or rig control. Use VOX on the radio or the interface.
- Not tested with a real radio, a USB audio interface or a wired headset yet.
- Tested on one phone (Android 17) and one tablet (Android 14).

## Support

SignalQuest is free. If it is useful to you, you can support its development on
[Ko-fi](https://ko-fi.com/mihajlopi). Thank you, and 73!

## Licence

Copyright (C) 2026 MihajloPi and SignalQuest contributors.

SignalQuest is free software under the
[GNU General Public License, version 3](LICENSE) or later. It comes with
absolutely no warranty. It contains work under other licences: see
[docs/licensing.md](docs/licensing.md).

SignalQuest is not made or endorsed by the authors of fldigi, MMSSTV or KG-STV.
