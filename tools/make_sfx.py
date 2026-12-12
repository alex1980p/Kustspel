# Syntetiserar fotbromsen, stoppet och kroppens glid -> audio/sfx/*.wav (44,1 kHz mono).
# (Landningar och nedslag är riktiga inspelningar: audio/sfx/real.)
# Fysikaliskt inspirerat: modalsyntes (lönnträdäck, truckar av aluminium/stål, polyuretanhjul),
# filtrerat brus för asfalt/grip/kläder och korn-modulering för skrapljud.
#
# Kör med Blenders python (har numpy):
#   /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 tools/make_sfx.py
import os, wave
import numpy as np

R = 44100
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "audio", "sfx")
rng = np.random.default_rng(11)


# ------------------------------------------------------------------ byggstenar

def T(d):
    return np.arange(int(R * d)) / R


def N(d):
    return rng.uniform(-1.0, 1.0, int(R * d))


def biquad(x, kind, f, q=0.707):
    w = 2 * np.pi * f / R
    a = np.sin(w) / (2 * q)
    c = np.cos(w)
    if kind == "lp":
        b0, b1, b2 = (1 - c) / 2, 1 - c, (1 - c) / 2
    elif kind == "hp":
        b0, b1, b2 = (1 + c) / 2, -(1 + c), (1 + c) / 2
    else:  # bandpass, 0 dB topp
        b0, b1, b2 = a, 0.0, -a
    a0, a1, a2 = 1 + a, -2 * c, 1 - a
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    y = np.zeros_like(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, xi in enumerate(x):
        yi = b0 * xi + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, xi, y1, yi
        y[i] = yi
    return y


def lp(x, f, q=0.707): return biquad(x, "lp", f, q)
def hp(x, f, q=0.707): return biquad(x, "hp", f, q)
def bp(x, f, q=1.0): return biquad(x, "bp", f, q)


def env_exp(d, tau, attack=0.0005):
    t = T(d)
    e = np.exp(-t / tau)
    if attack > 0:
        e *= np.clip(t / attack, 0, 1)
    return e


def modal(d, modes, soft=0.0004, jitter=0.03):
    """modes: [(frekvens, avklingning tau, styrka)] – dämpade sinusar, mjukad anslag."""
    t = T(d)
    y = np.zeros_like(t)
    for f, tau, a in modes:
        f *= 1 + rng.uniform(-jitter, jitter)
        y += a * np.exp(-t / tau) * np.sin(2 * np.pi * f * t + rng.uniform(0, np.pi))
    if soft > 0:   # anslagets mjukhet: kort fönster = hårt material
        k = np.hanning(max(3, int(R * soft)))
        y = np.convolve(y, k / k.sum(), mode="full")[: len(t)]
    return y


def thump(d, f0, tau, drop=0.35, drop_tau=0.012):
    """Lågt duns med tonhöjdsfall (kroppsvikt genom bussningar, kropp mot mark)."""
    t = T(d)
    f = f0 * (1 + drop * np.exp(-t / drop_tau))
    ph = 2 * np.pi * np.cumsum(f) / R
    return np.sin(ph) * np.exp(-t / tau) * np.clip(t / 0.0015, 0, 1)


def grain(d, rate, smooth=0.004, lo=0.15):
    """Ojämn ytstruktur: ny nivå `rate` gånger/s, mjukt utjämnad."""
    n = int(R * d)
    out = np.zeros(n)
    i = 0
    while i < n:
        step = max(1, int(R / rate * rng.uniform(0.5, 1.5)))
        out[i:i + step] = lo + (1 - lo) * rng.random() ** 1.5
        i += step
    y = np.zeros(n)
    s = out[0]
    for j in range(n):
        s += (out[j] - s) * smooth
        y[j] = s
    return y


def place(buf, x, at, gain=1.0):
    i = int(R * at)
    if i >= len(buf):
        return
    m = min(len(x), len(buf) - i)
    buf[i:i + m] += x[:m] * gain


def loopify(x, fade):
    """Gör en sömlös loop: slutet tonas över i början."""
    f = int(R * fade)
    head, body, tail = x[:f], x[f:-f], x[-f:]
    w = np.sin(np.linspace(0, np.pi / 2, f)) ** 2
    return np.concatenate([body, tail * (1 - w) + head * w])


def save(name, x, peak=0.9):
    x = x - np.mean(x)
    fade = min(len(x) // 4, int(R * 0.004))
    x[-fade:] *= np.linspace(1, 0, fade)
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "w") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(R)
        f.writeframes((np.clip(x, -1, 1) * 32000).astype("<i2").tobytes())
    return name


# ------------------------------------------------------------------ material

def deck(d, tau=0.06, bright=1.0, amp=1.0):
    """Lönndäck med grip: tydliga låga böjmoder, kort klang (fötter och grip dämpar)."""
    base = [(132, 0.9, 1.0), (305, 0.75, 0.8), (520, 0.6, 0.65), (790, 0.5, 0.5), (1130, 0.38, 0.35 * bright),
            (1540, 0.3, 0.25 * bright), (2050, 0.22, 0.15 * bright)]
    return amp * modal(d, [(f * rng.uniform(0.95, 1.05), tau * k, a) for f, k, a in base], soft=0.00035)


def truck(d, tau=0.035, amp=1.0):
    """Truckar/baseplate: ojämna metalliska deltoner, snabbt dämpade av bussningarna."""
    base = [(1870, 1.0, 0.7), (2930, 0.8, 0.9), (4310, 0.6, 0.6), (5980, 0.45, 0.4), (7650, 0.35, 0.25)]
    return amp * modal(d, [(f * rng.uniform(0.96, 1.04), tau * k, a) for f, k, a in base], soft=0.00015)


def click(d, tau, f_hp=1500, amp=1.0):
    return amp * hp(N(d) * env_exp(d, tau, 0.0002), f_hp)


def asphalt_grit(d, tau, amp=1.0):
    return amp * bp(N(d), 3500, 0.8) * env_exp(d, tau, 0.001) * grain(d, 300, 0.05, 0.3)


# ------------------------------------------------------------------ ljuden

def make_brake_loop():
    """Fotbroms: skosula mot asfalt – sträv 'schhhrrr' med ojämnt grepp (stick-slip)."""
    d = 3.6
    n = N(d)
    g = grain(d, 35, 0.003, 0.35)
    body = bp(n, 1100, 0.6) * 1.0 + bp(n, 2600, 0.9) * 0.6 + hp(n, 5000) * 0.15
    # Stick-slip: gummit hugger och släpper ~90–140 gånger i sekunden.
    t = T(d)
    rate = 110 + 25 * np.sin(2 * np.pi * 0.7 * t) + 10 * np.sin(2 * np.pi * 1.9 * t)
    ph = 2 * np.pi * np.cumsum(rate) / R
    chatter = lp(np.maximum(np.sin(ph), 0) ** 6 * N(d), 1600) * (0.3 + 0.7 * grain(d, 6, 0.0005, 0.2))
    rumble = lp(n, 160, 0.9) * 3.0
    y = body * g + chatter * 1.4 + rumble * (0.5 + 0.5 * g)
    return save("brake_loop", loopify(y, 0.5), 0.8)


def make_stop(v):
    """Stannar: skrapet tar slut, foten sätts upp på brädan, truckarna sätter sig."""
    d = 0.9
    y = np.zeros(int(R * d))
    sd = 0.32
    u = np.linspace(0, 1, int(R * sd))
    n = N(sd)
    scrape = (bp(n, 1000, 0.6) + bp(n, 2400, 0.9) * 0.5) * grain(sd, 25, 0.004, 0.3) * (1 - u) ** 1.6
    place(y, scrape, 0.0, 0.9)
    at = sd + rng.uniform(0.05, 0.12)
    place(y, lp(N(0.05) * env_exp(0.05, 0.008), 700), at, 0.8)           # skon på grippen
    place(y, deck(0.25, tau=0.04, bright=0.5, amp=0.3), at)
    place(y, thump(0.2, 85, 0.05, 0.3), at, 0.45)
    place(y, truck(0.12, 0.025, 0.12), at + 0.004)
    return save("stop_%d" % v, y)


def make_slide_loop():
    """Kropp/kläder som glider på asfalten: mjukare och dovare än fotbromsen."""
    d = 3.6
    n = N(d)
    g = grain(d, 18, 0.002, 0.3)
    y = lp((bp(n, 650, 0.6) + bp(n, 1500, 0.8) * 0.25) * g, 2200) + lp(n, 200, 0.8) * 2.0 * (0.4 + 0.6 * g)
    return save("slide_loop", loopify(y, 0.5), 0.8)


if __name__ == "__main__":
    # Landningar och nedslag är riktiga inspelningar (audio/sfx/real, se scripts/player_sounds.gd).
    made = []
    for v in range(2):
        made.append(make_stop(v))
    made.append(make_brake_loop())
    made.append(make_slide_loop())
    print(len(made), "ljud ->", OUT)
