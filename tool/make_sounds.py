"""Generates the app's soft UI sounds into assets/sfx/ (pure Python, no dependencies).
Quiet, short and warm: sine/bell tones with gentle fades, low volume."""
import math
import pathlib
import random
import struct
import wave

RATE = 22050
OUT = pathlib.Path(__file__).resolve().parent.parent / "assets" / "sfx"
OUT.mkdir(parents=True, exist_ok=True)


def write(name, samples, volume=0.5):
    peak = max(1e-9, max(abs(s) for s in samples))
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(s / peak * volume * 32767)) for s in samples))


def env(i, n, attack=0.005, curve=6.0):
    t = i / RATE
    a = min(1.0, t / attack) if attack > 0 else 1.0
    return a * math.exp(-curve * i / n)


def tone(freq_from, freq_to, dur, curve=6.0, partials=((1, 1.0),), attack=0.004):
    n = int(RATE * dur)
    out, phase = [], [0.0] * len(partials)
    for i in range(n):
        f = freq_from + (freq_to - freq_from) * (i / n)
        s = 0.0
        for j, (mult, amp) in enumerate(partials):
            phase[j] += 2 * math.pi * f * mult / RATE
            s += amp * math.sin(phase[j])
        out.append(s * env(i, n, attack, curve))
    return out


def pad(track, offset):
    return [0.0] * int(offset * RATE) + track


def add(*tracks):
    n = max(len(t) for t in tracks)
    return [sum(t[i] for t in tracks if i < len(t)) for i in range(n)]


def noise(dur, lp=0.85, curve=4.0, rise=False):
    random.seed(7)
    n = int(RATE * dur)
    out, y = [], 0.0
    for i in range(n):
        y = lp * y + (1 - lp) * random.uniform(-1, 1)
        e = math.sin(math.pi * i / n) if rise else env(i, n, 0.01, curve)
        out.append(y * e)
    return out


BELL = ((1, 1.0), (2.01, 0.35), (3.0, 0.12))

# soft camera tick
write("tick", tone(1500, 1100, 0.035, curve=9), volume=0.22)
# card recognised: a small warm pop
write("pop", tone(520, 880, 0.09, curve=7, partials=((1, 1.0), (2, 0.2))), volume=0.35)
# not recognised / wrong: gentle low bloop
write("soft_error", tone(330, 220, 0.14, curve=6), volume=0.3)
# added to bulk: two-note chime
write("chime", add(tone(1318.5, 1318.5, 0.5, curve=6, partials=BELL),
                   pad(tone(1975.5, 1975.5, 0.6, curve=6, partials=BELL), 0.09)), volume=0.32)
# card flip (reveal)
write("flip", noise(0.16, lp=0.6, curve=8), volume=0.28)
# shiny card reveal: rising sparkle arpeggio
notes = [1046.5, 1318.5, 1568.0, 2093.0]
write("sparkle", add(*[pad(tone(f, f, 0.45, curve=7, partials=BELL), k * 0.07) for k, f in enumerate(notes)]),
      volume=0.3)
# cards flying into a bulk
write("whoosh", noise(0.32, lp=0.9, rise=True), volume=0.3)
# filled a deck card
write("ding", tone(1760, 1760, 0.4, curve=8, partials=BELL), volume=0.25)
print("sounds written to", OUT)
