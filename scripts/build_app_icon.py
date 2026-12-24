#!/usr/bin/env python3
"""Writes App/Resources/AppIcon.icon: an open book that is also the nib of a pen.

The folder is Icon Composer's format (a JSON description and one SVG per layer), so the
system adds glass, depth and the dark, clear and tinted looks. The hole and the slit are
cut out of the pages, not painted over them, so they stay open in every look. Usage:
  python scripts/build_app_icon.py [--preview preview.html]
"""

import json
import sys
from pathlib import Path

ICON = Path(__file__).resolve().parent.parent / "App/Resources/AppIcon.icon"
LIGHT = {"top": "#2FB39C", "bottom": "#0B6E63", "left": "#FFFFFF", "right": "#CDEFE7", "back": "#8AD6C6"}
DARK = {"top": "#12332E", "bottom": "#071513", "left": "#A6EBDD", "right": "#35B09C", "back": "#1F6156"}
TINTED = {"left": "#FFFFFF", "right": "#C2C2C7", "back": "#77777C"}
NAMES = {"left": "page-left", "right": "page-right", "back": "pages-behind"}

# The left half on a 1024 canvas; the right half is its mirror image.
# From the spine along the top of the page, down its side to the tip, then up the slit
# and round the hole.
PAGE = (
    "M512 346 C468 276 384 226 276 226 C224 226 188 262 188 314 L188 500 "
    "C188 604 262 640 334 690 C420 750 474 814 510 894 "
    "L496 595.5 A52 52 0 0 1 512 494 Z"
)
# The next page of the book, seen above the first. It ends above the hole.
BEHIND = "M512 262 C468 194 392 146 296 146 C250 146 214 172 206 214 L206 440 L512 440 Z"


def shapes():
    # Moved up a little: the shape is heavy at the top, light at the tip.
    place = 'transform="translate(0 -4)"'
    mirror = 'transform="matrix(-1 0 0 1 1024 -4)"'
    return {
        "left": f'<path {place} d="{PAGE}"/>',
        "right": f'<path {mirror} d="{PAGE}"/>',
        "back": f'<path {place} d="{BEHIND}"/><path {mirror} d="{BEHIND}"/>',
    }


def color(value):
    parts = [int(value[i : i + 2], 16) / 255 for i in (1, 3, 5)]
    return "srgb:" + ",".join(f"{part:.5f}" for part in [*parts, 1])


def background(palette):
    return {
        "linear-gradient": [color(palette["top"]), color(palette["bottom"])],
        "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}},
    }


def layer(key):
    return {
        "fill-specializations": [
            {"value": {"solid": color(LIGHT[key])}},
            {"appearance": "dark", "value": {"solid": color(DARK[key])}},
            {"appearance": "tinted", "value": {"solid": color(TINTED[key])}},
        ],
        "glass": True,
        "image-name": f"{NAMES[key]}.svg",
        "name": NAMES[key],
    }


def group(*layers):
    return {
        "layers": list(layers),
        "shadow": {"kind": "neutral", "opacity": 0.5},
        "specular": True,
        "translucency": {"enabled": False, "value": 0.5},
    }


def description():
    return {
        "fill-specializations": [
            {"value": background(LIGHT)},
            {"appearance": "dark", "value": background(DARK)},
        ],
        # The first group is in front.
        "groups": [group(layer("left"), layer("right")), group(layer("back"))],
        "supported-platforms": {"squares": "shared"},
    }


def svg(body, fill="#000000", size=1024):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="{size}" height="{size}">'
        f'<g fill="{fill}">{body}</g></svg>\n'
    )


def preview():
    parts = shapes()
    grey = {**TINTED, "top": "#1C1C1E", "bottom": "#000000"}
    html = "<body style='margin:0;background:#dfe3ea;display:flex;flex-wrap:wrap;gap:28px;padding:28px;align-items:center'>"
    for palette in (LIGHT, DARK, grey):
        for size in (300, 180, 120, 76, 58, 40, 29):
            layers = "".join(
                f"<div style='position:absolute;inset:0'>{svg(parts[key], palette[key], size)}</div>"
                for key in ("back", "right", "left")
            )
            html += (
                f"<div style='position:relative;width:{size}px;height:{size}px;border-radius:{size * 0.225}px;"
                f"overflow:hidden;background:linear-gradient({palette['top']},{palette['bottom']})'>{layers}</div>"
            )
    return html


def main():
    assets = ICON / "Assets"
    assets.mkdir(parents=True, exist_ok=True)
    for old in assets.glob("*.svg"):
        old.unlink()
    for key, shape in shapes().items():
        (assets / f"{NAMES[key]}.svg").write_text(svg(shape), encoding="utf-8", newline="\n")
    text = json.dumps(description(), indent=2) + "\n"
    (ICON / "icon.json").write_text(text, encoding="utf-8", newline="\n")
    if "--preview" in sys.argv:
        Path(sys.argv[sys.argv.index("--preview") + 1]).write_text(preview(), encoding="utf-8")


if __name__ == "__main__":
    main()
