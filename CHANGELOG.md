# Changelog

## 1.0.6 - 2026-12-26

- Checks for a newer version on GitHub at each start; can be turned off in the
  settings
- The picture quality of KG-STV is with the mode instead of in the settings
- A nicer card for supporting the developer, on Ko-fi or GitHub Sponsors

## 1.0.5 - 2026-12-26

- ON AIR lights up red while transmitting; tap it to stop
- CW: once the pitch and speed of a station are known, the last 10 seconds are
  decoded again, so the beginning of its call is not lost
- Bluetooth as audio input and output
- The sound is sent also when radio control is on but not connected. A text that
  the radio refuses to send is not lost
- No false warning about a transmitting radio that was never connected

## 1.0.4 - 2026-12-26

- Received and sent pictures have a tab of their own instead of a line in the settings
- The settings of RTTY custom are with the RTTY modes
- No RSID before CW
- A found position also fills in the country, state and county, without internet
- Radio control through rigctld (Hamlib): frequency, mode and switching to transmit
- Answer a received picture with it in a corner of your own, in SSTV, KG-STV and
  radiograms

## 1.0.3 - 2026-12-25

- "Support the developer" in the settings of the version from GitHub
- CW: the marker shows the width of the filter, not that of the mode before
- CW: the receive filter fits the speed (40 Hz at 18 WPM instead of 150 Hz), and
  AFC finds the signal near the tapped frequency. Far fewer errors in noise
- The waterfall zooms up to 8 times, with a button or two fingers
- The waterfall has the Classic colors by Youssef Touil unless others were chosen

## 1.0.2 - 2026-12-25

- Uses about 300 MB less memory: room for 100,000 log entries was reserved but
  never used
- The search for RSID is several times faster
- Filters and the waterfall use VOLK
- The screen needs about half as much processor time while receiving

## 1.0.1 - 2026-12-25

First version of SignalQuest, based on the modems of fldigi 4.2.13.

- Text, picture, mixed and measuring modes of fldigi on Android
- Four looks, and the waterfall color maps of SDR++
- SSTV (from MMSSTV) and KG-STV (from Open KG-STV)
- Automatic recognition of modes, and reception in the background
- Picture editor with layouts; pictures inside the received text
- Radiograms, and files with Reed-Solomon error correction
- Macros, logbook with ADIF export, weather, map, position and satellites
- Files: live view with name, callsign, base64 and preview; waterfall; advice on
  modes that need a clean link
- Sending works when the mode is changed in the same step, for example from SSTV
- Stop cuts off long interleavers after a second
- Phones stay upright, tablets may be turned
- Photos are sent as normal or progressive JPEG files of a chosen size
- The header of a file tells its size
- Weather: the API key is checked and hidden
- Weather sheet with icons, details and the nearest city
- "No audio input" is shown only when the input stays away for two seconds
- Every source file names its licence
- Thunderstorm warning from the weather around the station, the forecast and
  official warnings, also while the app is closed
- Weather icons of OpenWeatherMap; reports are kept for ten minutes, also after a
  restart
- New application ID `io.github.mihajlopi.signalquest`; Android treats it as a new
  app
- All C++ files end in `.cpp` and `.h` and are formatted in Google's style
- The first start explains and asks for all permissions
- Files: the opening and the RSID are sent three times, chunks have a header with
  callsign and QTH, and the receiver can ask for the parts that are missing
- Text and pictures in files are shown while they arrive, without asking
- PSK-R modes also work with quiet microphones
- A picture is no longer saved twice when the app is opened again
