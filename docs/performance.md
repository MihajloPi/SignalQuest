# Performance

How much work receiving is, with and without [VOLK](https://www.libvolk.org),
measured on 25 December 2026.

- **Device:** Redmi phone with Snapdragon 7s Gen 2 (SM7435), one fast core
- **Program:** `rx_bench` with 20 s of a recorded signal, a little noise, and RSID
  on; median of three rounds in which the four versions took turns
- **Processor time** in ms per second of signal: 10 ms is 1 % of one core
- **Memory:** the most that the test program used, in MB

| Version | VOLK | Faster RSID search, empty log |
| --- | --- | --- |
| Before (1.0.1) | no | no |
| VOLK | yes | no |
| Fixes | no | yes |
| Both | yes | yes |

| Mode | Before, ms | VOLK, ms | Fixes, ms | Both, ms | Before, MB | VOLK, MB | Fixes, MB | Both, MB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| CW | 17.0 | 16.2 | 8.0 | 7.9 | 320 | 320 | 14 | 14 |
| DominoEX 11 | 25.4 | 25.0 | 17.4 | 17.3 | 340 | 341 | 34 | 35 |
| Feld Hell | 17.6 | 16.8 | 8.8 | 8.6 | 313 | 314 | 7 | 7 |
| MFSK-32 | 20.8 | 18.2 | 11.6 | 10.2 | 313 | 314 | 7 | 8 |
| MFSK-128L | 21.9 | 19.8 | 13.7 | 12.2 | 314 | 314 | 7 | 8 |
| WEFAX-576 | 18.3 | 17.3 | 10.6 | 9.6 | 319 | 319 | 13 | 13 |
| NAVTEX | 17.4 | 17.2 | 9.6 | 9.6 | 313 | 314 | 7 | 8 |
| MT63-1000L | 17.3 | 16.8 | 8.6 | 8.8 | 313 | 314 | 7 | 8 |
| BPSK-31 | 16.2 | 15.5 | 7.9 | 7.8 | 326 | 327 | 20 | 20 |
| BPSK-500 | 19.3 | 17.5 | 10.8 | 9.5 | 326 | 326 | 20 | 20 |
| 8PSK-1000 | 22.5 | 19.9 | 14.7 | 12.0 | 330 | 331 | 24 | 25 |
| Olivia 8-1K | 24.2 | 23.8 | 15.6 | 15.7 | 313 | 314 | 7 | 8 |
| RTTY-45 | 18.2 | 17.5 | 9.8 | 9.9 | 317 | 317 | 10 | 11 |
| SCAMP FSK | 16.1 | 15.6 | 7.8 | 7.8 | 313 | 314 | 7 | 7 |
| THOR 22 | 25.4 | 25.1 | 17.6 | 17.2 | 327 | 328 | 21 | 22 |
| Throb 2 | 17.1 | 16.2 | 8.8 | 8.4 | 314 | 314 | 8 | 8 |
| PSK-125R | 16.8 | 15.9 | 8.5 | 8.0 | 326 | 327 | 20 | 21 |
| FSQ-4.5 | 18.1 | 18.1 | 10.4 | 10.3 | 314 | 315 | 8 | 8 |
| IFKP-1 | 22.3 | 20.9 | 14.6 | 12.9 | 315 | 315 | 8 | 9 |
| KG-STV MSK | 18.7 | 18.4 | 10.8 | 10.8 | 317 | 318 | 11 | 11 |
| SSTV Robot 36 | 18.6 | 18.4 | 10.6 | 10.7 | 323 | 323 | 17 | 17 |
| **Mean** | **19.5** | **18.6** | **11.2** | **10.7** | **319** | **320** | **13** | **14** |

## What it means

- **VOLK alone** saves 5 % on average and 9 to 13 % in the modes with long
  filters, such as MFSK, BPSK-500 and 8PSK. It needs 0.5 to 1 MB more memory. The filter
  sums themselves are 2.1 times (16 taps) to 3.6 times (512 taps) as fast on the
  phone, but they are a small part of the work.
- **The fixes** save 42 %. fldigi's log reserved room for 100,000 contacts when the
  program started, although the app keeps its own log. The RSID search compared
  every code with every frequency one after the other; now the compiler compares
  many frequencies with one instruction.
- **The results are the same.** Of 21 modes, 20 receive exactly the same data with
  VOLK. DominoEX differs by rounding in the first characters: at 160 noise levels
  both versions received every phrase, and VOLK a few characters more.

## Fine tuning in CW

Since 1.0.3 the CW receiver looks for the signal near the tapped frequency
(`cw_afc.h`). With the same phone and program, 60 s of signal and the median of
three rounds in turns:

| CW | 1.0.2 | With fine tuning |
| --- | ---: | ---: |
| Processor time, ms per second of signal | 6.7 | 7.4 |
| Memory, MB | 16 | 18 |

It received the same characters. The numbers are not those of the table above,
which was measured with 20 s of signal.

## Decoding the beginning again in CW

The app keeps the last 10 s of sound and decodes them again when it has learned the
speed of a station (`cw_memory.h`). The same phone, 60 s of Morse code at 28 WPM,
measured on 26 December 2026, median of three rounds in turns:

| CW | 1.0.4 | With the memory |
| --- | ---: | ---: |
| Processor time, ms per second of signal | 7.4 | 7.5 |
| Memory, MB | 18 | 19 |

1.0.4 lost the first letters ("NST DE" instead of "CQ TEST DE").

## The whole app

The app on the same phone, screen on, receiving MFSK-32 from the microphone. The
versions took turns, in three rounds for the first step and two for the second.
Here 100 % is one core, and Android chose the cores and their speed.

| | 1.0.1 | VOLK and fixes | Less drawing |
| --- | ---: | ---: | ---: |
| Processor, whole app | 95 % | 92 % | 56 % |
| of that, interface thread | 46 % | 46 % | 23 % |
| Memory of the native code (native heap) | 332 MB | 26 MB | 25 MB |
| Memory of the app (PSS) | 463 MB | 153 MB | 147 MB |

"Less drawing" means:

- The level, the quality, the SNR and the frequency change about 16 times a second.
  They now redraw only themselves (`Controller.live`), and received text only the
  text (`Controller.logChanged`). Before, each change built the whole screen again.
- The waterfall is kept in strips (`waterfall_image.dart`). A new row loads up to
  about 20 rows instead of all 160.
- A new row and the new level appear in the same picture of the screen, not in two.

Reception with the screen off was not measured.

## The display and APT

Milliseconds of one fast core for each second of sound:

| | Redmi Note 13 Pro 5G | Xiaomi Pad 6 |
| --- | --- | --- |
| Spectrum of 48,000 points, 15.6 times a second | 4.0 | 2.8 |
| APT, receiving a picture | 3.6 | 2.7 |
| APT, searching for one | 19.2 | 16.5 |

## Where VOLK is used

- The filter of fldigi's modems (`C_FIR_filter`): `volk_64f_x2_dot_prod_64f`
- The window of the waterfall: `volk_64f_x2_multiply_64f`
- Finding the CW signal (`cw_afc.h`): `volk_64f_x2_dot_prod_64f`
- The spectrum of the display (`dsp/sound_spectrum.h`), with PFFFT:
  `volk_32f_x2_multiply_32f`, `volk_32fc_magnitude_squared_32f`, `volk_32f_log2_32f` and
  `volk_32f_s32f_multiply_32f`
- APT (`apt/apt_demodulator.h`): `volk_32fc_s32fc_x2_rotator2_32fc`,
  `volk_32fc_x2_dot_prod_32fc` and `volk_32fc_32f_dot_prod_32fc`, and
  `volk_32f_x2_dot_prod_32f` for sending
- Choosing the better microphone (`dsp/channel_picker.h`):
  `volk_32fc_deinterleave_32f_x2` and `volk_32f_x2_dot_prod_32f`
- `engine/dsp/decimating_fir.h`, a filter for complex samples that keeps one of
  every few: `volk_32fc_32f_dot_prod_32fc`. No mode uses it yet.

fldigi calculates with 64-bit numbers, for which VOLK has few functions. The RSID
search compares small integers, for which it has none.

## Measuring again

    SAVE=in.f32 build/engine/loopback 62
    build/engine/rx_bench 62 in.f32 20

Set `RATE` for modes that do not use 8000 Hz; `loopback` prints the rate. The
checksum at the end tells whether two versions received the same.
