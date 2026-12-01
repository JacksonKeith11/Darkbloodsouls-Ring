#!/usr/bin/env python3
"""Synthesise the music into assets/music/*.wav (22.05 kHz, 16-bit mono, 32 s seamless loops).

python3 tools/make_music.py [OUT_DIR]

Standard library only, seeded, so the output is the same every run. Each piece is a loop: notes
that run past the end wrap round to the start, so it repeats without a seam.

  title                 a slow minor choir-and-bell theme for the menus
  golem, golem_p2       the Mossbound Colossus: brass and great drums; phase two adds driving
                        toms, a choir and string tremolo
  hunter, hunter_p2     the Fallen Hunter: a racing string ostinato over a pulsing bass; phase
                        two adds a high countermelody, snares and timpani
  executioner, ..._p2   the Hollow Executioner: organ and a tolling bell; phase two adds a choir,
                        a faster bell and timpani rolls
  clockwork, ..._p2     the Clockwork Knight: a ticking clock, a music-box ostinato and a low brass
                        bass; phase two adds drums, snares, brass stabs and a choir

A boss's two files are stems of one piece: scripts/music.gd plays them together and fades the
_p2 stem in when phase two begins. scripts/music.gd lists the names.
"""
import math, os, random, struct, sys, wave

SR = 22050
LOOP = 32.0
N = int(LOOP * SR)
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "assets", "music")
TAU = 2 * math.pi


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


NOTE = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6, "G": 7,
        "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}


def m(name):
    """'D3' -> MIDI number."""
    return 12 * (int(name[-1]) + 1) + NOTE[name[:-1]]


# ---------------------------------------------------------------- the loop buffer

def track():
    return [0.0] * N


def put(buf, x, at, gain=1.0):
    """Add x into the loop at `at` seconds, wrapping round past the end."""
    start = int(at * SR)
    for i, v in enumerate(x):
        buf[(start + i) % N] += v * gain


def envelope(n, attack, release, curve=1.0):
    a, r = max(1, int(attack * SR)), max(1, int(release * SR))
    out = []
    for i in range(n):
        g = min(1.0, i / a) if i < a else 1.0
        if i > n - r:
            g *= max(0.0, (n - i) / r) ** curve
        out.append(g)
    return out


# ---------------------------------------------------------------- instruments

def pad(f, dur, bright=0.3, rng=None):
    """Three detuned voices and a soft octave: a slow-swelling choir-like pad."""
    n = int(dur * SR)
    e = envelope(n, min(1.2, dur * 0.35), min(1.4, dur * 0.4))
    det = [1.0, 1.004, 0.996]
    ph = [rng.uniform(0, TAU) for _ in range(4)] if rng else [0.0] * 4
    out = []
    for i in range(n):
        t = i / SR
        v = sum(math.sin(ph[k] + TAU * f * d * t) for k, d in enumerate(det)) / 3
        v += bright * math.sin(ph[3] + TAU * f * 2 * t)
        out.append(v * e[i])
    return out


def choir(f, dur, rng):
    """A voice: harmonics weighted toward two formants (an 'ah'), with a slow vibrato."""
    n = int(dur * SR)
    e = envelope(n, min(0.5, dur * 0.3), min(0.8, dur * 0.4))
    hs = []
    for k in range(1, 12):
        fk = f * k
        w = math.exp(-((fk - 750) / 260) ** 2) + 0.7 * math.exp(-((fk - 1150) / 300) ** 2) + 0.25 / k
        hs.append((k, w))
    ph0 = rng.uniform(0, TAU)
    out, ph = [], 0.0
    for i in range(n):
        t = i / SR
        ph += TAU * f * (1 + 0.006 * math.sin(TAU * 5.2 * t + ph0)) / SR
        out.append(sum(w * math.sin(k * ph) for k, w in hs) * e[i] * 0.5)
    return out


def brass(f, dur):
    """A low brass chord tone: a saw's harmonics, rolled off, with a bit of a bloom."""
    n = int(dur * SR)
    e = envelope(n, 0.12, min(0.6, dur * 0.3))
    out = []
    for i in range(n):
        t = i / SR
        bloom = 0.6 + 0.4 * min(1.0, t / 0.5)
        v = sum(math.sin(TAU * f * k * t) / k * (0.75 ** (k - 1)) * (bloom if k > 2 else 1.0) for k in range(1, 8))
        out.append(v * e[i] * 0.6)
    return out


def string(f, dur, vib=0.004):
    """A bowed note: a brighter saw with vibrato and a quick attack."""
    n = int(dur * SR)
    e = envelope(n, 0.015, min(0.06, dur * 0.4))
    out, ph = [], 0.0
    for i in range(n):
        t = i / SR
        ph += TAU * f * (1 + vib * math.sin(TAU * 5.5 * t)) / SR
        out.append(sum(math.sin(k * ph) / k for k in range(1, 9)) * e[i] * 0.45)
    return out


def organ(f, dur):
    n = int(dur * SR)
    e = envelope(n, 0.08, min(0.4, dur * 0.3))
    out = []
    for i in range(n):
        t = i / SR
        v = (math.sin(TAU * f * t) + 0.5 * math.sin(TAU * f * 2 * t) + 0.3 * math.sin(TAU * f * 4 * t)
             + 0.4 * math.sin(TAU * f * 0.5 * t))
        out.append(v * e[i] * 0.45)
    return out


def bell(f, dur, decay=2.5):
    """Inharmonic partials, each decaying at its own rate: a tolling bell."""
    n = int(dur * SR)
    parts = [(0.5, 0.6), (1.0, 1.0), (1.19, 0.5), (1.5, 0.4), (2.0, 0.55), (2.74, 0.3), (5.4, 0.12)]
    out = []
    for i in range(n):
        t = i / SR
        out.append(sum(a * math.sin(TAU * f * r * t) * math.exp(-t / (decay / (1 + r * 0.4))) for r, a in parts) * 0.4)
    return out


def drum(rng, dur=1.2, f0=95, f1=42, decay=0.32, click=0.5):
    """A great drum: a falling sine with a noise click."""
    n = int(dur * SR)
    out, ph = [], 0.0
    for i in range(n):
        t = i / SR
        f = f1 + (f0 - f1) * math.exp(-t / 0.06)
        ph += TAU * f / SR
        v = math.sin(ph) * math.exp(-t / decay)
        if t < 0.02:
            v += rng.uniform(-1, 1) * click * (1 - t / 0.02)
        out.append(v)
    return out


def timpani(f, rng, dur=1.4):
    return drum(rng, dur, f * 1.2, f, 0.45, 0.25)


def snare(rng, dur=0.25):
    n = int(dur * SR)
    out, y = [], 0.0
    for i in range(n):
        t = i / SR
        s = rng.uniform(-1, 1)
        y = 0.6 * y + 0.4 * s  # a little lowpass on the rattle
        out.append((s - y) * math.exp(-t / 0.07) * 0.8 + math.sin(TAU * 190 * t) * math.exp(-t / 0.05) * 0.4)
    return out


def save(name, buf, peak=0.6):
    top = max(1e-9, max(abs(v) for v in buf))
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, v / top * peak)) * 32767)) for v in buf))
    print(f"{name:16s} {len(buf) / SR:5.1f} s")


def chord(names):
    return [hz(m(n)) for n in names]


# ---------------------------------------------------------------- the pieces

def title():
    rng = random.Random(1)
    b = track()
    prog = [["D3", "F3", "A3"], ["Bb2", "D3", "F3"], ["G2", "Bb2", "D3"], ["A2", "C#3", "E3"]]
    for k, c in enumerate(prog):
        for f in chord(c):
            put(b, pad(f, 9.0, 0.25, rng), k * 8.0, 0.35)
        put(b, pad(chord(c)[0] / 2, 9.0, 0.1, rng), k * 8.0, 0.3)
    melody = ["D5", "F5", "E5", "A4", "D5", "C5", "Bb4", "A4", "G4", "Bb4", "D5", "C5", "E5", "C#5", "A4", None]
    for k, note in enumerate(melody):
        if note:
            put(b, bell(hz(m(note)), 3.5, 2.2), k * 2.0, 0.22)
    save("title", b)


def golem():
    rng = random.Random(2)
    base, p2 = track(), track()
    prog = [["D2", "A2", "D3", "F3"], ["C2", "G2", "C3", "E3"], ["Bb1", "F2", "Bb2", "D3"], ["A1", "E2", "A2", "C#3"]]
    for k, c in enumerate(prog):
        for f in chord(c):
            put(base, brass(f, 8.4), k * 8.0, 0.28)
        put(base, organ(chord(c)[0] / 2, 8.4), k * 8.0, 0.35)
        for beat in range(8):
            if beat % 2 == 0:
                put(base, drum(rng), k * 8.0 + beat, 0.9)
            if beat % 4 == 3:
                put(base, drum(rng, 0.8, 120, 60, 0.18, 0.3), k * 8.0 + beat + 0.5, 0.45)
        # phase two: driving toms on the eighths, a choir on the chord, string tremolo on the root
        for e in range(16):
            accent = 1.0 if e % 4 == 0 else 0.55
            put(p2, timpani(chord(c)[0] * 2 if e % 2 else chord(c)[0] * 1.5, rng, 0.5), k * 8.0 + e * 0.5, 0.45 * accent)
        for f in chord(c)[2:]:
            put(p2, choir(f * 2, 8.2, rng), k * 8.0, 0.32)
        for s in range(64):
            put(p2, string(chord(c)[2] * 2, 0.14, 0.0), k * 8.0 + s * 0.125, 0.12)
    save("golem", base)
    save("golem_p2", p2)


def hunter():
    rng = random.Random(3)
    base, p2 = track(), track()
    beat = 0.5  # 120 bpm
    prog = [["E2", "B2", "E3", "G3"], ["C2", "G2", "C3", "E3"], ["D2", "A2", "D3", "F#3"], ["B1", "F#2", "B2", "D#3"]]
    arp = [0, 1, 2, 3, 2, 1, 2, 3]  # indices into the chord, sixteenth notes
    counter = ["B4", "G4", "A4", "F#4"]
    for k, c in enumerate(prog):
        fs = chord(c)
        t0 = k * 8.0
        for s in range(64):
            put(base, string(fs[arp[s % 8]] * 2, 0.16), t0 + s * beat / 4, 0.3)
        for e in range(16):
            put(base, brass(fs[0], 0.4), t0 + e * beat, 0.35)
        for b_ in range(16):
            if b_ % 2 == 0:
                put(base, drum(rng, 0.7, 110, 55, 0.16, 0.35), t0 + b_ * beat, 0.6)
        # phase two: a high countermelody, snares on the backbeat, timpani on the downbeats
        put(p2, string(hz(m(counter[k])), 3.8, 0.006), t0, 0.32)
        put(p2, string(hz(m(counter[k])) * 1.122, 3.8, 0.006), t0 + 4.0, 0.3)
        for b_ in range(16):
            if b_ % 2 == 1:
                put(p2, snare(rng), t0 + b_ * beat, 0.4)
            if b_ % 4 == 0:
                put(p2, timpani(fs[0] * 2, rng, 0.9), t0 + b_ * beat, 0.5)
    save("hunter", base)
    save("hunter_p2", p2)


def executioner():
    rng = random.Random(4)
    base, p2 = track(), track()
    prog = [["C3", "Eb3", "G3"], ["Ab2", "C3", "Eb3"], ["F2", "Ab2", "C3"], ["G2", "B2", "D3"]]
    for k, c in enumerate(prog):
        fs = chord(c)
        t0 = k * 8.0
        for f in fs:
            put(base, organ(f, 8.3), t0, 0.3)
        put(base, organ(fs[0] / 4, 8.3), t0, 0.35)
        for b_ in (0, 4):
            put(base, bell(fs[0] / 2, 4.5, 3.0), t0 + b_, 0.45)
        # phase two: a choir, the bell twice as often a fifth up, drums, and a timpani roll into each chord
        for f in fs:
            put(p2, choir(f * 2, 8.2, rng), t0, 0.3)
        for b_ in (2, 6):
            put(p2, bell(fs[0] * 0.75, 3.5, 2.4), t0 + b_, 0.35)
        for b_ in range(8):
            if b_ % 2 == 0:
                put(p2, drum(rng), t0 + b_, 0.6)
        for r in range(12):
            put(p2, timpani(fs[0] / 2, rng, 0.4), t0 + 7.0 + r / 12, 0.18 + 0.03 * r)
    save("executioner", base)
    save("executioner_p2", p2)


def tick(rng, high):
    """A clock's tick (or tock): a short woody click."""
    n = int(0.06 * SR)
    f = 1900 if high else 1400
    return [(math.sin(TAU * f * i / SR) * 0.6 + rng.uniform(-1, 1) * 0.4) * math.exp(-i / SR / 0.008) for i in range(n)]


def clockwork():
    rng = random.Random(5)
    base, p2 = track(), track()
    beat = 0.6  # 100 bpm
    prog = [["A2", "C3", "E3"], ["F2", "A2", "C3"], ["G2", "B2", "D3"], ["E2", "G#2", "B2"]]
    box_pattern = [0, 2, 1, 2, 0, 2, 1, 2]  # the music box's arpeggio, in eighths
    t = 0.0
    k = 0
    while t < LOOP - 1e-6:
        put(base, tick(rng, k % 2 == 0), t, 0.35)  # tick, tock on the eighths
        t += beat / 2
        k += 1
    for c_i in range(4):
        c = prog[c_i % 4]
        fs = chord(c)
        t0 = c_i * 8.0
        n8 = int(8.0 / (beat / 2))
        for e in range(n8):
            put(base, bell(fs[box_pattern[e % 8]] * 4, 1.2, 0.7), t0 + e * beat / 2, 0.12)
        for b_ in range(int(8.0 / beat)):
            put(base, brass(fs[0] / 2, beat * 0.9), t0 + b_ * beat, 0.4)
        for f in fs:
            put(base, pad(f * 2, 8.3, 0.2, rng), t0, 0.12)
        # phase two: drums on the beat, snares on the backbeat, brass stabs, a choir
        for b_ in range(int(8.0 / beat)):
            put(p2, drum(rng, 0.8, 100, 50, 0.2, 0.4), t0 + b_ * beat, 0.6)
            if b_ % 2 == 1:
                put(p2, snare(rng), t0 + b_ * beat, 0.35)
            if b_ % 4 == 0:
                for f in fs:
                    put(p2, brass(f, 0.35), t0 + b_ * beat, 0.3)
        for f in fs:
            put(p2, choir(f * 2, 8.2, rng), t0, 0.25)
    save("clockwork", base)
    save("clockwork_p2", p2)


if __name__ == "__main__":
    title()
    golem()
    hunter()
    executioner()
    clockwork()
