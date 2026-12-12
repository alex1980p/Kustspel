# Syntetiserar byns ljud -> audio/sfx/village/*.wav (44,1 kHz mono). Byt gärna ut dem mot riktiga
# inspelningar med samma filnamn (wav), så används de direkt.
#   cheer_0..3.wav      hejarop från en publikgrupp: applåder, "woo!", visslingar
#   finish_cheer.wav    jublet vid målgången (större, längre, med två konfettismällar)
#   crowd_ambience.wav  sorl i byn (sömlös loop)
#   splash.wav          plasket när åkaren landar i vattnet
#
# Kör med Blenders python (har numpy):
#   /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 tools/make_village_sfx.py
import os, wave
import numpy as np

R = 44100
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "audio", "sfx", "village")
rng = np.random.default_rng(5)

VOWELS = {   # formanter (Hz) och bandbredd – a, e, o, u (woo), ä (yeah)
    "a": [(800, 80), (1200, 90), (2500, 120)],
    "e": [(450, 70), (1900, 100), (2600, 120)],
    "o": [(450, 70), (800, 80), (2400, 120)],
    "u": [(330, 60), (850, 80), (2300, 120)],
    "ä": [(650, 80), (1700, 100), (2550, 120)],
}


def T(d):
    return np.arange(int(R * d)) / R


def spec_filter(x, curve_fn):
    """Filtrera i frekvensplanet: curve_fn(frekvenser) -> förstärkning."""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / R)
    return np.fft.irfft(X * curve_fn(f), n)


def band(f, lo, hi, slope=2.0):
    g = np.ones_like(f)
    with np.errstate(divide="ignore"):
        g *= 1 / (1 + (np.maximum(lo, 1) / np.maximum(f, 1)) ** (2 * slope))
        g *= 1 / (1 + (f / hi) ** (2 * slope))
    return g


def lp(x, fc, slope=2.0):
    return spec_filter(x, lambda f: 1 / (1 + (f / fc) ** (2 * slope)))


def place(buf, x, at, gain=1.0):
    i = int(R * at)
    if i >= len(buf) or i + len(x) <= 0:
        return
    a = max(0, -i)
    m = min(len(x), len(buf) - i)
    buf[i + a:i + m] += x[a:m] * gain


def reverb(x, t60=0.7, wet=0.25, pre=0.012):
    n = int(R * t60)
    ir = rng.uniform(-1, 1, n) * np.exp(-np.arange(n) / R * 6.9 / t60)
    ir = lp(ir, 3500)
    ir = np.concatenate([np.zeros(int(R * pre)), ir])
    ir /= np.sqrt(np.sum(ir ** 2))
    L = len(x) + len(ir)
    y = np.fft.irfft(np.fft.rfft(x, L) * np.fft.rfft(ir, L), L)[:len(x)]
    return x * (1 - wet) + y * wet * 1.4


def save(name, x, peak=0.9):
    x = x - np.mean(x)
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "w") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(R)
        f.writeframes((np.clip(x, -1, 1) * 32000).astype("<i2").tobytes())
    return name


def loopify(x, fade):
    f = int(R * fade)
    head, body, tail = x[:f], x[f:-f], x[-f:]
    w = np.sin(np.linspace(0, np.pi / 2, f)) ** 2
    return np.concatenate([body, tail * (1 - w) + head * w])


# ------------------------------------------------------------------ applåder

CLAPS = []
for _ in range(48):
    d = 0.07
    t = T(d)
    n = rng.uniform(-1, 1, len(t)) * np.exp(-t / rng.uniform(0.005, 0.011)) * np.clip(t / 0.0004, 0, 1)
    fc = rng.uniform(900, 2300)
    c = spec_filter(n, lambda f, fc=fc: band(f, fc * 0.45, fc * 2.2, 1.2) + 0.35 * band(f, 250, 600, 1.0))
    CLAPS.append(c / np.max(np.abs(c)))


def applause(dur, people, env_fn, dist=0.0):
    y = np.zeros(int(R * dur))
    for _ in range(people):
        rate = rng.uniform(3.4, 5.6)
        start = rng.uniform(0.0, 0.35)
        stop = dur - rng.uniform(0.0, dur * 0.35)
        amp = rng.uniform(0.25, 1.0) * (1 - dist * rng.uniform(0.3, 0.8))
        clap = CLAPS[rng.integers(len(CLAPS))]
        t = start
        while t < stop:
            place(y, clap, t, amp * env_fn(t / dur) * rng.uniform(0.7, 1.0))
            t += 1 / rate * rng.uniform(0.85, 1.15)
    return y


# ------------------------------------------------------------------ röster

def voice(dur, f0, contour, vowel, breath=0.08):
    """En röst: glottispulser (övertoner) genom vokalens formanter; contour(u) -> tonhöjdsfaktor."""
    t = T(dur)
    u = t / dur
    f = f0 * contour(u) * (1 + 0.012 * np.sin(2 * np.pi * rng.uniform(4.5, 6.5) * t))
    ph = 2 * np.pi * np.cumsum(f) / R
    src = np.zeros_like(t)
    for k in range(1, 28):
        src += np.sin(k * ph) / k ** 1.15 * (k * f0 < 5000)
    src += rng.uniform(-1, 1, len(t)) * breath
    forms = VOWELS[vowel]

    def curve(fr):
        g = np.zeros_like(fr)
        for (F, B), a in zip(forms, (1.0, 0.6, 0.25)):
            g += a / (1 + ((fr - F) / (B * 0.8)) ** 2)
        return g + 0.01
    y = spec_filter(src, curve)
    env = np.clip(u / 0.12, 0, 1) * np.clip((1 - u) / 0.3, 0, 1) ** 1.3
    return y * env / (np.max(np.abs(y)) + 1e-9)


def whistle(dur, kind):
    t = T(dur)
    u = t / dur
    if kind == "wolf":     # tvåtonsvissling: upp, sedan ner
        a, b = np.clip(u / 0.4, 0, 1), np.clip((u - 0.4) / 0.6, 0, 1)
        f = np.where(u < 0.4, 2000 + 1500 * a ** 0.7, 3300 - 1700 * b ** 1.4)
        env = np.where(u < 0.4, np.sin(np.pi * a) ** 0.6, np.sin(np.pi * b) ** 0.5) * 0.9
    else:                  # lång fingervissling med lite vibrato
        f = 2900 + 250 * u + 60 * np.sin(2 * np.pi * 7 * t)
        env = np.clip(u / 0.05, 0, 1) * np.clip((1 - u) / 0.15, 0, 1)
    ph = 2 * np.pi * np.cumsum(f) / R
    y = np.sin(ph) + 0.04 * rng.uniform(-1, 1, len(t))
    return y * env


def cheer_voices(y, n, t0, t1, scale=1.0):
    words = [("u", lambda u: 1 + 0.45 * np.sin(np.pi * min(1, 1) * u) * u), ("ä", lambda u: 1 + 0.3 * u - 0.35 * u ** 3),
             ("e", lambda u: 1.0 + 0.25 * np.sin(np.pi * u)), ("a", lambda u: 1.1 - 0.2 * u), ("o", lambda u: 1 + 0.5 * u * (1 - u))]
    for _ in range(n):
        vowel, contour = words[rng.integers(len(words))]
        f0 = rng.uniform(150, 330) if rng.random() < 0.6 else rng.uniform(240, 420)
        d = rng.uniform(0.35, 1.1)
        place(y, voice(d, f0, contour, vowel), rng.uniform(t0, t1), rng.uniform(0.12, 0.3) * scale)


# ------------------------------------------------------------------ ljuden

def make_cheer(v):
    dur = 3.2
    env = lambda u: np.clip(u / 0.08, 0, 1) ** 0.7 * (1 - u) ** 0.8
    y = applause(dur, int(rng.integers(18, 28)), env)
    cheer_voices(y, int(rng.integers(5, 9)), 0.0, 1.0)
    for _ in range(int(rng.integers(1, 3))):
        place(y, whistle(rng.uniform(0.5, 0.9), "wolf" if rng.random() < 0.5 else "long"), rng.uniform(0.1, 1.0), 0.14)
    y = reverb(lp(y, 7000), 0.6, 0.22)
    return save("cheer_%d" % v, y)


def make_finish():
    dur = 6.5
    env = lambda u: np.clip(u / 0.05, 0, 1) ** 0.6 * (1 - u) ** 0.6
    y = applause(dur, 70, env)
    cheer_voices(y, 26, 0.0, 2.6, 1.2)
    cheer_voices(y, 10, 2.0, 4.5, 0.8)
    for _ in range(4):
        place(y, whistle(rng.uniform(0.6, 1.1), "wolf" if rng.random() < 0.5 else "long"), rng.uniform(0.2, 2.5), 0.12)
    # Två konfettismällar (partypoppers) precis i början.
    for at in (0.0, 0.07):
        d = 0.12
        t = T(d)
        pop = rng.uniform(-1, 1, len(t)) * np.exp(-t / 0.012) * np.clip(t / 0.0005, 0, 1)
        pop = spec_filter(pop, lambda f: band(f, 400, 6000, 1.0))
        place(y, pop / np.max(np.abs(pop)), at, 1.2)
    y = reverb(lp(y, 7500), 0.9, 0.25)
    return save("finish_cheer", y)


def make_ambience():
    dur = 12.0
    y = np.zeros(int(R * dur))
    # Sorl: många röster som pratar i stavelser (olika vokaler, 4–6 stavelser i sekunden).
    for _ in range(30):
        t = rng.uniform(-1.0, 0.0)
        f0 = rng.uniform(110, 260)
        amp = rng.uniform(0.3, 1.0)
        while t < dur:
            if rng.random() < 0.18:
                t += rng.uniform(0.4, 1.6)             # paus mellan meningar
                continue
            d = rng.uniform(0.09, 0.24)
            vowel = list(VOWELS)[rng.integers(len(VOWELS))]
            c = rng.uniform(-0.1, 0.12)
            place(y, voice(d, f0 * rng.uniform(0.92, 1.1), lambda u, c=c: 1 + c * u, vowel, 0.15), t, amp * 0.25)
            t += d * rng.uniform(0.9, 1.25)
    y = lp(y, 1600)                                       # på avstånd: dovt
    # Enstaka skratt och applåder längre bort.
    for _ in range(5):
        at = rng.uniform(0.5, dur - 2.5)
        ap = applause(1.6, int(rng.integers(3, 8)), lambda u: np.sin(np.pi * u), dist=0.8)
        place(y, lp(ap, 2500), at, 0.25)
    y = reverb(y, 1.0, 0.35)
    return save("crowd_ambience", loopify(y, 1.2), 0.75)


def make_splash():
    dur = 1.8
    y = np.zeros(int(R * dur))
    t = T(dur)
    n = rng.uniform(-1, 1, len(t))
    # Nedslaget: brett smäll + ett tungt "whump" av vattnet som trycks undan.
    place(y, lp(n[:int(R * 0.1)] * np.exp(-T(0.1) / 0.012), 6000), 0.0, 0.9)
    wd = 0.5
    wt = T(wd)
    whump = np.sin(2 * np.pi * np.cumsum(70 + 60 * np.exp(-wt / 0.04)) / R) * np.exp(-wt / 0.11)
    place(y, whump, 0.0, 0.3)
    place(y, lp(rng.uniform(-1, 1, len(wt)), 260) * np.exp(-wt / 0.12) * 3.0, 0.0, 0.3)
    # Själva plasket: brus som sveper nedåt i frekvens och klingar av.
    sd = 0.9
    st = T(sd)
    hi = spec_filter(rng.uniform(-1, 1, len(st)), lambda f: band(f, 1800, 9000, 1.2)) * np.exp(-st / 0.09)
    mid = spec_filter(rng.uniform(-1, 1, len(st)), lambda f: band(f, 500, 2600, 1.2)) * np.exp(-st / 0.22) * np.clip(st / 0.01, 0, 1)
    low = spec_filter(rng.uniform(-1, 1, len(st)), lambda f: band(f, 150, 700, 1.2)) * np.exp(-st / 0.35) * np.clip(st / 0.03, 0, 1)
    place(y, hi * 1.0 + mid * 1.8 + low * 1.0, 0.004)
    # Bubblor (Minnaert): korta sinustoner som stiger, tätt i början.
    for k in range(40):
        at = 0.03 + rng.exponential(0.22)
        if at > dur - 0.2:
            continue
        f0 = rng.uniform(450, 2400)
        bd = rng.uniform(0.02, 0.07)
        bt = T(bd)
        fr = f0 * (1 + 0.8 * bt / bd)
        b = np.sin(2 * np.pi * np.cumsum(fr) / R) * np.exp(-bt / (bd * 0.35)) * np.clip(bt / 0.002, 0, 1)
        place(y, b, at, rng.uniform(0.08, 0.3) * np.exp(-at / 0.6))
    # Droppar som faller tillbaka.
    for k in range(25):
        at = rng.uniform(0.35, 1.5)
        f0 = rng.uniform(1500, 4200)
        bd = 0.02
        bt = T(bd)
        b = np.sin(2 * np.pi * np.cumsum(f0 * (1 + 1.2 * bt / bd)) / R) * np.exp(-bt / 0.006)
        place(y, b, at, rng.uniform(0.04, 0.12))
    y = reverb(y, 0.5, 0.18)
    return save("splash", y)


if __name__ == "__main__":
    made = [make_cheer(v) for v in range(4)]
    made += [make_finish(), make_ambience(), make_splash()]
    print(len(made), "ljud ->", OUT)
