"""Trip stop-alert chimes: one stop before ('approaching') and destination arrived ('arrived').

Run from the project root:
    python tools/make_alert_sounds.py

Outputs:
  - assets/sounds/alert_approach.wav : warm 2-note Japanese train pre-announcement chime (G5 -> C6)
  - assets/sounds/alert_arrive.wav   : bright 4-note arrival chime (C5 -> E5 -> G5 -> C6 + chord bloom)
"""
import math
import wave
from array import array

RATE = 24000


def midi_hz(note):
    return 440.0 * (2.0 ** ((note - 69) / 12.0))


def bell_note(samples, at, note, duration, vol, warmth=0.22):
    """Warm electric-bell / celesta chime inspired by Japanese subway announcements."""
    start = round(at * RATE)
    length = round(duration * RATE)
    f = midi_hz(note)
    f_sub = f * 0.5
    n_total = len(samples)
    for i in range(length):
        idx = start + i
        if idx >= n_total:
            break
        t = i / RATE
        # Soft felt mallet attack (6 ms) + smooth exponential bell decay
        attack = min(1.0, t / 0.006)
        decay_main = math.exp(-t * (4.2 / max(0.35, duration)))
        decay_over = math.exp(-t * (9.5 / max(0.35, duration)))
        decay_mallet = math.exp(-t * 55.0)
        # Subtle warm vibraphone shimmer
        trem = 1.0 + 0.025 * math.sin(math.tau * 5.2 * t)
        p = math.tau * f * t
        body = (
            1.00 * math.sin(p) * decay_main
            + warmth * math.sin(math.tau * f_sub * t) * math.exp(-t * 6.0)
            + 0.28 * math.sin(p * 2.0) * decay_over
            + 0.11 * math.sin(p * 3.0) * math.exp(-t * 14.0)
            + 0.06 * math.sin(p * 4.02) * decay_mallet  # soft glass-bell attack ping
        )
        # Smooth end fade so tail never clicks
        tail = min(1.0, (length - i) / max(1, round(0.03 * RATE)))
        samples[idx] += vol * attack * trem * tail * body


def save_wav(path, samples):
    peak = max((abs(v) for v in samples), default=1.0)
    scale = 0.84 / max(peak, 1e-6)
    pcm = array('h')
    for v in samples:
        x = math.tanh(v * scale * 1.1) / math.tanh(1.1)
        pcm.append(max(-32767, min(32767, round(x * 32000))))
    with wave.open(path, 'wb') as wav:
        wav.setparams((1, 2, RATE, 0, 'NONE', ''))
        wav.writeframes(pcm.tobytes())


def make_approach():
    """One stop before / transfer: clean 2-tone Japanese train 'ding-dong' (G5 -> C6)."""
    s = [0.0] * round(1.15 * RATE)
    bell_note(s, 0.02, 79, 0.48, 0.56, warmth=0.20)  # G5
    bell_note(s, 0.28, 84, 0.82, 0.68, warmth=0.24)  # C6
    # Subtle warm harmony bloom on the second tone
    bell_note(s, 0.28, 76, 0.65, 0.16, warmth=0.10)  # E5
    save_wav('assets/sounds/alert_approach.wav', s)


def make_arrive():
    """Destination arrived: bright 4-note arrival chime (C5 -> E5 -> G5 -> C6)."""
    s = [0.0] * round(1.55 * RATE)
    bell_note(s, 0.02, 72, 0.42, 0.48, warmth=0.18)  # C5
    bell_note(s, 0.19, 76, 0.45, 0.52, warmth=0.18)  # E5
    bell_note(s, 0.36, 79, 0.50, 0.56, warmth=0.20)  # G5
    bell_note(s, 0.54, 84, 0.96, 0.72, warmth=0.26)  # C6 (main resolve)
    # Warm major chord halo on arrival
    bell_note(s, 0.55, 76, 0.82, 0.18, warmth=0.10)  # E5
    bell_note(s, 0.56, 79, 0.84, 0.16, warmth=0.10)  # G5
    bell_note(s, 0.58, 91, 0.55, 0.07, warmth=0.05)  # G6 soft sparkle
    save_wav('assets/sounds/alert_arrive.wav', s)


if __name__ == '__main__':
    make_approach()
    make_arrive()
    print('Generated alert_approach.wav and alert_arrive.wav')
