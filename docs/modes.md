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

## Recognition in Auto

These have no RSID, or none that fldigi knows, so Auto does not recognize them:
CW, RTTY-75N, RTTY-100, QPSK-500, Olivia 64-500 and 64-1K, MFSK-4, FSQ, SCAMP,
NAVTEX, SITOR-B and WEFAX. Choose them by hand. fldigi can announce CW with an RSID, which
Auto follows, but SignalQuest never sends one before CW.

## Weak signals

Olivia, Contestia, MFSK and MT63 decode signals that are hard to hear; PSK and
RTTY need a clear one. Slower modes with more tones reach further. SNR values in
the app are for a noise bandwidth of 2500 Hz, as in other amateur programs.
