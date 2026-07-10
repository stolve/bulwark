"""Procedural audio generator for BULWARK.
Synthesizes all SFX and music loops as 16-bit mono 44.1kHz WAV files.
Run once: python tools/gen_audio.py
"""
import math
import random
import struct
import wave
import os

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
random.seed(1337)


def write_wav(name, samples):
    # normalize with headroom
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = 0.89 / peak
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = bytearray()
        for s in samples:
            v = int(max(-1.0, min(1.0, s * scale)) * 32767)
            frames += struct.pack("<h", v)
        w.writeframes(bytes(frames))
    print("wrote", name + ".wav", "%.2fs" % (len(samples) / SR))


def silence(dur):
    return [0.0] * int(dur * SR)


def mix_into(buf, src, at):
    i0 = int(at * SR)
    for i, s in enumerate(src):
        j = i0 + i
        if 0 <= j < len(buf):
            buf[j] += s


def env_ad(n, attack, decay, curve=2.0):
    """attack/decay envelope, times in seconds"""
    a = max(1, int(attack * SR))
    out = []
    for i in range(n):
        if i < a:
            out.append(i / a)
        else:
            t = (i - a) / max(1, int(decay * SR))
            out.append(math.exp(-curve * t))
    return out


def tone(freq, dur, kind="sine", detune=0.0):
    n = int(dur * SR)
    out = []
    ph = 0.0
    for i in range(n):
        f = freq * (1.0 + detune * math.sin(i / SR * 5.0))
        ph += f / SR
        x = ph % 1.0
        if kind == "sine":
            out.append(math.sin(2 * math.pi * x))
        elif kind == "saw":
            out.append(2.0 * x - 1.0)
        elif kind == "square":
            out.append(1.0 if x < 0.5 else -1.0)
        elif kind == "tri":
            out.append(4.0 * abs(x - 0.5) - 1.0)
    return out


def sweep(f0, f1, dur, kind="sine"):
    n = int(dur * SR)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / n
        f = f0 + (f1 - f0) * t
        ph += f / SR
        x = ph % 1.0
        if kind == "sine":
            out.append(math.sin(2 * math.pi * x))
        elif kind == "saw":
            out.append(2.0 * x - 1.0)
        elif kind == "square":
            out.append(1.0 if x < 0.5 else -1.0)
    return out


def noise(dur, lp=1.0):
    """white noise with simple one-pole lowpass, lp in 0..1 (1 = no filtering)"""
    n = int(dur * SR)
    out = []
    y = 0.0
    for _ in range(n):
        y += lp * (random.uniform(-1, 1) - y)
        out.append(y)
    return out


def apply(sig, envelope):
    return [s * e for s, e in zip(sig, envelope)]


def gain(sig, g):
    return [s * g for s in sig]


def add(a, b):
    n = max(len(a), len(b))
    out = [0.0] * n
    for i, s in enumerate(a):
        out[i] += s
    for i, s in enumerate(b):
        out[i] += s
    return out


# ---------------- SFX ----------------

def sfx_shoot():
    n = int(0.16 * SR)
    body = apply(noise(0.16, 0.55), env_ad(n, 0.001, 0.03, 3.5))
    thump = apply(sweep(320, 70, 0.1), env_ad(int(0.1 * SR), 0.001, 0.04))
    return add(body, gain(thump, 0.9))


def sfx_turret():
    n = int(0.12 * SR)
    body = apply(noise(0.12, 0.7), env_ad(n, 0.001, 0.02, 4.0))
    zing = apply(sweep(1400, 500, 0.08, "square"), env_ad(int(0.08 * SR), 0.001, 0.02))
    return add(gain(body, 0.8), gain(zing, 0.35))


def sfx_tesla():
    dur = 0.28
    n = int(dur * SR)
    buzz = []
    for i in range(n):
        t = i / SR
        f = 90 + 40 * math.sin(t * 60)
        buzz.append(math.sin(2 * math.pi * f * t) * random.uniform(0.4, 1.0))
    crackle = apply(noise(dur, 0.9), env_ad(n, 0.001, 0.09, 3.0))
    return add(apply(buzz, env_ad(n, 0.002, 0.1)), gain(crackle, 0.7))


def sfx_hit():
    n = int(0.09 * SR)
    return add(
        apply(sweep(500, 200, 0.09), env_ad(n, 0.001, 0.03)),
        gain(apply(noise(0.09, 0.5), env_ad(n, 0.001, 0.02)), 0.5),
    )


def sfx_die():
    dur = 0.45
    n = int(dur * SR)
    growl = apply(sweep(220, 40, dur, "saw"), env_ad(n, 0.005, 0.18))
    burst = apply(noise(dur, 0.35), env_ad(n, 0.002, 0.12))
    return add(gain(growl, 0.8), gain(burst, 0.7))


def sfx_place():
    n = int(0.22 * SR)
    thunk = apply(sweep(180, 60, 0.22), env_ad(n, 0.002, 0.07))
    clank = apply(tone(880, 0.1, "tri"), env_ad(int(0.1 * SR), 0.001, 0.03))
    return add(thunk, gain(clank, 0.25))


def sfx_deny():
    a = apply(tone(160, 0.09, "square"), env_ad(int(0.09 * SR), 0.002, 0.05))
    b = apply(tone(120, 0.12, "square"), env_ad(int(0.12 * SR), 0.002, 0.06))
    out = silence(0.24)
    mix_into(out, gain(a, 0.5), 0.0)
    mix_into(out, gain(b, 0.5), 0.1)
    return out


def sfx_buy():
    out = silence(0.35)
    for i, f in enumerate([660, 880, 1320]):
        blip = apply(tone(f, 0.12, "sine"), env_ad(int(0.12 * SR), 0.002, 0.05))
        mix_into(out, gain(blip, 0.6), i * 0.07)
    return out


def sfx_click():
    n = int(0.05 * SR)
    return apply(tone(1200, 0.05, "sine"), env_ad(n, 0.001, 0.015))


def sfx_wave_start():
    out = silence(1.4)
    # low horn: two stacked fifths with vibrato
    for f in [110, 165, 220]:
        h = apply(tone(f, 1.2, "saw", detune=0.008), env_ad(int(1.2 * SR), 0.08, 0.6))
        mix_into(out, gain(h, 0.35), 0.0)
    boom = apply(sweep(150, 35, 0.6), env_ad(int(0.6 * SR), 0.002, 0.25))
    mix_into(out, gain(boom, 0.8), 0.0)
    return out


def sfx_wave_clear():
    out = silence(1.6)
    seq = [523.25, 659.25, 783.99, 1046.5]  # C E G C
    for i, f in enumerate(seq):
        note = apply(add(tone(f, 0.5, "tri"), gain(tone(f * 2, 0.5, "sine"), 0.3)),
                     env_ad(int(0.5 * SR), 0.004, 0.22))
        mix_into(out, gain(note, 0.5), i * 0.13)
    return out


def sfx_tower_hit():
    dur = 0.5
    n = int(dur * SR)
    boom = apply(sweep(120, 30, dur), env_ad(n, 0.002, 0.2))
    metal = apply(add(tone(347, dur, "tri"), tone(521, dur, "tri")), env_ad(n, 0.001, 0.1))
    return add(gain(boom, 1.0), gain(metal, 0.25))


def sfx_alarm():
    out = silence(0.9)
    for k in range(2):
        beep = apply(sweep(880, 660, 0.28, "square"), env_ad(int(0.28 * SR), 0.01, 0.2))
        mix_into(out, gain(beep, 0.35), k * 0.45)
    return out


def sfx_hurt():
    n = int(0.18 * SR)
    return add(
        apply(sweep(300, 120, 0.18, "saw"), env_ad(n, 0.002, 0.06)),
        gain(apply(noise(0.18, 0.4), env_ad(n, 0.001, 0.05)), 0.6),
    )


def sfx_respawn():
    n = int(0.6 * SR)
    return apply(sweep(220, 880, 0.6, "sine"), env_ad(n, 0.05, 0.3))


def sfx_bow_draw():
    dur = 0.4
    n = int(dur * SR)
    body = apply(noise(dur, 0.25), [0.2 + 0.8 * (i / n) for i in range(n)])
    body = apply(body, env_ad(n, 0.05, 0.5))
    creak = apply(sweep(70, 120, dur, "square"), env_ad(n, 0.08, 0.3))
    return add(gain(body, 0.55), gain(creak, 0.10))


def sfx_bow_release():
    out = silence(0.3)
    n = int(0.3 * SR)
    twang = []
    for i in range(n):
        t = i / SR
        f = 175 + 12 * math.sin(t * 55)
        twang.append(math.sin(2 * math.pi * f * t) * math.exp(-t * 14))
    thwip = apply(noise(0.08, 0.8), env_ad(int(0.08 * SR), 0.001, 0.03))
    mix_into(out, gain(twang, 0.7), 0.0)
    mix_into(out, gain(thwip, 0.55), 0.0)
    return out


def sfx_arrow_hit():
    n = int(0.15 * SR)
    thunk = apply(sweep(300, 90, 0.15), env_ad(n, 0.001, 0.05))
    knock = apply(noise(0.05, 0.4), env_ad(int(0.05 * SR), 0.001, 0.02))
    return add(gain(thunk, 0.9), gain(knock, 0.5))


def sfx_magic():
    dur = 0.5
    n = int(dur * SR)
    body = apply(sweep(400, 1050, dur), env_ad(n, 0.02, 0.2))
    shimmer = apply(noise(dur, 0.9), env_ad(n, 0.03, 0.15))
    chime = apply(tone(1320, dur, "sine"), env_ad(n, 0.05, 0.18))
    return add(add(gain(body, 0.55), gain(shimmer, 0.3)), gain(chime, 0.2))


def sfx_roar():
    dur = 1.1
    n = int(dur * SR)
    growl = []
    for i in range(n):
        t = i / SR
        f = 72 + 26 * math.sin(t * 9.0) - 18 * t
        growl.append(math.sin(2 * math.pi * f * t) * random.uniform(0.5, 1.0))
    body = apply(growl, env_ad(n, 0.05, 0.5))
    breath = apply(noise(dur, 0.3), env_ad(n, 0.05, 0.4))
    return add(gain(body, 0.9), gain(breath, 0.5))


def sfx_gameover():
    out = silence(2.6)
    seq = [(392.0, 0.0), (349.23, 0.5), (311.13, 1.0), (261.63, 1.5)]
    for f, at in seq:
        note = apply(add(tone(f, 0.9, "saw", detune=0.006), gain(tone(f / 2, 0.9, "sine"), 0.6)),
                     env_ad(int(0.9 * SR), 0.02, 0.45))
        mix_into(out, gain(note, 0.4), at)
    return out


# ---------------- MUSIC ----------------

NOTE = {"C": 0, "Cs": 1, "D": 2, "Ds": 3, "E": 4, "F": 5, "Fs": 6, "G": 7, "Gs": 8, "A": 9, "As": 10, "B": 11}


def freq(name, octave):
    semis = NOTE[name] + (octave - 4) * 12 - 9  # relative to A4
    return 440.0 * (2 ** (semis / 12.0))


def synth_note(f, dur, kind="saw", vol=1.0, decay=None):
    n = int(dur * SR)
    d = decay if decay is not None else dur * 0.9
    sig = add(tone(f, dur, kind, detune=0.004), gain(tone(f * 1.005, dur, kind), 0.5))
    return gain(apply(sig, env_ad(n, 0.01, d)), vol)


def kick(vol=1.0):
    n = int(0.22 * SR)
    return gain(apply(sweep(140, 38, 0.22), env_ad(n, 0.001, 0.09)), vol)


def snare(vol=1.0):
    n = int(0.16 * SR)
    return gain(add(apply(noise(0.16, 0.6), env_ad(n, 0.001, 0.05)),
                    gain(apply(tone(190, 0.16, "tri"), env_ad(n, 0.001, 0.04)), 0.5)), vol)


def hat(vol=1.0):
    n = int(0.05 * SR)
    return gain(apply(noise(0.05, 1.0), env_ad(n, 0.001, 0.012)), vol)


def pluck(f, dur, vol):
    """Harp/lute pluck: triangle + soft octave, fast decay."""
    n = int(dur * SR)
    sig = add(tone(f, dur, "tri"), gain(tone(f * 2.0, dur, "sine"), 0.35))
    return gain(apply(sig, env_ad(n, 0.004, dur * 0.4)), vol)


def flute(f, dur, vol):
    """Breathy flute: sine with vibrato and a slow attack."""
    n = int(dur * SR)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        ff = f * (1.0 + 0.007 * math.sin(2 * math.pi * 5.2 * t))
        ph += ff / SR
        out.append(math.sin(2 * math.pi * ph) + 0.15 * math.sin(4 * math.pi * ph))
    return gain(apply(out, env_ad(n, 0.09, dur * 0.55)), vol)


def horn(f, dur, vol):
    """Soft war horn: saw blended with triangle, slow swell."""
    n = int(dur * SR)
    sig = add(tone(f, dur, "saw", detune=0.005), gain(tone(f, dur, "tri"), 0.7))
    return gain(apply(sig, env_ad(n, 0.06, dur * 0.6)), vol)


def tom(f0, vol=1.0):
    """War drum hit."""
    n = int(0.3 * SR)
    body = apply(sweep(f0, f0 * 0.55, 0.3), env_ad(n, 0.002, 0.1))
    slap = apply(noise(0.05, 0.5), env_ad(int(0.05 * SR), 0.001, 0.015))
    return gain(add(body, gain(slap, 0.4)), vol)


def shaker(vol=1.0):
    n = int(0.06 * SR)
    return gain(apply(noise(0.06, 0.95), env_ad(n, 0.008, 0.02)), vol)


PROG = [
    (("A", 2), [("A", 3), ("C", 4), ("E", 4)]),
    (("F", 2), [("F", 3), ("A", 3), ("C", 4)]),
    (("C", 2), [("C", 3), ("E", 3), ("G", 3)]),
    (("G", 2), [("G", 3), ("B", 3), ("D", 4)]),
]


def music_menu():
    """Peaceful harp-and-flute loop in A minor, 16s."""
    total = 16.0
    out = silence(total)
    melody = [("E", 5), ("C", 5), ("G", 4), ("B", 4)]
    for ci, (bass, ch) in enumerate(PROG):
        at = ci * 4.0
        mix_into(out, pluck(freq(bass[0], bass[1]), 3.8, 0.30), at)
        arp = [ch[0], ch[1], ch[2], ch[1]] * 2
        for i, (nm, octv) in enumerate(arp):
            mix_into(out, pluck(freq(nm, octv + 1), 0.6, 0.15), at + i * 0.5)
        m = melody[ci]
        mix_into(out, flute(freq(m[0], m[1]), 3.2, 0.10), at + 0.5)
    return out


def music_build():
    """Pastoral village loop: busier plucks, flute phrases, light shaker. 16s."""
    total = 16.0
    out = silence(total)
    phrases = [[("A", 4), ("B", 4)], [("C", 5), ("A", 4)],
               [("G", 4), ("E", 4)], [("B", 4), ("D", 5)]]
    for ci, (bass, ch) in enumerate(PROG):
        at = ci * 4.0
        mix_into(out, pluck(freq(bass[0], bass[1]), 1.8, 0.28), at)
        mix_into(out, pluck(freq(bass[0], bass[1]), 1.8, 0.22), at + 2.0)
        arp = [ch[0], ch[2], ch[1], ch[2]] * 2
        for i, (nm, octv) in enumerate(arp):
            mix_into(out, pluck(freq(nm, octv + 1), 0.55, 0.15), at + i * 0.5)
            if i % 2 == 1:
                mix_into(out, shaker(0.10), at + i * 0.5)
        for pi, (nm, octv) in enumerate(phrases[ci]):
            mix_into(out, flute(freq(nm, octv), 1.5, 0.10), at + 0.5 + pi * 1.75)
    return out


def music_combat():
    """War drums and horns, 120 BPM, 8 bars = 16s."""
    beat = 0.5
    bars = 8
    total = bars * 4 * beat
    out = silence(total)
    roots = ["A", "A", "F", "F", "C", "C", "G", "G"]
    horn_line = [("A", 3), ("C", 4), ("E", 4), ("D", 4)]
    for bar in range(bars):
        at = bar * 4 * beat
        root = roots[bar]
        rf = freq(root, 2)
        # war drum pattern
        mix_into(out, tom(80, 1.0), at)
        mix_into(out, tom(135, 0.5), at + 0.75)
        mix_into(out, tom(105, 0.7), at + 1.0)
        mix_into(out, tom(80, 0.9), at + 1.5)
        for i in range(8):
            if i % 2 == 1:
                mix_into(out, shaker(0.13), at + i * 0.25)
        # marching bass plucks: root and fifth eighths
        for i in range(4):
            mix_into(out, pluck(rf, 0.45, 0.26), at + i * 0.5)
            mix_into(out, pluck(rf * 1.5, 0.4, 0.16), at + i * 0.5 + 0.25)
        # horn call every two bars
        if bar % 2 == 0:
            nm, octv = horn_line[bar // 2]
            mix_into(out, horn(freq(nm, octv), 1.7, 0.11), at + 0.1)
    return out


ALL = {
    "shoot": sfx_shoot, "turret": sfx_turret, "tesla": sfx_tesla, "hit": sfx_hit,
    "die": sfx_die, "place": sfx_place, "deny": sfx_deny, "buy": sfx_buy,
    "click": sfx_click, "wave_start": sfx_wave_start, "wave_clear": sfx_wave_clear,
    "tower_hit": sfx_tower_hit, "alarm": sfx_alarm, "hurt": sfx_hurt,
    "bow_draw": sfx_bow_draw, "bow_release": sfx_bow_release, "arrow_hit": sfx_arrow_hit,
    "magic": sfx_magic, "roar": sfx_roar,
    "respawn": sfx_respawn, "gameover": sfx_gameover,
    "music_build": music_build, "music_combat": music_combat, "music_menu": music_menu,
}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for name, fn in ALL.items():
        write_wav(name, fn())
    print("done:", len(ALL), "files")
