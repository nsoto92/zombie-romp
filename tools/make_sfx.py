#!/usr/bin/env python3
"""Generates the sounds in assets/audio/. Standard library only.

    python3 tools/make_sfx.py

Original work, so there is no licence to track. Output is deterministic: running
it again without editing it leaves the files byte-identical.
"""
import array
import math
import random
import sys
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / "assets" / "audio"


def swing():
    """Band-limited noise sweeping up then down: air moving, no pitch."""
    rng = random.Random(1)
    n = int(RATE * 0.24)
    low = band = 0.0
    out = []
    for i in range(n):
        t = i / n
        shape = math.sin(math.pi * t) ** 2
        cutoff = 500 + 2300 * shape
        f = 2 * math.sin(math.pi * cutoff / RATE)
        high = rng.uniform(-1, 1) - low - 0.7 * band
        band += f * high
        low += f * band
        out.append(band * shape)
    return out


def bonk():
    """A hollow wooden knock: inharmonic partials, a click, and a pitch drop."""
    rng = random.Random(2)
    n = int(RATE * 0.26)
    phase = 0.0
    out = []
    for i in range(n):
        s = i / RATE
        phase += 2 * math.pi * (300 + 260 * math.exp(-s * 45)) / RATE
        body = math.sin(phase) * math.exp(-s * 17)
        ring = 0.4 * math.sin(phase * 2.76) * math.exp(-s * 34)
        click = 0.5 * rng.uniform(-1, 1) * math.exp(-s * 420)
        out.append(body + ring + click)
    return out


def hurt():
    """A soft falling "oof". Low and rounded, so it reads as ouch, not alarm."""
    n = int(RATE * 0.34)
    phase = 0.0
    out = []
    for i in range(n):
        t = i / n
        phase += 2 * math.pi * (330 - 190 * t ** 0.7) / RATE
        tone = math.sin(phase) + 0.35 * math.sin(2 * phase) + 0.12 * math.sin(3 * phase)
        out.append(tone * min(1.0, t / 0.03) * (1 - t) ** 1.6)
    return out


def bells(notes, length):
    """Soft bell notes, each (start seconds, frequency), left to ring together."""
    out = [0.0] * int(RATE * length)
    for start, freq in notes:
        first = int(RATE * start)
        for i in range(first, len(out)):
            s = (i - first) / RATE
            w = 2 * math.pi * freq * s
            out[i] += min(1.0, s / 0.004) * (
                math.sin(w) * math.exp(-s * 6)
                + 0.35 * math.sin(2 * w) * math.exp(-s * 9)
                + 0.15 * math.sin(3.01 * w) * math.exp(-s * 16))
    return out


C5, E5, G5, C6, E6 = 523.25, 659.26, 783.99, 1046.5, 1318.5


def star():
    """Two quick rising notes: found one."""
    return bells([(0.0, G5), (0.09, C6)], 0.7)


def fanfare():
    """A climb to a held chord: found them all."""
    return bells([(0.0, C5), (0.13, E5), (0.26, G5), (0.39, C6),
                  (0.62, C5), (0.62, G5), (0.62, C6), (0.62, E6)], 1.9)


def write(name, samples, peak=0.85):
    top = max(abs(s) for s in samples)
    fade = int(RATE * 0.004)  # never end on a step, which is an audible click
    count = len(samples)
    pcm = array.array("h", (
        int(32767 * peak * s / top * min(1.0, (count - 1 - i) / fade))
        for i, s in enumerate(samples)))
    if sys.byteorder == "big":
        pcm.byteswap()
    with wave.open(str(OUT / f"{name}.wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm.tobytes())
    print(f"{name}.wav  {count / RATE:.2f}s")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for make in (swing, bonk, hurt, star, fanfare):
        write(make.__name__, make())
