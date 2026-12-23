"""Synthesises every HUNTED sound effect, so no third-party audio is used. Run: python tools/make_sounds.py"""
import math
import os
import random
import struct
import wave

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(HERE, "app", "assets", "audio")
R = 22050
random.seed(7)


def save(name, s):
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(R)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, x)) * 32000)) for x in s))


def tone(f0, f1, sec, vol=0.5, harm=0.25, decay=0.0):
    n, out, ph = int(R * sec), [], 0.0
    for i in range(n):
        t = i / n
        ph += 2 * math.pi * (f0 + (f1 - f0) * t) / R
        env = min(1, i / 120, (n - i) / 300) * math.exp(-decay * t)
        out.append(vol * env * (math.sin(ph) + harm * math.sin(3 * ph)))
    return out


def gap(s):
    return [0.0] * int(R * s)


def noise(sec):
    a = b = 0.0
    out = []
    for _ in range(int(R * sec)):
        x = random.uniform(-1, 1)
        a += 0.45 * (x - a)
        b += 0.06 * (a - b)
        out.append((a - b) * 0.8)
    k = 800  # cross-fade the ends so it loops without a click
    for i in range(k):
        out[i] = out[i] * i / k + out[len(out) - k + i] * (1 - i / k)
    return out[:-k]


def chord(freqs, sec):
    return [x for f in freqs for x in tone(f, f, sec)]


save("beep", tone(1180, 1180, 0.07, 0.4) + tone(1560, 1560, 0.06, 0.4))
save("beep_end", tone(1100, 700, 0.09, 0.35))
save("static", noise(2))
save("alert", (tone(520, 520, 0.14) + gap(0.06)) * 2)
save("done", chord((520, 660), 0.09) + tone(880, 880, 0.22, decay=2))
save("hunt", tone(90, 60, 1.3, 0.6, 0.5, 1.5))
save("hunted", tone(400, 60, 1.1, 0.6, 0.5, 1))
save("extract", chord((440, 550, 660, 880), 0.16))
save("level", chord((440, 554, 659), 0.13) + tone(880, 880, 0.6, decay=3))
save("fail", tone(220, 160, 0.25))
