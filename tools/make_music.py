#!/usr/bin/env python3
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the background music of the videos in docs/video.

Everything is calculated: calm chords, a melody, a bass and a soft beat. There
are no recordings of others in it.

Typical usage:

  tools/make_music.py 52 music.wav
"""

import argparse
from collections.abc import Callable
import math
import random
import struct
import wave

_SAMPLE_RATE = 44100
_BEAT = 60 / 96  # seconds
_BAR = 4 * _BEAT

# Notes as MIDI numbers: A minor 7, F major 7, C major and G major.
_CHORDS = (
    (57, 60, 64, 67),
    (53, 57, 60, 64),
    (48, 55, 60, 64),
    (55, 59, 62, 67),
)

# Takes the time since the start of a note and its length in seconds, and its
# frequency in Hz. Returns the sample.
_Instrument = Callable[[float, float, float], float]


def _to_hz(note: int) -> float:
    return 440 * 2**((note - 69) / 12)


def _pad(time: float, length: float, hz: float) -> float:
    envelope = min(1, time / 0.9) * min(1, (length - time) / 0.9)
    phase = 2 * math.pi * hz * time
    return (math.sin(phase) + 0.35 * math.sin(2 * phase + .4) + 0.12 *
            math.sin(3 * phase) + 0.6 * math.sin(phase * 1.003)) * envelope


def _pluck(time: float, length: float, hz: float) -> float:
    del length  # It fades by itself.
    return ((math.sin(2 * math.pi * hz * time) +
             0.3 * math.sin(4 * math.pi * hz * time)) * math.exp(-time * 5) *
            min(1, time / 0.004))


def _bass(time: float, length: float, hz: float) -> float:
    del length  # It fades by itself.
    phase = 2 * math.pi * hz * time
    return (math.sin(phase + 0.5 * math.sin(phase)) * math.exp(-time * 2.2) *
            min(1, time / 0.006))


def _kick(time: float, length: float, hz: float) -> float:
    del length, hz  # A drum has its own.
    turns = 45 * time + 9 * (1 - math.exp(-time * 28))
    return math.sin(2 * math.pi * turns) * math.exp(-time * 9)


def _hat(time: float, length: float, hz: float) -> float:
    del length, hz  # A drum has its own.
    return random.uniform(-1, 1) * math.exp(-time * 60)


class Mixer:
    """Adds notes to a stereo recording.

    Attributes:
        length: Length of the recording in seconds.
    """

    def __init__(self, length: float):
        self.length = length
        self._left = [0.0] * int(length * _SAMPLE_RATE)
        self._right = [0.0] * len(self._left)

    def add(self,
            instrument: _Instrument,
            start: float,
            length: float,
            *,
            hz: float = 0,
            level: float,
            pan: float = 0) -> None:
        """Adds a note.

        Args:
            instrument: Calculates the samples.
            start: When it begins, in seconds.
            length: How long it is, in seconds.
            hz: Its frequency.
            level: How loud it is.
            pan: From -1, only on the left side, to 1, only on the right side.
        """
        first = int(start * _SAMPLE_RATE)
        count = min(int(length * _SAMPLE_RATE), len(self._left) - first)
        for i in range(count):
            value = instrument(i / _SAMPLE_RATE, length, hz)
            self._left[first + i] += value * level * (1 - pan)
            self._right[first + i] += value * level * (1 + pan)

    def save(self, path: str) -> None:
        """Writes a WAV file that fades in and out."""
        frames = bytearray()
        for i, samples in enumerate(zip(self._left, self._right)):
            time = i / _SAMPLE_RATE
            fade = min(1, time) * min(1, (self.length - time) / 3)
            frames += struct.pack(
                '<hh',
                *(int(math.tanh(x * 1.3 * fade) * 30000) for x in samples))
        with wave.open(path, 'wb') as file:
            file.setnchannels(2)
            file.setsampwidth(2)
            file.setframerate(_SAMPLE_RATE)
            file.writeframes(bytes(frames))


def _add_beat(mixer: Mixer, chord: tuple[int, ...], beat: int,
              start: float) -> None:
    """Adds the instruments that play in one beat of a bar.

    Args:
        mixer: Receives the notes.
        chord: The notes of this bar.
        beat: Number of the beat in the bar, from 0.
        start: When the beat begins, in seconds.
    """
    if _BEAT * 8 < start < mixer.length - 6:
        mixer.add(_kick, start, 0.35, level=0.20)
        mixer.add(_hat, start + _BEAT / 2, 0.08, level=0.025, pan=.3)
    if _BEAT * 4 < start < mixer.length - 4:
        mixer.add(_bass,
                  start if beat % 2 == 0 else start + _BEAT / 2,
                  0.9,
                  hz=_to_hz(chord[0] - 12),
                  level=0.10)
        for half, pan in enumerate((-.6, .6)):
            mixer.add(_pluck,
                      start + half * _BEAT / 2,
                      0.7,
                      hz=_to_hz(chord[(beat * 2 + half) % 4] + 12),
                      level=0.045,
                      pan=pan)


def compose(length: float) -> Mixer:
    """Returns the music with this length in seconds."""
    random.seed(7)
    mixer = Mixer(length)
    start = 0
    bar = 0
    while start < length:
        chord = _CHORDS[bar % len(_CHORDS)]
        for note, pan in zip(chord, (-.5, .5, -.25, .25)):
            mixer.add(_pad,
                      start,
                      _BAR + 0.8,
                      hz=_to_hz(note),
                      level=0.035,
                      pan=pan)
        for beat in range(4):
            _add_beat(mixer, chord, beat, start + beat * _BEAT)
        start += _BAR
        bar += 1
    return mixer


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('seconds', type=float, help='length of the music')
    parser.add_argument('output', help='WAV file to write')
    args = parser.parse_args()
    compose(args.seconds).save(args.output)


if __name__ == '__main__':
    main()
