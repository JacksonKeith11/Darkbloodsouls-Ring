#!/usr/bin/env python3
"""Synthesise every sound effect into assets/sfx/*.wav (22.05 kHz, 16-bit mono).

python3 tools/make_sounds.py [OUT_DIR]

Standard library only. Each sound is built from noise, filters, sine sweeps and
envelopes, seeded so the output is the same every run. Variants of a sound are numbered
(footstep_1.wav, footstep_2.wav, ...); scripts/sfx.gd lists the names it plays.
"""
import math, os, random, struct, sys, wave

SR = 22050
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")


# ---------------------------------------------------------------- building blocks

def silence(sec):
    return [0.0] * int(sec * SR)


def noise(sec, rng):
    return [rng.uniform(-1, 1) for _ in range(int(sec * SR))]


def lowpass(x, cutoff):
    """One-pole lowpass; cutoff may be a number or a function of t (seconds)."""
    out, y = [], 0.0
    for i, s in enumerate(x):
        fc = cutoff(i / SR) if callable(cutoff) else cutoff
        a = math.exp(-2 * math.pi * fc / SR)
        y = (1 - a) * s + a * y
        out.append(y)
    return out


def highpass(x, cutoff):
    lp = lowpass(x, cutoff)
    return [a - b for a, b in zip(x, lp)]


def bandpass(x, lo, hi):
    return lowpass(highpass(x, lo), hi)


def env(x, attack, decay, hold=0.0):
    """Linear attack, optional hold, exponential decay (decay = time constant)."""
    out = []
    for i, s in enumerate(x):
        t = i / SR
        if t < attack:
            g = t / attack if attack > 0 else 1.0
        elif t < attack + hold:
            g = 1.0
        else:
            g = math.exp(-(t - attack - hold) / decay)
        out.append(s * g)
    return out


def swell(x, peak_at):
    """Rise to a peak at `peak_at` (fraction of the length), then fall: a whoosh."""
    n = len(x)
    out = []
    for i, s in enumerate(x):
        u = i / n
        g = (u / peak_at) ** 2 if u < peak_at else ((1 - u) / (1 - peak_at)) ** 1.5
        out.append(s * g)
    return out


def sine(sec, f0, f1=None, phase=0.0):
    """Sine sweep from f0 to f1 (exponential)."""
    f1 = f1 or f0
    n = int(sec * SR)
    out, ph = [], phase
    for i in range(n):
        f = f0 * (f1 / f0) ** (i / max(n - 1, 1))
        ph += 2 * math.pi * f / SR
        out.append(math.sin(ph))
    return out


def ping(sec, freqs, decay, rng=None):
    """Inharmonic metal: a few decaying partials."""
    n = int(sec * SR)
    out = [0.0] * n
    for k, f in enumerate(freqs):
        amp = 1.0 / (1 + k * 0.6)
        ph = rng.uniform(0, 6.28) if rng else 0.0
        for i in range(n):
            t = i / SR
            out[i] += amp * math.sin(ph + 2 * math.pi * f * t) * math.exp(-t / (decay / (1 + k * 0.3)))
    return out


def mix(*parts):
    """Mix (signal, gain, offset_seconds) tuples."""
    n = max(len(s) + int(o * SR) for s, g, o in parts)
    out = [0.0] * n
    for s, g, o in parts:
        start = int(o * SR)
        for i, v in enumerate(s):
            out[start + i] += v * g
    return out


def thump(sec, f0, f1, decay):
    return env(sine(sec, f0, f1), 0.002, decay)


def crumble(sec, rng, count, cutoff=2500, size=0.012):
    """Lots of tiny stone clicks scattered over `sec`."""
    out = [0.0] * int(sec * SR)
    for _ in range(count):
        start = int(rng.uniform(0, sec * 0.9) * SR)
        click = env(lowpass(noise(size, rng), cutoff), 0.0005, size / 3)
        g = rng.uniform(0.2, 1.0)
        for i, v in enumerate(click):
            if start + i < len(out):
                out[start + i] += v * g
    return out


def save(name, x, peak=0.9):
    m = max(1e-9, max(abs(v) for v in x))
    x = [v / m * peak for v in x]
    # 4 ms fade-out so nothing clicks at the end
    fade = int(0.004 * SR)
    for i in range(fade):
        x[-1 - i] *= i / fade
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v)) * 32767)) for v in x))
    print(f"{name:18s} {len(x) / SR:5.2f} s")


# ---------------------------------------------------------------- the sounds

def whoosh(rng, sec, lo, peak_f, hi_end, peak_at=0.45):
    def fc(t):
        u = t / sec
        return lo + (peak_f - lo) * math.sin(math.pi * min(u / peak_at * 0.5, 0.5)) if u < peak_at \
            else hi_end + (peak_f - hi_end) * (1 - (u - peak_at) / (1 - peak_at))
    # two passes for a steeper slope, so it whooshes rather than hisses
    return swell(highpass(lowpass(lowpass(noise(sec, rng), fc), fc), 180), peak_at)


def build_all():
    for v in (1, 2, 3):
        rng = random.Random(100 + v)
        save(f"swing_light_{v}", whoosh(rng, 0.28, 400, 2600 + v * 200, 700))
        rng = random.Random(110 + v)
        save(f"swing_heavy_{v}", whoosh(rng, 0.48, 200, 1300 + v * 100, 300, 0.5))
        rng = random.Random(120 + v)
        crack = highpass(env(noise(0.02, rng), 0.0005, 0.004), 2500)
        save(f"swing_whip_{v}", mix((whoosh(rng, 0.32, 600, 3200, 900, 0.6), 0.7, 0), (crack, 1.4, 0.2)))
        rng = random.Random(130 + v)
        stone = mix((thump(0.22, 110, 60, 0.07), 0.9, 0),
                    (env(lowpass(noise(0.16, rng), 1800), 0.001, 0.035), 0.9, 0),
                    (crumble(0.25, rng, 14, 3000), 0.5, 0.01))
        save(f"hit_stone_{v}", stone)
        rng = random.Random(140 + v)
        save(f"footstep_{v}", mix((env(lowpass(noise(0.12, rng), 700), 0.002, 0.025), 1.0, 0),
                                  (thump(0.1, 90, 55, 0.03), 0.5, 0),
                                  (crumble(0.08, rng, 4, 4000, 0.006), 0.25, 0.005)))
        rng = random.Random(150 + v)
        save(f"golem_step_{v}", mix((thump(0.6, 70, 32, 0.18), 1.0, 0),
                                    (env(lowpass(noise(0.6, rng), 300), 0.004, 0.14), 0.7, 0),
                                    (crumble(0.4, rng, 10, 1500), 0.25, 0.02)))
        rng = random.Random(160 + v)
        metal = ping(0.5, [520 + v * 15, 1230, 1870, 2610, 3400], 0.09, rng)
        save(f"player_hurt_{v}", mix((metal, 0.6, 0), (thump(0.2, 120, 60, 0.05), 0.8, 0),
                                     (env(bandpass(noise(0.12, rng), 300, 2500), 0.001, 0.03), 0.6, 0)))

    for v in (1, 2):
        # quickstep: a short, airy rush with a soft scuff as it lands
        rng = random.Random(170 + v)
        save(f"quickstep_{v}", mix((whoosh(rng, 0.24, 900, 3800 + v * 300, 1500, 0.3), 0.8, 0),
                                   (env(lowpass(noise(0.08, rng), 1200), 0.003, 0.02), 0.35, 0.17)))

    # flintlock: a sharp crack, a low boom and a short ringing tail
    rng = random.Random(180)
    save("gunshot", mix((highpass(env(noise(0.03, rng), 0.0002, 0.006), 1500), 1.4, 0),
                        (thump(0.35, 140, 50, 0.07), 0.9, 0.002),
                        (env(lowpass(noise(0.5, rng), 1800), 0.001, 0.09), 0.7, 0.003),
                        (env(bandpass(noise(0.6, rng), 2500, 6000), 0.01, 0.12), 0.15, 0.02)))
    # parry: a bright ringing clang
    rng = random.Random(181)
    save("parry", mix((ping(1.2, [880, 1320, 2093, 2794, 3520], 0.35, rng), 0.8, 0),
                      (highpass(env(noise(0.04, rng), 0.0005, 0.01), 2000), 1.0, 0),
                      (env(sine(0.6, 1760, 2640), 0.005, 0.15), 0.25, 0)))
    # moonlight wave: a shimmering rush
    rng = random.Random(182)
    shimmer = mix(*[(env(sine(0.9, f, f * 1.5), 0.05, 0.25), 0.25, 0) for f in (660, 990, 1320)])
    save("moon_wave", mix((whoosh(rng, 0.7, 500, 3000, 900, 0.3), 0.7, 0), (shimmer, 0.6, 0)))
    # war cry buff: a rising swell with a growl under it
    rng = random.Random(183)
    save("buff", mix((env(sine(0.9, 110, 220), 0.1, 0.3), 0.6, 0),
                     (env(lowpass(noise(0.9, rng), 500), 0.15, 0.3), 0.5, 0),
                     (env(sine(0.9, 440, 880), 0.2, 0.25), 0.25, 0.1)))

    rng = random.Random(1)
    save("hit_stone_heavy", mix((thump(0.4, 90, 40, 0.12), 1.0, 0),
                                (env(lowpass(noise(0.3, rng), 1400), 0.001, 0.07), 1.0, 0),
                                (crumble(0.45, rng, 30, 2500), 0.6, 0.01)))
    rng = random.Random(2)
    save("slam_impact", mix((thump(1.4, 60, 26, 0.45), 1.0, 0),
                            (env(lowpass(noise(1.6, rng), 350), 0.003, 0.45), 1.0, 0),
                            (highpass(env(noise(0.05, rng), 0.0005, 0.012), 1500), 0.6, 0),
                            (crumble(1.2, rng, 60, 1800), 0.4, 0.05)))
    rng = random.Random(3)
    grind = bandpass(noise(1.1, rng), 150, 700)
    jitter = lowpass([rng.uniform(0, 1) ** 3 for _ in grind], 30)
    save("golem_grind", swell([a * (0.4 + 3 * b) for a, b in zip(grind, jitter)], 0.6))
    rng = random.Random(4)
    save("golem_sweep", whoosh(rng, 0.7, 120, 800, 200, 0.55))

    # roar: a raspy low growl built from jittery harmonics
    rng = random.Random(5)
    sec, n = 1.8, int(1.8 * SR)
    out, ph = [], 0.0
    for i in range(n):
        t = i / SR
        f = 46 + 6 * math.sin(2 * math.pi * 5.5 * t) + rng.uniform(-3, 3)
        ph += 2 * math.pi * f / SR
        s = sum(math.sin(ph * k) / k ** 0.8 for k in range(1, 14))
        out.append(s * (0.6 + 0.4 * rng.uniform(-1, 1)))
    roar = lowpass(highpass(out, 60), lambda t: 500 + 500 * math.sin(math.pi * t / sec))
    save("golem_roar", swell(roar, 0.3))

    rng = random.Random(6)
    save("poise_break", mix((highpass(env(noise(0.08, rng), 0.0005, 0.02), 1200), 1.0, 0),
                            (thump(0.5, 80, 35, 0.15), 0.9, 0.01),
                            (crumble(0.9, rng, 70, 2200), 0.6, 0.02)))
    rng = random.Random(7)
    save("golem_death", mix((env(lowpass(noise(3.0, rng), 220), 0.3, 0.9, hold=0.5), 1.0, 0),
                            (thump(1.5, 50, 25, 0.5), 0.8, 0.6),
                            (crumble(2.6, rng, 160, 1600), 0.5, 0.1)))
    rng = random.Random(8)
    rattle = [0.0] * int(0.42 * SR)
    for _ in range(9):
        p = ping(0.08, [rng.uniform(1800, 4200), rng.uniform(4500, 6500)], 0.015, rng)
        start = int(rng.uniform(0, 0.3) * SR)
        for i, v in enumerate(p):
            rattle[start + i] += v * rng.uniform(0.2, 0.6)
    save("roll", mix((whoosh(rng, 0.35, 250, 900, 300), 0.6, 0), (rattle, 0.6, 0),
                     (env(lowpass(noise(0.12, rng), 600), 0.002, 0.03), 0.9, 0.3)))
    rng = random.Random(9)
    save("knockdown", mix((thump(0.4, 100, 45, 0.1), 1.0, 0), (env(lowpass(noise(0.3, rng), 900), 0.002, 0.06), 0.8, 0),
                          (rattle, 0.7, 0.02)))
    rng = random.Random(10)
    click = lambda: mix((highpass(env(noise(0.02, rng), 0.0003, 0.004), 2000), 0.8, 0),
                        (ping(0.12, [2900, 4400, 6100], 0.02, rng), 0.5, 0))
    slide = env(bandpass(noise(0.14, rng), 1500, 5000), 0.03, 0.05)
    save("transform", mix((click(), 1.0, 0), (slide, 0.35, 0.03), (click(), 1.2, 0.15),
                          (thump(0.12, 160, 90, 0.03), 0.5, 0.15)))
    rng = random.Random(11)
    gulp = lambda: env(sine(0.12, 320, 140), 0.01, 0.04)
    save("drink", mix((ping(0.3, [2600, 3900], 0.05, rng), 0.4, 0), (gulp(), 0.8, 0.35), (gulp(), 0.7, 0.6)))
    shimmer = mix(*[(env(sine(0.9, f), 0.15, 0.25), 0.4, 0) for f in (880, 1320, 1760, 2640)])
    save("heal", [v * (0.7 + 0.3 * math.sin(2 * math.pi * 9 * i / SR)) for i, v in enumerate(shimmer)])
    save("rally", env(mix((sine(0.3, 700, 1400), 0.5, 0), (sine(0.3, 1050, 2100), 0.3, 0)), 0.02, 0.08))
    rng = random.Random(12)
    save("critical", mix((env(bandpass(noise(0.25, rng), 600, 3000), 0.001, 0.05), 1.0, 0),
                         (thump(0.6, 70, 30, 0.2), 1.0, 0.02),
                         (crumble(0.6, rng, 40, 2500), 0.5, 0.03),
                         (env(sine(0.8, 220, 880), 0.05, 0.25), 0.25, 0.05)))
    rng = random.Random(13)
    wind = env(lowpass(noise(3.5, rng), 300), 0.4, 1.2, hold=0.6)
    tone = env(mix((sine(3.5, 55), 0.6, 0), (sine(3.5, 82.4), 0.4, 0), (sine(3.5, 110), 0.2, 0)), 0.6, 1.2, hold=0.4)
    save("you_died", mix((wind, 0.5, 0), (tone, 0.9, 0)))
    chord = mix(*[(env(sine(3.2, f), 0.5, 1.0, hold=0.3), 0.3, 0) for f in (261.6, 329.6, 392.0, 523.3, 587.3)])
    save("victory", chord)
    save("ui_move", env(sine(0.05, 1500), 0.001, 0.012))
    save("ui_select", mix((env(sine(0.08, 660), 0.002, 0.03), 0.6, 0), (env(sine(0.12, 990), 0.002, 0.04), 0.7, 0.05)))
    save("ui_back", mix((env(sine(0.08, 880), 0.002, 0.03), 0.6, 0), (env(sine(0.12, 587), 0.002, 0.04), 0.7, 0.05)))

    # --- the Hollow Executioner
    # a low, rasping growl through the iron cage: a buzzing fundamental with breath, swelling
    rng = random.Random(40)
    sec = 1.6
    out, ph = [], 0.0
    for i in range(int(sec * SR)):
        t = i / SR
        f = 70 + 18 * math.sin(2 * math.pi * 3.1 * t) + 10 * rng.uniform(-1, 1)
        ph += 2 * math.pi * f / SR
        out.append(sum(math.sin(ph * k) / k for k in range(1, 9)) * (0.7 + 0.3 * rng.uniform(-1, 1)))
    growl = lowpass(highpass(out, 50), lambda t: 700 + 400 * math.sin(math.pi * t / sec))
    breath = env(bandpass(noise(sec, rng), 300, 1500), 0.2, 0.5, hold=0.6)
    save("exec_growl", swell(mix((growl, 0.9, 0), (breath, 0.35, 0)), 0.35))
    # its chains rattling as it winds up (the tell before every attack)
    rng = random.Random(41)
    chain = [0.0] * int(0.7 * SR)
    for _ in range(22):
        p = ping(0.1, [rng.uniform(2200, 5200), rng.uniform(5200, 7800)], 0.02, rng)
        start = int(rng.uniform(0, 0.55) * SR)
        for i, v in enumerate(p):
            if start + i < len(chain):
                chain[start + i] += v * rng.uniform(0.2, 0.7)
    save("chain_rattle", chain)
    # a weapon striking its iron
    for v in range(1, 4):
        rng = random.Random(50 + v)
        save(f"metal_clank_{v}", mix((ping(0.45, [rng.uniform(500, 700), rng.uniform(1300, 1600), rng.uniform(2600, 3100)], 0.09, rng), 0.9, 0),
                                     (highpass(env(noise(0.04, rng), 0.0005, 0.01), 2500), 0.6, 0),
                                     (thump(0.2, 130, 70, 0.05), 0.5, 0)))

    # --- the Clockwork Knight
    # its key winding: a run of sharp ratchet clicks, quickening (the tell before its attacks)
    rng = random.Random(60)
    ratchet = [0.0] * int(0.6 * SR)
    t = 0.0
    gap = 0.07
    while t < 0.55:
        click = mix((ping(0.05, [rng.uniform(2800, 3400), rng.uniform(6000, 7000)], 0.008, rng), 0.8, 0),
                    (highpass(env(noise(0.012, rng), 0.0003, 0.003), 3000), 0.5, 0))
        start = int(t * SR)
        for i, v in enumerate(click):
            if start + i < len(ratchet):
                ratchet[start + i] += v
        t += gap
        gap = max(0.03, gap * 0.88)
    save("gear_ratchet", ratchet)
    # steam venting (the charge and the overclock): a hiss that swells and fades
    rng = random.Random(61)
    save("steam_hiss", swell(highpass(lowpass(noise(1.4, rng), 6000), 900), 0.2))
    # a clock's chime as it wakes and as it dies: two bell tones a fourth apart
    rng = random.Random(62)
    save("clock_chime", mix((ping(2.2, [523, 1046, 1310, 2093], 0.7, rng), 0.7, 0),
                            (ping(2.2, [392, 784, 980, 1568], 0.7, rng), 0.7, 0.35)))


if __name__ == "__main__":
    build_all()
