# User guide

## First start

Enter your callsign. Without one the app only receives. The other fields (name,
QTH, locator, radio, power, antenna) fill in macros and the logbook, and can be
changed later in **Settings > Station**. Only ASCII characters are accepted,
because most modes cannot send others.

Allow the microphone when Android asks. Everything received comes through it.

## Connecting a radio

| Connection | What to do |
| --- | --- |
| None | Put the phone next to the speaker of the radio. Good for a first try. |
| Headphone jack | Use a cable for a phone headset (4 contacts) and an attenuator to the radio. |
| USB-C | Use a USB audio interface or an interface with built-in sound card. |
| Bluetooth | Use an adapter or headset. Good for listening and for robust modes; its compression can disturb fast modes and pictures. The microphone of a headset is made for speech and can filter out radio signals, so it is rarely good for receiving. While nothing is connected, the app works as with Automatic. |

Choose the input and output in **Settings > Audio**. To switch
the radio to transmit, turn on VOX in the radio or the interface, or see
[Controlling the radio](#controlling-the-radio).

Set the level with **Settings > Transmit level**. Start low and raise it until
the radio shows full power without ALC action. Too much audio makes a wide,
distorted signal. **Tune** sends a steady tone for this.

**ON AIR** on the main screen lights up red while the app transmits. Tap it to stop.

Turn off sounds and notifications on the phone, or they go on the air too.

## The main screen

From top to bottom:

- **Mode** (tap to change), the audio frequency, files, logbook, settings.
- **Waterfall**: tap a signal to tune to it. It shows 0 to 2700 Hz, or 5 kHz in APT. The buttons in its
  corner zoom in 2, 4 and 8 times around the tuned frequency, or out to 5, 10 and 20 kHz;
  two fingers zoom and move it. The modes only work below 4 kHz (APT up to 4.5 kHz). It
  also shows your own signal while you send. The spectrum is above it: the
  strength in dB above the noise.
- **Level** and **Quality**. Reduce the volume of the radio if the level is at
  the right end.
- **Auto**, **SQL** (squelch: hides text when there is no signal), and **REV**
  when Reverse is on.
- **SNR** in 2500 Hz bandwidth and messages from the modem.
- Received text, with received pictures at the place where they arrived. Tap a
  picture to open it. **Clear** empties the screen; saved pictures stay.
- The other station's callsign and other details, macros, and the text to send.

### Appearance

**Settings > Appearance > Look** changes the whole app:

- **Standard**, the default: Material Design, light or dark as set in Android.
- **Field radio**: metal panels, amber displays and segment meters.
- **Terminal**: thin frames and fixed-width letters.
- **Glass**: translucent panels on a dark gradient.

**Waterfall colors** offers the color maps of SDR++, each with its author, besides
the one of SignalQuest. The default is Classic by Youssef Touil. A change also recolors what is already on the screen.

## Choosing a mode

The mode menu has four parts: **Text**, **Images**, **Mixed** (text and pictures)
and **Other** (measuring). [modes.md](modes.md) describes them.

The speed, shift and characters of **RTTY custom** are under **RTTY** in this menu.

SignalQuest sends an RSID before most modes, but never before CW. Programs such as fldigi use it to
switch to your mode and frequency by themselves. SignalQuest also reacts to an
RSID it hears. Both can be turned off in Settings.

### Auto

With **Auto** on, the app waits until it recognizes a signal, changes to its mode
and turns Auto off, so that you can answer. Tap **Auto** again to wait for another
signal. While the app receives in the background, Auto stays on and waits again
when the signal is gone. Text modes are recognized by their RSID, so
stations that do not send one are missed. SSTV, KG-STV and APT are recognized by
their own signals. With Auto off, the app listens only in the chosen mode.

### Receiving in the background

Turn on **Settings > Receive in the background**. A notification shows that the
app is listening and has a **Stop** button. Pictures are saved and announced
silently. This uses the microphone and more battery all the time. Some phones
stop background apps to save battery; allow it in the battery settings.

## Sending text

Type in the box and press **Send**, or tap a macro. **Stop** ends the
transmission.

Change macros in **Settings > Macros**. These tags are replaced when sending:

| Tag | Becomes |
| --- | --- |
| `<MYCALL>` `<MYOP>` `<MYNAME>` | Your callsign, operator callsign, name |
| `<MYRIG>` `<TX_PWR>` `<MYANT>` | Your radio, power, antenna |
| `<MYQTH>` `<MYLOC>` | Your place, your locator |
| `<MYSTATE>` `<MYCOUNTRY>` `<MYCOUNTY>` | More about your place |
| `<CALL>` `<NAME>` `<QTH>` `<LOC>` | The other station |
| `<RST>` `<MYRST>` | The report you send, the report you got |
| `<MODE>` `<FREQ>` `<ZDT>` | Mode, radio frequency, UTC date and time |
| `<WX>` | The weather at your place |

**Settings > Send QTH as** chooses whether macros send the place, such as
`15km SE from Nis`, the locator, or both.

### CW speed

Buttons on the main screen change the speed from 5 to 60 WPM. With **Match** on,
the app measures the speed of the received station and sends at the same speed.

### The beginning of a CW transmission

The app needs a few characters to learn the pitch and speed of a station, so the
first ones are often wrong. It keeps the last 10 seconds of sound in memory. When it
has learned them, it decodes that sound again and corrects the text on the screen.

### CW filter

The receive filter fits the speed: 40 Hz up to 27 WPM, then 1.5 Hz for each WPM.
Because that is narrow, **Settings > AFC** also looks for the signal near the
frequency you tapped: up to 50 Hz away in the whole waterfall, and less when it is
zoomed (12 Hz at 4×). Zoom in to pick one of two stations close together.

## Pictures

Choose an SSTV, KG-STV or APT mode. The screen has an **RX** and a **TX** side. The picture
quality of KG-STV is below its modes in the mode menu.

The receiver recognizes the format of a picture, and the chosen mode changes to it, so that
you answer in the same one.

The callsign that many SSTV programs send after the picture (FSKID) is always decoded:
it stands below the received picture and becomes **Their callsign**, unless you typed
another one.

The app also receives while you prepare a picture on the TX side, except while it
transmits itself. A picture that arrives then grows in the upper left corner; tap it to
change to the RX side. Yours is kept.

Below the SSTV modes in the mode menu you choose how pictures are received, as in
MMSSTV. A change applies from the next picture on.

| Detector | Use |
| --- | --- |
| Hilbert transform | The most exact one for good signals; the default |
| PLL | Between the other two in noise |
| Zero crossing | The least noise in weak signals |

**Differentiator** makes edges sharper, but also strengthens noise.

1. On the TX side take a photo, choose one from the gallery, or use a plain
   background.
2. **Edit** changes the photo and puts
   text on the picture: your callsign, the other callsign, the report, your QTH
   or any text of your own. Drag texts to move them.
3. The buttons below the picture are layouts, which put a set of texts on it at
   once: **CQ** calls everyone and needs neither a photo nor the other callsign,
   **Report** and **73** are for the station you answer. **Layouts** saves your own
   set or deletes one.
4. To answer a picture you received, open it and tap the reply arrow: it goes small into
   a corner of the picture you send, and its sender's callsign is filled in.
   **Received picture** in the editor does the same. Tap the small picture to
   choose another corner or size, or drag it.
5. **Send**. On a phone the picture opens in its own window, where a line shows the
   progress. The arrow at the top makes it small: a bar at the bottom shows the progress
   while you use the other tabs, and a tap on it leads back. Leaving the app stops
   sending.

If there is noise above a picture that is arriving, tap the brush in its corner (**Clear**
in WEFAX). What is on the screen disappears, and the rest of the picture still arrives.

### Fitting the photo

| Button in the editor | The photo |
| --- | --- |
| **Fill** | Fills the picture; what is too much is cut off |
| **Fit** | Is shown whole, with the background beside it |
| **Stretch** | Is shown whole, in the shape of the picture |

From there, move it with one finger and resize it with two, or with the sliders **Size**
and **Width**. It may also be smaller than the picture or partly outside. It snaps to the
centre and the edges.

### APT

The NOAA satellites that sent APT are switched off, but the mode still works between
stations and with recordings.

- **NOAA APT** is what the satellites sent. The picture is sent twice, side by side, in
  black and white.
- **APT colour** sends the brightness first and the colour in the second half. Other
  programs show it in black and white.
- **APT wide** is black and white with twice the width: the left half of the picture is
  sent first, then the right half.
- SignalQuest sends a striped strip for 8 seconds before the picture and for 4 seconds
  after it. It tells the receiver the kind of picture, how wide it is and where it
  begins and ends. You do not see it. Who missed the beginning learns it from the end.
- **Regular** and **Colour** on a received picture change how it is shown, also while it
  arrives and later in the Pictures tab. Use them if a picture without that strip was
  recognized wrongly. Regular shows both channels of a colour picture side by side.
- The picture has the shape of your photo and can be of any height. Each line takes half a
  second. **Width** makes the picture narrower and so also shorter; the time is shown
  beside it.
- **Modulation**, below the modes: **Standard (AM)** is what the satellites sent, up to
  4.5 kHz, for FM or a cable. **SSB (for HF)** fits into the filter of an SSB radio; set
  the radio to USB. Both are received without choosing.
- The picture grows from the top while it arrives.
- From loudspeaker to microphone, put the devices close together. Echoes of a room blur
  APT much more than SSTV. Tablets play on one side only, because the sounds of both
  sides cancel each other at some places.

### On a tablet

On a tablet in landscape the picture fills the right side, and the waterfall and the
commands are on the left. Text modes are arranged in the same way: the received text and
the box for typing are on the right.

Received and sent pictures are saved in the app (the **Pictures** tab at the bottom) and in the phone's
gallery, in `Pictures/SignalQuest`. Deleting one in the app keeps the copy in the
gallery.

## Controlling the radio

SignalQuest can show and change the frequency and mode of your radio, and switch
it to transmit, through **rigctld** of [Hamlib](https://hamlib.github.io).

1. Connect the radio to a computer, such as a Raspberry Pi, and start rigctld
   there, for example `rigctld -m 3073 -r /dev/ttyUSB0 -s 19200` (Icom IC-7300;
   `rigctl -l` lists the numbers of all radios).
2. The phone must be in the same network. Turn on **Settings > Radio > Control the
   radio** and enter the address of the computer. The port is usually 4532.
3. The frequency appears under the waterfall. Tap it to change it. New contacts
   in the logbook get this frequency.

While rigctld is not connected, the phone plays the sound without waiting for the
radio. Otherwise the radio transmits before the sound starts and receives again after it ends. If
the connection breaks, sending stops, but the radio cannot be told to: set the
time-out timer in the radio. SignalQuest ends the transmission when it is
connected again. Turn off **Switch to transmit** if you use VOX.

rigctld carries no sound; that still goes through a cable. It also has no
password, so never make its port reachable from the internet.

## Radiograms

A radiogram is text with pictures in between, as sent by Shortwave Radiogram.
Choose MFSK-16, 32, 64 or 128 and open **Radiogram**. Add texts and pictures in
the order you want and send. The page shows how long it will take; small pictures
save a lot of time.

## Saved text

The **Text** tab at the bottom keeps texts, with their pictures:

| List | What it contains |
| --- | --- |
| Contacts | The text since the contact before, saved when you log a contact |
| Received | Radiograms sent by SignalQuest, saved by themselves |
| Sent | The radiograms you sent |

**Save** above the received text keeps everything on the screen, for example a broadcast
of Shortwave Radiogram: under Contacts if you sent something in it, otherwise under
Received. An open text can be shared or deleted.

## Files

**Files** (paper clip) sends a file of up to 64 KB as text with error correction.
The page shows the time for the chosen mode. The other station needs SignalQuest,
in the same mode. Turn off its squelch if the signal is weak. More redundancy
restores more lost lines but takes longer. If a part is missing at the end, the
receiver taps **Ask for missing parts**, and the sender sees a button that sends
only those. Both must be in the same mode, which the app takes care of.

**Photos** of any size and any format that the phone can open are made into JPEG
files of 8 to 64 KB. A **progressive** file shows the whole photo early and
becomes sharper while the rest arrives; the other kind appears from top to bottom.

While a file arrives, the page shows its name, the callsign of the sender and how
many lines have come. **Base64** is the text as it is received; **Preview** shows
the beginning of a text or picture before the rest is there. The type is judged
by the end of the file name.

**Which mode?** From the speaker of a phone to a microphone in the same room,
these passed a test: BPSK-500 (the fastest, about 52 characters/s), 8PSK-250F,
PSK-500R, MFSK-128, MFSK-64 and MT63-2000L. 8PSK-1000, 8PSK-500, 8PSK-250 and
PSK-1000R did not, although the signal was strong: the echo of the room destroys
them. Use a cable or a clean radio link for those.

**Stop** ends every transmission within about a second.

Do not open files from people you do not trust, as with any download.

Check the rules in your country: amateur stations usually may not send encrypted
or coded messages that hide their meaning. The format is
[documented](file-transfer.md), and it is not encryption.

## Position, satellites and map

**Settings > Find my location** gives the position from the mobile network first,
then from satellites when they are received. **Use** fills in your locator and the
nearest town, and your country, state and county. These come from the nearest of
235,000 places stored in the app, so they work without internet, but check them
near a border. **QTH from locator** does the same for a locator of 6 characters.
The **Sky** page shows satellites and turns with the phone; the
**Signals** page shows their strength. The filter chooses the systems.

The map, on the main screen and in the logbook, draws the line to the other
station on a globe or a flat map with distance and bearing for the short and the
long path. It needs the other station's locator.

## Logbook

**Log this contact** takes over the callsign, reports, mode, frequency and time.
**Export ADIF** in the logbook writes a file for other logging programs.

## Weather

`<WX>` needs a free API key from [OpenWeather](https://openweathermap.org),
entered in **Settings > Weather**, and an internet connection. A report is used for
10 minutes before the app asks again.

### Thunderstorm warning

**Settings > Weather > Thunderstorm warning** checks every 10 minutes while the
app runs, and about every 15 minutes when it is closed:

| Source | Possible | Warning |
| --- | --- | --- |
| Current weather at 24 points, 25, 50 and 75 km around your locator | 50 or 75 km away | 25 km away or less, or coming closer |
| Hourly forecast at your place | Within 12 hours | Within an hour |
| Official warnings about thunderstorms | Any | Orange or red, in force |

It shows a bar on the main screen and a notification. The notification makes a
sound only while the app is not in use, because a sound could key a transmitter
that uses VOX.

**Do not rely on it alone.** The data is not a lightning detector: it is about 10
minutes old, small storms between the points can be missed, and Android may delay
the checks to save the battery. Watch the sky and disconnect the antennas early.

- The forecast and official warnings need the "One Call API 3.0" subscription of
  OpenWeather. The app uses about 150 calls of it a day; look up the free amount
  and set a limit in your account. Without it only the points are checked.
- On some phones the app must be allowed to start by itself and to use the
  battery without limits.
- The place is your locator in the settings, not the position of the phone.

## Updates

At each start the app asks GitHub for the newest version, and shows a bar if there is
one. **Open** leads to its page with the changes and the APK. Turn this off with
**Settings > Check for updates**.

## When nothing is decoded

- Is the signal in the waterfall, and is the frequency line on it?
- Is the mode right? Try **Auto**, or compare the width with
  [other modes](modes.md).
- Is **REV** shown? Turn it off, unless the radio is on the other sideband.
- Turn **SQL** off for weak signals.
- Through the air, echoes in the room disturb some frequencies. Move the phone
  closer, change the frequency, or use a cable.
