# Privacy

SignalQuest has no account, no advertising and no analytics. Your station data,
logbook, pictures and files stay on the phone.

## What leaves the phone

- **What you transmit** is public by nature: anyone can receive it. Macros can
  contain your name, place and locator.
- **Weather**: only when you use `<WX>` or "Show the weather now", the app sends
  the centre of your locator square and your API key to
  `api.openweathermap.org`. OpenWeather's own privacy policy applies.
- **Weather icons** are downloaded from `openweathermap.org`, each once.
- **Thunderstorm warning**, only if you turn it on: the same, every 10 to 15
  minutes, also while the app is closed, with 24 more points up to 75 km around
  you.
- **Radio control**, only if you turn it on: commands for your radio go to the
  computer you entered, without encryption.
- **Update check**, unless you turn it off in the settings: at each start the app
  asks `api.github.com` for the newest version. GitHub sees your internet address,
  but the app sends nothing about you. GitHub's own privacy policy applies.
- **Sharing and exporting**, when you do it.

Android's own backup, if it is on, may include the app's data (station, logbook,
settings and API key) in your Google account.

Android itself may contact Google to find the position from mobile networks and
Wi-Fi, depending on your phone's location settings.

## Permissions

| Permission | Use |
| --- | --- |
| Microphone | Receiving. Audio is decoded on the phone and never recorded or sent |
| Location (precise and approximate) | Finding your locator, only when you open the position page or ask for your position in the station form |
| Notifications, vibration | Showing background reception, received pictures and thunderstorm warnings |
| Foreground service, wake lock | Background reception, only when turned on |
| Internet, network state | Weather, radio control, update check |
| Start after a restart | Thunderstorm warning, only when turned on |

The camera and gallery are opened through Android's own apps, so the app sees
only the picture you choose.

## For developers

A computer connected with adb can make the app write received text and small
previews of pictures to the system log: `adb shell setprop debug.fldigi.monitor 1`.
It is off by default, and turns off when the phone restarts.
