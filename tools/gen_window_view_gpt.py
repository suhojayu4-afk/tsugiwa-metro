"""Art for the shots looking out of the train's window when a tracking starts
(lib/features/trip/widgets/tracking_intro.dart), drawn by GPT image generation
(codex exec):

  inside_evening           the inside of the car, the glass in flat magenta
  inside_day, _night       the same picture relit
  platform_day             a platform seen from the train, on magenta
  platform_evening, _night the same picture relit
  platform_ug              an underground platform, a full picture
  express_lead             a passing express, its band in flat green, on magenta
  signal                   a signal by the track, its lamps out, on magenta

Raw pictures go to docs/art/gen/window_view/{name}_raw.png; existing ones are
skipped. Then tools/cut_window_view.py makes assets/art/window/*.webp.

  python tools/gen_window_view_gpt.py [--jobs 4] [--only name ...]
"""
import argparse
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
RAW = f'{ROOT}/docs/art/gen/window_view'
MODEL = 'gpt-6.2-sol'
HEAD = """Use your image generation tool to create ONE image, then save the resulting PNG file to exactly this path:
{out}
(copy it there from wherever the tool stores it). Do not write or change any other files. Reply with the saved path only.

"""
STYLE = f"""Look first at {RAW}/inside_evening_raw.png (inside a train at sunset) and at {ROOT}/docs/art/gen/stations/tokyo_day_raw.png. Draw in exactly that premium late-90s pixel art style, like a key scene of a Japanese animated film: crisp square pixels of the same size, thin dark outlines, hue-shifted shading with violet shadows and cream light, a rich but limited palette.

"""
RULES = """
- Landscape 1536x1024.
- ABSOLUTELY NO text, letters, numbers or logos.
"""
MAGENTA = """- Plain flat solid MAGENTA (#FF00FF) background wherever nothing is drawn: no sky, no scenery. Crisp edges against it: no glow, no fringe, no shadow on it. No magenta or pink in the picture itself."""
RELIGHT = """Edit the picture {src} : keep the drawing, the composition and every outline EXACTLY where it is, pixel for pixel, same size (1536x1024), same pixel art style. Everything that is flat MAGENTA (#FF00FF) stays the same flat MAGENTA with the same crisp edges. Change ONLY the light and the colours:
{light}
No text, no new objects."""
FLAT = 'a flat SIDE VIEW seen straight from the front, no vanishing point'

PLATFORM = HEAD + STYLE + """Draw an open-air Japanese station PLATFORM as seen from the window of a train standing at it: """ + FLAT + """.
- The picture is used as a band: everything lies between 20 and 70 percent of the height; above it only plain roof underside continues, below it only plain platform floor and edge.
- At the top of the band the lit underside of a canopy with steel beams and two long fluorescent lamps, right across the picture. Two slim steel pillars. At the bottom of the band the platform floor with a yellow tactile strip, right across.
- On the platform, large and detailed (a standing adult is about 36 percent of the picture height): in the middle a hanging or standing STATION NAME BOARD, wide, completely BLANK plain white with a thin blue band along its bottom (no writing at all, seen straight on, its white area about 22 percent of the picture width, nobody and nothing in front of it); a bench with one seated old man reading, a vending machine with drinks, a schoolgirl standing with a bag and one hand raised in a small wave, an office worker with a briefcase.
- Behind them only a low railing; between and above the people the background is open: magenta.
- Bright clear DAYTIME light, cool soft shade below the canopy.
""" + MAGENTA + RULES
PLATFORM_UG = HEAD + STYLE + """Draw an UNDERGROUND Japanese subway station PLATFORM as seen from the window of a train standing at it: """ + FLAT + """.
- The picture is used as a band: everything lies between 20 and 70 percent of the height; above it only plain ceiling continues, below it only plain platform floor and edge.
- A cream tiled wall across the whole picture with one horizontal teal band, two tiled pillars, a bright ceiling with long fluorescent lamps at the top of the band; the platform floor with a yellow tactile strip at the bottom of the band.
- On the platform, large and detailed (a standing adult is about 36 percent of the picture height): in the middle on the wall a wide STATION NAME BOARD, completely BLANK plain white with a thin blue band along its bottom (no writing at all, its white area about 22 percent of the picture width, nobody and nothing in front of it); a bench with one seated old man reading, a vending machine with drinks, a schoolgirl standing with a bag and one hand raised in a small wave, an office worker with a briefcase; framed posters with only pictures.
- Warm clean artificial light, violet shadows. The picture is completely filled (no magenta).
""" + RULES
EXPRESS = HEAD + STYLE + """Draw the side of a modern Japanese LIMITED EXPRESS train, very close, as it is seen from the window of a train on the next track: """ + FLAT + """. {what}
- The train's side fills the band between 26 and 68 percent of the height exactly: its roof edge at 26 percent, the bottom of its body at 64 percent, dark bogies and equipment to 68 percent. The same heights at the left and the right edge of the picture.
- Creamy white smooth body with fine panel lines; large wide passenger windows with dark frames, warm yellow light inside, passengers sitting in reclining seats seen through them.
- One broad horizontal BAND below the windows along the whole side, painted plain flat pure GREEN (#00FF00), no shading on it at all; no other green anywhere.
""" + MAGENTA + RULES

SIGNAL = HEAD + STYLE + """Draw ONE Japanese railway colour-light SIGNAL standing by the track, seen straight from the front: a tall dark navy-black backboard with rounded ends holding exactly THREE large round lamps one above the other, each with a deep black hood above it, a thin pale rim round the backboard, small bolts, on a galvanised steel post with a small ladder and a relay box low on the post.
- All three lamps are OFF: dark grey glass with only a tiny reflection.
- It is centred, the backboard about 45 percent of the picture height and in the upper part; the post runs down out of the bottom edge.
""" + MAGENTA + RULES

LIGHT = {
    'inside_day': """- a bright clear DAY: neutral white daylight comes in from outside, soft sky-blue shadows inside, the walls light cream and pale grey, steel looks like clean silver, the seat is fresh green with bright sun patches, the ceiling lamps are off (pale grey-white), the woman's coat is light beige, her hair brown with a soft light rim. No orange or violet tint any more.""",
    'inside_night': """- deep NIGHT outside: the car is lit only from its own ceiling lamps, which glow warm white; the walls are dim warm grey with deep blue-violet shadows, steel shows small warm highlights and blue edges, the seat is deep dark green without sun patches, the woman has a soft warm light from above and a faint cool blue rim from the window. Quiet, cosy, a little melancholic. No sunset orange any more.""",
    'platform_evening': """- SUNSET: warm orange-gold light from low on the side, long violet-blue shadows below the canopy, the lamps already glow warm, the vending machine glows.""",
    'platform_night': """- NIGHT: the platform is lit by its fluorescent lamps and the bright glowing vending machine; everything else sinks into deep blue-violet; people have warm light from above and blue shadows. The name board stays bright white.""",
}


def prompts():
    p = {
        'platform_day': PLATFORM,
        'platform_ug': PLATFORM_UG,
        'express_lead': EXPRESS.replace('{what}', 'It is the LEADING car: at the RIGHT end its streamlined, sloping nose with the cab window and a lit headlight, ending at about 90 percent of the width; the car runs out of the picture at the left edge.'),
        'signal': SIGNAL,
    }
    for n, light in LIGHT.items():
        src = f'{RAW}/{"inside_evening" if n.startswith("inside") else "platform_day"}_raw.png'
        p[n] = HEAD + RELIGHT.replace('{src}', src).replace('{light}', light)
    return p


def job(name, prompt):
    raw = f'{RAW}/{name}_raw.png'
    if not os.path.exists(raw):
        for _ in range(2):
            subprocess.run(['codex', 'exec', '-m', MODEL, '-c', 'model_reasoning_effort=low', '-s', 'workspace-write',
                            '--skip-git-repo-check', '-'], input=prompt.replace('{out}', raw).encode('utf8'), cwd=RAW,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=400, shell=sys.platform == 'win32')
            if os.path.exists(raw):
                break
    return f'{"ok" if os.path.exists(raw) else "FAILED"} {name}'


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--jobs', type=int, default=4)
    ap.add_argument('--only', nargs='*')
    a = ap.parse_args()
    todo = {n: q for n, q in prompts().items() if not a.only or n in a.only}
    # The platform's other lights are redrawn from its day picture.
    late = [n for n in todo if n in ('platform_evening', 'platform_night')]
    for batch in ([n for n in todo if n not in late], late):
        with ThreadPoolExecutor(a.jobs) as pool:
            for line in pool.map(lambda n: job(n, todo[n]), batch):
                print(line, flush=True)
