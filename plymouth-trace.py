#!/usr/bin/env -S uv run --quiet --with fonttools --with pillow --with numpy python3
"""Plymouth heading trace: a hairline that draws each letter's outline, letter
after letter, before the solid heading fades in over it.

  plymouth-trace.py OUT NAME TEXT [FRAMES]

Reads OUT/NAME.png, the solid heading gen-plymouth.sh rendered, and leaves it
as it is. Writes OUT/trace-NAME-<i>.png for i in 0..FRAMES-1, on that image's
canvas grown by PAD on every side, so swiss.script places them at the
heading's position minus PAD. Each letter is shifted onto the heading's own
letter (the old render applied kerning pairs), so the trace ends exactly on
the ink that fades in over it.
"""
import math
import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image

from fontTools.pens.perimeterPen import PerimeterPen
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.t1Lib import T1Font

# Omarchy 4.6 removed gsfonts; Ghostscript keeps the same URW Nimbus Sans as Type 1
FONT = "/usr/share/ghostscript/Resource/Font/NimbusSans-Bold"
SIZE = 230          # px, as gen-plymouth.sh's -pointsize 230 at 72 dpi
TRACKING = -9       # px between letters, as its -kerning -9
FG = "#cacccc"
STROKE = 2.0        # hairline at the 1800px reference
PAD = 4             # trace canvas margin around the heading's ink box
LETTER = 0.62       # share of the run one letter takes to close its outline


def glyph_paths(text):
    gs = T1Font(FONT).getGlyphSet()
    s = SIZE / 1000
    asc = SIZE
    x = 0.0
    letters = []
    for ch in text:
        g = gs["space" if ch.isspace() else ch]
        rec = RecordingPen()
        g.draw(TransformPen(rec, (s, 0, 0, -s, x, asc)))
        if not ch.isspace():
            contours, cur = [], []
            for op in rec.value:
                cur.append(op)
                if op[0] in ("closePath", "endPath"):
                    contours.append(cur)
                    cur = []
            letter = []
            for c in contours:
                svgpen, per = SVGPathPen(None), PerimeterPen()
                for op, args in c:
                    getattr(svgpen, op)(*args)
                    getattr(per, op)(*args)
                letter.append((svgpen.getCommands(), per.value))
            letters.append(letter)
        x += g.width * s + TRACKING
    return letters, math.ceil(x + SIZE), math.ceil(asc + SIZE)


def ease(p):
    return 4 * p * p * p if p < 0.5 else 1 - (-2 * p + 2) ** 3 / 2


def svg(w, h, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
            f'viewBox="0 0 {w} {h}">{body}</svg>')


def render(svg_text, png, tmp):
    src = os.path.join(tmp, "f.svg")
    with open(src, "w") as f:
        f.write(svg_text)
    subprocess.run(["rsvg-convert", "-o", png, src], check=True)


def alpha(png):
    return np.asarray(Image.open(png).convert("RGBA"), dtype=np.float32)[..., 3] / 255


def fill_svg(w, h, contours, dx=0):
    paths = "".join(f'<path d="{c}"/>' for c, _ in contours)
    return svg(w, h, f'<g fill="{FG}" transform="translate({dx},0)">{paths}</g>')


def overlap(a, ref, x, y):
    hr, wr = ref.shape
    win = a[y:y + hr, x:x + wr]
    if win.shape != ref.shape:
        return -1
    return float(np.minimum(win, ref).sum())


def main(out, name, text, frames=40):
    frames = int(frames)
    letters, w, h = glyph_paths(text)
    ref = alpha(os.path.join(out, f"{name}.png"))
    hr, wr = ref.shape
    with tempfile.TemporaryDirectory() as tmp:
        full = os.path.join(tmp, "fill.png")
        render(fill_svg(w, h, [c for cs in letters for c in cs]), full, tmp)
        a = alpha(full)
        ys, xs = np.nonzero(a > 0.02)
        bx, by = int(xs.min()), int(ys.min())
        # The heading's top-left: the first letter sits where it always did
        first = os.path.join(tmp, "l.png")
        render(fill_svg(w, h, letters[0]), first, tmp)
        l0 = alpha(first)
        ox, oy = max(((overlap(l0, ref, bx + dx, by + dy), bx + dx, by + dy)
                      for dx in range(-3, 4) for dy in range(-3, 4)))[1:]
        shifts = []
        for contours in letters:
            render(fill_svg(w, h, contours), first, tmp)
            li = alpha(first)
            best = max((overlap(li, ref, ox - dx, oy), dx) for dx in range(-20, 21))
            shifts.append(best[1])
        crop = f"{wr + 2 * PAD}x{hr + 2 * PAD}+{ox - PAD}+{oy - PAD}"

        n = len(letters)
        lag = (1 - LETTER) / max(1, n - 1)
        for f in range(frames):
            t = f / (frames - 1)
            body = []
            for i, contours in enumerate(letters):
                p = min(1.0, max(0.0, (t - i * lag) / LETTER))
                if p <= 0:
                    continue
                p = ease(p)
                body.append(f'<g transform="translate({shifts[i]},0)">')
                for c, length in contours:
                    dash = "" if p >= 1 else f' stroke-dasharray="{p * length:.2f} {length * 2:.2f}"'
                    body.append(f'<path d="{c}"{dash}/>')
                body.append("</g>")
            g = (f'<g fill="none" stroke="{FG}" stroke-width="{STROKE}" '
                 f'stroke-linecap="round" stroke-linejoin="round">{"".join(body)}</g>')
            frame = os.path.join(tmp, "frame.png")
            render(svg(w, h, g), frame, tmp)
            subprocess.run(["magick", frame, "-crop", crop, "+repage",
                            "-define", "png:color-type=6",
                            os.path.join(out, f"trace-{name}-{f}.png")], check=True)
    print(f"{name}: {wr}x{hr}, letter shifts {shifts}, {frames} frames, pad {PAD}")


if __name__ == "__main__":
    main(*sys.argv[1:])
