# Modes

## Overview

| Family | Receive | Send | Pictures | Good for |
| --- | --- | --- | --- | --- |
| CW | yes | yes | | Morse, 5 to 60 WPM |
| BPSK, QPSK, 8PSK, PSK-R, multi-carrier PSK | yes | yes | | Narrow contacts (31) to fast data |
| RTTY | yes | yes | | Contests; free speed, shift and bits in "RTTY custom" |
| Olivia, Contestia | yes | yes | | Very weak or disturbed signals; slow |
| MFSK | yes | yes | receive all, send in 16/32/64/128 | Radiograms, bulletins |
| THOR | yes | yes | receive | Disturbed bands |
| DominoEX | yes | yes | | Drifting radios |
| MT63 | yes | yes | | Wide and very robust |
| Throb, ThrobX | yes | yes | | Very slow and weak |
| Hellschreiber | yes | yes | | Text drawn as an image |
| FSQ, IFKP | yes | yes | receive | Local nets |
| SCAMP | yes | yes | | Simple weak-signal text |
| SSTV | yes | yes | yes | Analog colour pictures |
| KG-STV | yes | yes | yes | Digital pictures and text |
| NOAA APT, APT colour, APT wide | yes | yes | yes | Pictures of any height, over FM or SSB |
| WEFAX | yes | no | receive | Weather charts |
| NAVTEX, SITOR-B | yes | no | | Maritime messages |
| WWV, Freq Analysis, Frequency Measurement Test, SSB, NULL | yes | no | | Measuring and watching |

"Pictures: receive" means that a picture from fldigi is shown, but this app
cannot send one in that mode yet.

## SSTV formats

B/W 8 and 12; Robot 24, 36, 72; AVT 90; Scottie 1, 2, DX; Martin 1, 2;
SC2 60, 120, 180; PD50 to PD290; P3, P5, P7; MP73 to MP175; MR73 to MR175;
ML180 to ML320; and the narrow MP73-N to MP140-N and MC110-N to MC180-N.

The receiver recognizes the format from the start signal, whichever is chosen.

## KG-STV

MSK and 4L-FSK, each with or without error correction (FEC). Requests to repeat
missing blocks and Japanese text are not supported.

## APT

The signal of the NOAA satellites: a 2400 Hz tone whose strength is the brightness, 4160
values in a second, two lines in a second. Each line has two channels of 909 pixels, with
synchronization, space and calibration values around them.

"APT colour" is an addition of SignalQuest. Channel A is the picture in black and white.
Channel B holds the colour differences Cb (left half) and Cr (right half), and its space
is grey, which marks the picture as colour. The colour of
[apt-encoder](https://github.com/tom2238/apt-encoder), which gave the idea, is another one:
there both channels together are a position in a table of colours, so noise changes a
colour completely. SignalQuest does not decode it as colour.

"APT wide" is another addition, for black and white: the left half of the picture is in
channel A and the right half in channel B, which makes 1818 pixels in a line.

SignalQuest puts a preamble into the 16 lines before the picture. Both channels carry the
same strip of 64 blocks, 14 values each. Two blocks are one bit: striped and black for 1,
black and striped for 0. The stripes are 3 values wide, a tone of 693 Hz, so they arrive
even where the carrier does not. First bit first:

| Bits | Contents |
| --- | --- |
| 4 | 1011 |
| 2 | 0 black and white, 1 colour, 2 wide |
| 2 | width of the picture in quarters of the full one, less 1; it is in the middle |
| 4 | how many lines of the preamble follow |
| 12 | rows of the picture, 0 if it has more than 4095 |
| 8 | CRC of the 20 bits before: polynomial 0x2F, start 0xFF |

One line is enough. The receiver then knows the kind of picture, and where it begins and
ends.

The 8 lines after the picture carry the same strip as a postamble. It begins with 0100
instead of 1011, and the 4 bits tell how many of its lines follow. A receiver that was
turned on late learns from it what it has received, and shows the picture that way.

Without either, the receiver looks at the space of channel B, and cannot tell a wide
picture from a regular one, which look the same on the screen.

The two kinds of modulation:

| | Standard (AM) | SSB (for HF) |
| --- | --- | --- |
| Carrier | 2400 Hz | 2300 Hz |
| Sent | both sidebands, 320 to 4480 Hz | the lower sideband and the carrier, 220 to 2600 Hz |
| For | FM, cable | SSB radios with a filter of 300 to 2700 Hz |

Both sidebands have the same content, so the picture stays as wide and as sharp. The
receiver follows the carrier, also when a radio is up to 100 Hz off, and uses the upper
sideband if it is there. So it also receives a standard signal that went through an SSB
radio. With one sideband noise is about 3 dB stronger. Programs that only measure the
strength of the tone show the SSB kind less sharp.

## Recognition in Auto

These have no RSID, or none that fldigi knows, so Auto does not recognize them:
CW, RTTY-75N, RTTY-100, QPSK-500, Olivia 64-500 and 64-1K, MFSK-4, FSQ, SCAMP,
NAVTEX, SITOR-B and WEFAX. Choose them by hand. fldigi can announce CW with an RSID, which
Auto follows, but SignalQuest never sends one before CW.

## Weak signals

Olivia, Contestia, MFSK and MT63 decode signals that are hard to hear; PSK and
RTTY need a clear one. Slower modes with more tones reach further. SNR values in
the app are for a noise bandwidth of 2500 Hz, as in other amateur programs.
