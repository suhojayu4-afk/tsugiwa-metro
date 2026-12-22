"""Original station-slot spin & win sounds, synced to StationSlotSheet's animation.

Run from the project root:
    python tools/make_slot_cues.py

Timeline in lib/features/my_room/station_slot_sheet.dart:
  - 0.000s .. 0.320s : lever pulls down (Curves.easeInCubic) -> heavyImpact at 0.320s
  - 0.320s .. 0.410s : 90ms hold at bottom
  - 0.410s           : lever springs back & reels launch with Cubic(0.15, 0.6, 0.25, 1.05)
  - Normal stops     : 1.310s (900ms), 1.760s (1350ms), 2.210s (1800ms)
  - AUTO stops       : 0.790s (380ms), 0.960s (550ms),  1.130s (720ms)
  - SKIP stop        : 0.410s (instant snap)
"""
import math
import random
import wave
from array import array

RATE = 24000
LEVER_END = 0.320
SPIN_START = 0.410


def cubic_stop(u):
    """Exact Flutter Cubic(0.15, 0.6, 0.25, 1.05)."""
    if u <= 0.0:
        return 0.0
    if u >= 1.0:
        return 1.0
    lo, hi = 0.0, 1.0
    for _ in range(36):
        s = 0.5 * (lo + hi)
        x = 3.0 * (1.0 - s) ** 2 * s * 0.15 + 3.0 * (1.0 - s) * s ** 2 * 0.25 + s ** 3
        if x < u:
            lo = s
        else:
            hi = s
    s = 0.5 * (lo + hi)
    return 3.0 * (1.0 - s) ** 2 * s * 0.6 + 3.0 * (1.0 - s) * s ** 2 * 1.05 + s ** 3


def midi_hz(note):
    return 440.0 * (2.0 ** ((note - 69) / 12.0))


class Buffer:
    def __init__(self, seconds):
        self.n = round(seconds * RATE)
        self.s = [0.0] * self.n
        self.rng = random.Random(20261216)

    def add(self, idx, val):
        if 0 <= idx < self.n:
            self.s[idx] += val

    def noise_burst(self, at, duration, f_low, f_high, vol, decay=3.0):
        """Simple 1-pole band-limited noise transient."""
        start = round(at * RATE)
        length = max(1, round(duration * RATE))
        lp_a = min(1.0, math.tau * f_high / RATE)
        hp_a = min(1.0, math.tau * f_low / RATE)
        lp = 0.0
        hp_in = 0.0
        hp_out = 0.0
        for i in range(length):
            t = i / length
            env = min(1.0, i / max(1, round(0.0015 * RATE))) * ((1.0 - t) ** decay)
            x = self.rng.uniform(-1.0, 1.0)
            lp += lp_a * (x - lp)
            hp_out = (1.0 - hp_a) * (hp_out + lp - hp_in)
            hp_in = lp
            self.add(start + i, hp_out * env * vol)

    def sweep(self, at, duration, f0, f1, vol, wave_kind='sine', decay=2.0):
        start = round(at * RATE)
        length = max(1, round(duration * RATE))
        phase = 0.0
        for i in range(length):
            frac = i / length
            freq = f0 * ((f1 / f0) ** frac)
            phase += math.tau * freq / RATE
            env = min(1.0, i / max(1, round(0.002 * RATE))) * ((1.0 - frac) ** decay)
            if wave_kind == 'tri':
                p = (phase / math.tau) % 1.0
                v = 4.0 * abs(p - 0.5) - 1.0
            elif wave_kind == 'pulse':
                p = (phase / math.tau) % 1.0
                v = 1.0 if p < 0.25 else -0.45
            else:
                v = math.sin(phase)
            self.add(start + i, v * env * vol)

    def chime(self, at, note, duration, vol, bright=0.25):
        start = round(at * RATE)
        length = max(1, round(duration * RATE))
        freq = midi_hz(note)
        for i in range(length):
            t = i / RATE
            frac = i / length
            env = min(1.0, t * 260.0) * ((1.0 - frac) ** 2.2)
            p = math.tau * freq * t
            v = math.sin(p) + bright * math.sin(p * 2.0) + (bright * 0.45) * math.sin(p * 3.0)
            self.add(start + i, v * env * vol)

    def lever_pull(self):
        """0.000s -> 0.320s instant grab + mechanical ratchet pull + KA-CHAK bottom latch."""
        # Immediate tactile grab click at t=0.004s so tap feels zero-latency
        self.noise_burst(0.004, 0.014, 1600, 5400, 0.26, decay=2.6)
        self.sweep(0.004, 0.018, 820.0, 520.0, 0.18, 'tri', decay=2.2)
        # 6 ratchet clicks accelerating smoothly across 0.05s -> 0.29s
        for k in range(1, 7):
            u = (k / 6.5) ** 0.72
            at = 0.035 + u * (LEVER_END - 0.060)
            pitch = 980.0 + k * 145.0
            self.sweep(at, 0.016, pitch, pitch * 0.70, 0.22, 'tri', decay=2.1)
            self.noise_burst(at, 0.014, 1500, 5200, 0.24, decay=2.6)
        # KA-CHAK at 0.320s (heavyImpact)
        self.sweep(LEVER_END, 0.055, 170.0, 56.0, 0.44, 'sine', decay=2.0)
        self.sweep(LEVER_END, 0.024, 1500.0, 760.0, 0.25, 'tri', decay=2.3)
        self.noise_burst(LEVER_END, 0.028, 1200, 5800, 0.36, decay=2.5)
        # Tiny mechanical latch settle click 22ms later
        self.noise_burst(LEVER_END + 0.022, 0.014, 2000, 6200, 0.16, decay=2.8)

    def spring_launch(self):
        """0.410s lever spring-back release & reels engaging."""
        self.sweep(SPIN_START, 0.070, 260.0, 880.0, 0.28, 'tri', decay=1.7)
        self.noise_burst(SPIN_START, 0.030, 1100, 4800, 0.30, decay=2.1)

    def reel_tick(self, at, reel_idx, speed_norm, vol=1.0):
        """Crisp tactile slot-reel flapper click + arcade pip."""
        base_f = [1520.0, 1780.0, 2060.0][reel_idx] * (0.90 + 0.22 * speed_norm)
        # Mechanical reel tooth click
        self.noise_burst(at, 0.013, 1400, 5800, 0.38 * vol, decay=2.5)
        # Crisp arcade reel pip (clearly audible spinning motion)
        self.sweep(at, 0.022, base_f, base_f * 0.58, 0.34 * vol, 'tri', decay=2.1)
        # Warm drum tooth body
        self.sweep(at, 0.016, 390.0 + reel_idx * 55.0, 185.0, 0.18 * vol, 'sine', decay=1.9)

    def reel_stop(self, at, reel_idx):
        """Satisfying mechanical brake THUNK + rising lock chime (D5, F#5, A5)."""
        notes = [74, 78, 81]  # D5, F#5, A5
        # Solid cabinet thunk matching mediumImpact + jolt
        self.sweep(at, 0.065, 190.0 + reel_idx * 18.0, 58.0, 0.48, 'sine', decay=1.8)
        self.noise_burst(at, 0.024, 900, 4600, 0.34, decay=2.6)
        # Metallic mechanical latch click
        self.sweep(at, 0.020, 2100.0 + reel_idx * 220.0, 1100.0, 0.20, 'tri', decay=2.4)
        # Clean rising confirmation chime
        dur = 0.16 if reel_idx < 2 else 0.22
        self.chime(at + 0.004, notes[reel_idx], dur, 0.24 if reel_idx < 2 else 0.28, bright=0.30)
        if reel_idx == 2:
            self.chime(at + 0.020, 86, 0.18, 0.12, bright=0.22)  # subtle D6 sparkle on final lock

    def save(self, path):
        # Soft limiter + normalize to crisp, consistent loudness (~0.84 peak)
        peak = max((abs(v) for v in self.s), default=1.0)
        scale = 0.84 / max(peak, 1e-6)
        pcm = array('h')
        for v in self.s:
            x = math.tanh(v * scale * 1.15) / math.tanh(1.15)
            pcm.append(max(-32767, min(32767, round(x * 32000))))
        with wave.open(path, 'wb') as wav:
            wav.setparams((1, 2, RATE, 0, 'NONE', ''))
            wav.writeframes(pcm.tobytes())


def render_spin(path, durations, turns, groove=True):
    """Render a full slot spin synced to exact reel durations and Cubic curve."""
    total_end = SPIN_START + durations[-1]
    buf = Buffer(total_end + 0.24)
    buf.lever_pull()
    buf.spring_launch()

    # Collect exact symbol-crossing ticks from all 3 reels
    raw_ticks = []
    for reel_idx, (dur, dist) in enumerate(zip(durations, turns)):
        last_cell = 0
        steps = int(dur * 2000)  # 0.5ms resolution
        prev_y = 0.0
        for step in range(1, steps + 1):
            u = step / steps
            y = cubic_stop(u)
            vel = max(0.0, (y - prev_y) * 2000.0 * dist / dur)
            prev_y = y
            cell = int(y * dist)
            if cell > last_cell:
                t = SPIN_START + u * dur
                speed_norm = min(1.0, vel / 35.0)
                raw_ticks.append((t, reel_idx, speed_norm, 1.0))
                last_cell = cell
        # Subtle decelerating detent ticks during final settle before lock
        if dur >= 0.8:
            for frac, v_scale in [(0.86, 0.72), (0.93, 0.58)]:
                raw_ticks.append((SPIN_START + dur * frac, reel_idx, 0.12, v_scale))

    # Merge overly dense simultaneous ticks so the spin stays crisp (dr-r-r-r!)
    raw_ticks.sort(key=lambda x: x[0])
    last_t = -1.0
    min_gap = 0.032 if len(durations) == 3 and durations[0] >= 0.8 else 0.025
    for t, reel_idx, speed_norm, tick_scale in raw_ticks:
        # Never clutter right on top of a reel stop
        if any(abs(t - (SPIN_START + d)) < 0.030 for d in durations):
            continue
        if t - last_t < min_gap:
            continue
        last_t = t
        # Later single-reel deceleration clicks stand out clearly
        active_reels = sum(1 for d in durations if t < SPIN_START + d)
        vol = (0.78 if active_reels == 3 else (0.90 if active_reels == 2 else 1.05)) * tick_scale
        buf.reel_tick(t, reel_idx, speed_norm, vol=vol)

    # Subtle continuous mechanical drum whirr tied to active reel speed
    whirr_lp = 0.0
    whirr_hp_in = 0.0
    whirr_hp_out = 0.0
    lp_a = math.tau * 2600.0 / RATE
    hp_a = math.tau * 450.0 / RATE
    start_i = round(SPIN_START * RATE)
    end_i = round(total_end * RATE)
    phase_motor = 0.0
    for i in range(start_i, end_i):
        t = i / RATE
        speed_sum = 0.0
        for dur, dist in zip(durations, turns):
            if t < SPIN_START + dur:
                u = (t - SPIN_START) / dur
                # Smooth speed envelope: fast launch, gentle taper to 0 at stop
                sp = max(0.0, (1.0 - u) ** 1.15)
                speed_sum += sp
        if speed_sum <= 0.001:
            continue
        x = buf.rng.uniform(-1.0, 1.0)
        whirr_lp += lp_a * (x - whirr_lp)
        whirr_hp_out = (1.0 - hp_a) * (whirr_hp_out + whirr_lp - whirr_hp_in)
        whirr_hp_in = whirr_lp
        # Subtle flutter modulation (reel drum ribs whirring past)
        motor_hz = 28.0 + 20.0 * min(2.0, speed_sum)
        phase_motor += math.tau * motor_hz / RATE
        mod = 0.60 + 0.40 * math.sin(phase_motor)
        env_in = min(1.0, (t - SPIN_START) / 0.025)
        buf.add(i, whirr_hp_out * 0.13 * min(1.5, speed_sum * 0.65) * mod * env_in)

    # Light retro arcade pulse bass groove underneath (D major, matches slot_win)
    if groove:
        beat = 0.1125  # 16 steps over 1.80s (exact sync to 0.41s -> 2.21s!)
        arp = [74, 78, 81, 86, 81, 78, 76, 81, 74, 78, 81, 85, 83, 81, 78, 81]
        bass = [50, 57, 55, 57, 50, 54, 55, 57]
        steps = int((total_end - SPIN_START) / beat)
        for step in range(steps):
            at = SPIN_START + step * beat
            if at + 0.04 >= total_end:
                break
            # Gentle staccato retro blip underneath the reel clicks
            buf.sweep(at, beat * 0.72, midi_hz(arp[step % len(arp)]), midi_hz(arp[step % len(arp)]),
                      0.075, 'pulse', decay=2.4)
            if step % 2 == 0:
                bnote = bass[(step // 2) % len(bass)]
                buf.sweep(at, beat * 1.45, midi_hz(bnote), midi_hz(bnote), 0.10, 'tri', decay=2.0)

    # Exact 1-2-3 mechanical reel stops!
    for reel_idx, dur in enumerate(durations):
        buf.reel_stop(SPIN_START + dur, reel_idx)

    buf.save(path)


def render_skip(path):
    """SKIP mode: lever pull (0..0.32s), quick zip, crisp triple-lock at 0.410s."""
    buf = Buffer(0.66)
    buf.lever_pull()
    # Tiny fast zip right before the instant snap
    buf.sweep(0.355, 0.052, 320.0, 1180.0, 0.16, 'tri', decay=1.4)
    buf.reel_tick(0.370, 0, 1.0, vol=0.7)
    buf.reel_tick(0.390, 1, 1.0, vol=0.8)
    # Crisp lock at 0.410s
    buf.reel_stop(SPIN_START, 2)
    buf.save(path)


def render_win(path):
    """Bright arcade jackpot / prize fanfare in D major."""
    beat = 0.118
    phrase = [74, 78, 81, 86, 85, 81, 86, 0, 90, 93]
    bass = [50, 54, 57, 62, 50]
    buf = Buffer(len(phrase) * beat + 0.55)
    # Crisp coin sparkle burst at start
    buf.chime(0.0, 98, 0.10, 0.14, bright=0.35)
    for step, note in enumerate(phrase):
        at = step * beat
        if note:
            dur = beat * (2.6 if step == len(phrase) - 1 else 1.55)
            buf.chime(at, note, dur, 0.30, bright=0.30)
            buf.sweep(at, dur * 0.65, midi_hz(note), midi_hz(note), 0.08, 'pulse', decay=2.2)
            buf.chime(at + beat * 0.5, note + 12, beat * 1.1, 0.065, bright=0.20)
        if step % 2 == 0:
            bn = bass[(step // 2) % len(bass)]
            buf.sweep(at, beat * 1.9, midi_hz(bn), midi_hz(bn), 0.18, 'tri', decay=1.8)
    # Final sparkly D major chord shimmer
    end_at = (len(phrase) - 1) * beat
    for n, d in [(86, 0.42), (90, 0.44), (93, 0.48)]:
        buf.chime(end_at + 0.02, n, d, 0.12, bright=0.30)
    buf.save(path)


if __name__ == '__main__':
    render_spin('assets/sounds/slot_spin.wav', [0.90, 1.35, 1.80], [18, 24, 30], groove=True)
    render_spin('assets/sounds/slot_spin_auto.wav', [0.38, 0.55, 0.72], [18, 24, 30], groove=False)
    render_skip('assets/sounds/slot_spin_skip.wav')
    render_win('assets/sounds/slot_win.wav')
    print('Generated slot_spin.wav, slot_spin_auto.wav, slot_spin_skip.wav, slot_win.wav')
