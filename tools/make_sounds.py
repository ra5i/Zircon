#!/usr/bin/env python3
"""Render Zircon's interface sounds to app/Resources/Sounds (16-bit mono WAV, 44.1 kHz).

Every sound is built the same way so they read as one family: a short filtered-noise transient for the
"touch", a tonal body with fast-decaying upper partials (a soft mallet on wood), and a faint room made
of a few early reflections, so nothing sounds like a bare sine beep. Bodies sit in the 0.5-2 kHz range,
which phone speakers reproduce well. Plain Python, no dependencies; the output is byte-identical per run.

    python3 tools/make_sounds.py
"""
import math
import struct
import wave
from pathlib import Path

RATE = 44_100
OUT = Path(__file__).resolve().parent.parent / "app" / "Resources" / "Sounds"


# ---- building blocks ------------------------------------------------------------------------------
class Noise:
    """Deterministic white noise (LCG), so every render is identical."""
    def __init__(self, seed: int):
        self.s = seed & 0xFFFFFFFF

    def __call__(self) -> float:
        self.s = (1664525 * self.s + 1013904223) & 0xFFFFFFFF
        return self.s / 0x7FFFFFFF - 1.0


def biquad(x: list[float], kind: str, freq: float, q: float) -> list[float]:
    """RBJ cookbook band-pass (constant peak) or low-pass."""
    w = 2 * math.pi * freq / RATE
    a = math.sin(w) / (2 * q)
    c = math.cos(w)
    if kind == "band":
        b0, b1, b2 = a, 0.0, -a
    else:
        b0, b1, b2 = (1 - c) / 2, 1 - c, (1 - c) / 2
    a0, a1, a2 = 1 + a, -2 * c, 1 - a
    y, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    for v in x:
        out = (b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0
        x2, x1, y2, y1 = x1, v, y1, out
        y.append(out)
    return y


def env(t: float, attack: float, decay: float) -> float:
    """Linear attack, exponential decay (decay = time constant in seconds)."""
    if t < attack:
        return t / attack
    return math.exp(-(t - attack) / decay)


def blank(seconds: float) -> list[float]:
    return [0.0] * int(seconds * RATE)


def add(dst: list[float], src: list[float], at: float = 0.0, gain: float = 1.0) -> None:
    start = int(at * RATE)
    for i, v in enumerate(src):
        if start + i < len(dst):
            dst[start + i] += v * gain


def transient(seed: int, center: float, length: float = 0.006, q: float = 1.1) -> list[float]:
    """The 'touch': a few milliseconds of band-passed noise."""
    n = Noise(seed)
    raw = [n() * math.exp(-(i / RATE) / (length / 4)) for i in range(int(length * RATE))]
    return biquad(raw, "band", center, q)


def mallet(freq: float, length: float, decay: float, partials=((1, 1.0, 1.0), (3.93, 0.22, 0.12)),
           drop: float = 1.0) -> list[float]:
    """Tonal body: (ratio, gain, decay scale) partials; `drop` bends the pitch down slightly at the start."""
    out = []
    phases = [0.0] * len(partials)
    for i in range(int(length * RATE)):
        t = i / RATE
        bend = 1 + (drop - 1) * math.exp(-t / 0.02)
        v = 0.0
        for k, (ratio, g, dscale) in enumerate(partials):
            phases[k] += 2 * math.pi * freq * ratio * bend / RATE
            v += g * math.sin(phases[k]) * env(t, 0.0015, decay * dscale)
        out.append(v)
    return out


def room(x: list[float]) -> list[float]:
    """A small, soft room: a few low-passed early reflections."""
    wet = blank(len(x) / RATE)
    for delay, g in ((0.019, 0.16), (0.031, 0.11), (0.047, 0.08), (0.068, 0.05)):
        add(wet, x, delay, g)
    wet = biquad(wet, "low", 3200, 0.7)
    return [a + b for a, b in zip(x, wet)]


def finish(x: list[float], peak: float) -> list[float]:
    # Short fade at the end so nothing clicks off, then normalise to the target peak.
    fade = int(0.01 * RATE)
    for i in range(fade):
        x[-1 - i] *= i / fade
    top = max(abs(v) for v in x) or 1.0
    return [v / top * peak for v in x]


def write(name: str, x: list[float]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v)) * 32767)) for v in x))


# ---- the sounds ----------------------------------------------------------------------------------
def tick(variant: int) -> list[float]:
    """A step finished: a small wooden tock, 90 ms. Four variants with slightly different pitch, so a
    run of steps doesn't sound like one sample on repeat."""
    p = (1.0, 1.045, 0.965, 1.08)[variant]
    x = blank(0.09)
    add(x, transient(11 + variant, 4300 * p), 0, 0.55)
    add(x, mallet(1180 * p, 0.09, 0.016, ((1, 1.0, 1.0), (2.76, 0.3, 0.45)), drop=1.06))
    return finish(room(x), 0.30)


def ready() -> list[float]:
    """The copy is ready: three rising mallet notes (E5, B5, E6), the last one left to ring."""
    x = blank(1.0)
    for n, (freq, at, decay) in enumerate(((659.25, 0.0, 0.16), (987.77, 0.075, 0.17), (1318.5, 0.15, 0.34))):
        add(x, transient(31 + n, 2600, 0.004), at, 0.18)
        add(x, mallet(freq, 0.85 - at, decay), at, 0.8 if n < 2 else 1.0)
    return finish(room(x), 0.50)


def failed() -> list[float]:
    """A run failed: two soft falling notes (D5 to A4), rounded off, never a buzzer."""
    x = blank(0.55)
    for n, (freq, at, decay) in enumerate(((587.33, 0.0, 0.09), (440.0, 0.11, 0.18))):
        add(x, transient(41 + n, 1800, 0.004), at, 0.12)
        add(x, mallet(freq, 0.45, decay, ((1, 1.0, 1.0), (2.0, 0.12, 0.6))), at)
    return finish(room(biquad(x, "low", 2400, 0.7)), 0.38)


def removed() -> list[float]:
    """Something was deleted: a short downward swoop with a puff of air, 160 ms."""
    x = blank(0.16)
    phase, n = 0.0, Noise(51)
    tone, air = [], []
    for i in range(len(x)):
        t = i / RATE
        freq = 300 + 700 * math.exp(-t / 0.04)
        phase += 2 * math.pi * freq / RATE
        tone.append(math.sin(phase) * env(t, 0.002, 0.035))
        air.append(n() * env(t, 0.004, 0.03))
    add(x, tone)
    add(x, biquad(air, "low", 1400, 0.7), 0, 0.35)
    return finish(room(x), 0.32)


def main() -> None:
    for v in range(4):
        write(f"tick-{v + 1}", tick(v))
    write("ready", ready())
    write("failed", failed())
    write("removed", removed())
    for f in sorted(OUT.glob("*.wav")):
        print(f"{f.relative_to(OUT.parent.parent.parent)}  {f.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
