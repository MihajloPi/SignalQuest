# Changelog

## 1.1.1 - 2026-12-28

- The licence page also lists the Android libraries, and the terms for the name and
  logo
- The weather page shows the logo of OpenWeather and opens its website

## 1.1.0 - 2026-12-26

- APT: a preamble before the picture tells the receiver whether it is in colour, how wide
  it is and where it begins and ends. Narrow pictures arrive without black margins. A
  postamble tells the same to receivers that missed the beginning
- APT: received pictures can be shown in colour or in the regular way, also later
- APT wide: black and white pictures with twice the width, 1818 pixels
- APT is received with a weak carrier and in noisy rooms. Colour pictures were taken for
  black and white ones there, and parts were lost
- APT: where the echoes of a room weaken one sideband, pictures no longer lose their
  colours or become pure black and white
- APT: a received picture no longer changes the kind that you chose for sending
- Tablets play on one side only: the sounds of both sides cancelled the APT carrier
- Phones show the spectrum above the waterfall
- The zoom button of the waterfall stops at 8 times instead of starting again
- APT: the first lines of a picture are no longer too pale
- Phones without an unprocessed microphone source (for example Samsung A52): their
  noise suppression no longer removes parts of the signal
- Phones with two microphones: the better one is used. Android mixed both, and some
  frequencies cancelled each other

## 1.0.7 - 2026-12-26

- APT, the picture mode of the NOAA weather satellites: receives and sends, in black
  and white or in colour, with pictures of any height. It can be sent as standard AM or,
  for HF, in a form that fits into the filter of an SSB radio
- While a phone sends a picture, the picture has its own window. It can be made small to
  use the other tabs
- What is on the screen can be cleared while a picture arrives, such as noise before it
- The photo editor has Fill, Fit and Stretch, and the photo can be moved and resized
  freely
- Tablets show the spectrum above the waterfall
- The waterfall and the spectrum show up to 20 kHz when zoomed out. They start with 0 to
  2700 Hz
- The chosen SSTV, KG-STV or APT format follows the received picture, so that the
  answer is sent in the same one
- SSTV and KG-STV: the layouts are buttons below the picture. CQ needs neither a
  photo nor the callsign of another station
- Tablets in landscape show pictures, received text and the text to send on the right;
  the waterfall and the commands are on the left
- The end of a transmission is no longer cut off on some phones. SSTV pictures lost
  their callsign (FSKID) that way
- The new Text tab keeps the text of logged contacts and the received and sent
  radiograms, with their pictures
- SSTV: choose the detector (Hilbert transform, PLL or zero crossing) and the
  differentiator below the modes, as in MMSSTV
- The callsign sent with a picture (FSKID) is shown below it, and is read also with
  the echo of a room
- A picture that arrives while you prepare one is shown on the TX side
- Auto changes to the mode of the signal it recognizes and stays there. In the
  background it goes on waiting for the next signal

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
