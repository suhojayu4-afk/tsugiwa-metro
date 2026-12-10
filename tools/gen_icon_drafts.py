"""App icon drafts by GPT image generation, one per idea.

  python tools/gen_icon_drafts.py   ->  docs/art/gen/icon/gpt_<n>_raw.png
"""
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace(os.sep, '/')
OUT = f'{ROOT}/docs/art/gen/icon'

PROMPT = """Use your image generation tool to create ONE image, then save the resulting PNG file to exactly this path:
{out}
(copy it there from wherever the tool stores it, replacing any old file). Do not write or change any other files. Reply with the saved path only.

Look at {ref} first (a Japanese station platform in detailed 16-bit era pixel art): use that pixel-art style, palette feeling and the same commuter train with its green stripe.

Draw a MOBILE APP ICON for a cute Japanese train-ride companion app: a SQUARE 1024x1024 picture that fills the whole square edge to edge (no rounded corners, no border, no drop shadow, no device frame - the phone rounds the corners itself). One clear, bold subject that still reads when the icon is tiny, big chunky crisp square pixels, bright friendly colours, simple background.
Idea: {idea}
- ABSOLUTELY NO text, letters, numbers, kanji or logos anywhere.
"""

IDEAS = {
    1: 'the green-striped commuter train seen head-on, big and centred, its two headlights glowing, on a plain bright sky-blue background with one soft pixel cloud.',
    2: 'a white Japanese station name board (blank, no writing) hanging in the middle with a bold green band and a big arrow pointing right to the next station, a tiny train front peeking up from the bottom edge, on a warm cream background.',
    3: 'a round white station-master cat wearing a navy cap with a gold band, smiling, holding up a small green train ticket, on a soft mint-green background.',
    4: 'a tiny sunset scene: the green-striped train arriving at a platform edge with a yellow tactile line, pink-orange sky and a low sun behind it, composed boldly so the train front is the hero.',
    5: 'a bold route line: three round station dots joined by a thick green line running diagonally, the middle dot big and glowing yellow as "the next stop", a small train front riding on the line, on a deep navy background with a few pixel stars.',
}


def job(n):
    raw = f'{OUT}/gpt_{n}_raw.png'
    if os.path.exists(raw):
        return f'have {n}'
    prompt = PROMPT.format(out=raw, ref=f'{ROOT}/docs/art/gen/stations/tokyo_day_raw.png', idea=IDEAS[n])
    for _ in range(2):
        subprocess.run(['codex', 'exec', '-m', 'gpt-6.2-sol', '-c', 'model_reasoning_effort=low', '-s', 'workspace-write',
                        '--skip-git-repo-check', '-'], input=prompt.encode('utf8'), cwd=ROOT,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=900, shell=sys.platform == 'win32')
        if os.path.exists(raw):
            return f'ok {n}'
    return f'FAILED {n}'


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    with ThreadPoolExecutor(5) as pool:
        for r in pool.map(job, IDEAS):
            print(r, flush=True)
