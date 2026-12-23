#!/usr/bin/env python3
"""Writes App/Resources/AppIcon.icon: a note page with handwriting across it.

The folder is Icon Composer's format (a JSON description and one SVG per layer), so the
system adds glass, depth and the dark, clear and tinted looks. Usage:
  python scripts/build_app_icon.py [--preview preview.html]
"""

import json
import math
import sys
from pathlib import Path

ICON = Path(__file__).resolve().parent.parent / "App/Resources/AppIcon.icon"
LIGHT = {"top": "#7B79F2", "bottom": "#4B49C4", "page": "#FFFFFF", "line": "#C8C7F6", "ink": "#FF9F1C"}
DARK = {"top": "#2A2960", "bottom": "#14132F", "page": "#E9E8FF", "line": "#A9A7E8", "ink": "#FFAB38"}
TINTED = {"page": "#8E8E93", "line": "#5A5A5F", "ink": "#FFFFFF"}

# Cubic curves of the handwriting: a start point, then three points per curve.
HANDWRITING = [
    (286, 700), (350, 560), (452, 478), (446, 588), (440, 690), (436, 742), (520, 634),
    (590, 544), (664, 486), (652, 596), (642, 700), (740, 716), (884, 540),
]  # fmt: skip


def curve_points(points, steps=60):
    result = [points[0]]
    for start in range(0, len(points) - 1, 3):
        a, b, c, d = points[start : start + 4]
        for step in range(1, steps + 1):
            t = step / steps
            u = 1 - t
            result.append(
                tuple(
                    u**3 * a[i] + 3 * u * u * t * b[i] + 3 * u * t * t * c[i] + t**3 * d[i]
                    for i in (0, 1)
                )
            )
    return result


def pen_width(t):
    """Thin where the pen lands and leaves, like real ink."""
    return 68 + 40 * t / 0.3 if t < 0.3 else 108 - 46 * (t - 0.3) / 0.7


def stroke_outline(points):
    left, right = [], []
    last = len(points) - 1
    for index, (x, y) in enumerate(points):
        x0, y0 = points[max(index - 1, 0)]
        x1, y1 = points[min(index + 1, last)]
        length = math.hypot(x1 - x0, y1 - y0) or 1
        half = pen_width(index / last) / 2
        dx, dy = -(y1 - y0) / length * half, (x1 - x0) / length * half
        left.append((x + dx, y + dy))
        right.append((x - dx, y - dy))

    def text(point):
        return f"{point[0]:.1f} {point[1]:.1f}"

    start, end = pen_width(0) / 2, pen_width(1) / 2
    return (
        "M" + "L".join(map(text, left))
        + f"A{end:.1f} {end:.1f} 0 0 0 {text(right[-1])}L"
        + "L".join(map(text, reversed(right[:-1])))
        + f"A{start:.1f} {start:.1f} 0 0 0 {text(left[0])}Z"
    )  # fmt: skip


def shapes():
    ink = [((x - 560) * 1.16 + 534, (y - 600) * 1.16 + 590) for x, y in HANDWRITING]
    tilt = 'transform="rotate(-5 512 512)"'
    return {
        "handwriting": f'<path d="{stroke_outline(curve_points(ink))}"',
        "line": f'<rect x="318" y="254" width="300" height="64" rx="32" {tilt}',
        "page": f'<rect x="222" y="142" width="580" height="740" rx="88" {tilt}',
    }


def color(value):
    parts = [int(value[i : i + 2], 16) / 255 for i in (1, 3, 5)]
    return "srgb:" + ",".join(f"{part:.5f}" for part in [*parts, 1])


def background(palette):
    return {
        "linear-gradient": [color(palette["top"]), color(palette["bottom"])],
        "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}},
    }


def layer(name, key, glass):
    return {
        "fill-specializations": [
            {"value": {"solid": color(LIGHT[key])}},
            {"appearance": "dark", "value": {"solid": color(DARK[key])}},
            {"appearance": "tinted", "value": {"solid": color(TINTED[key])}},
        ],
        "glass": glass,
        "image-name": f"{name}.svg",
        "name": name,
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
        "groups": [
            group(layer("handwriting", "ink", True)),
            group(layer("line", "line", False), layer("page", "page", True)),
        ],
        "supported-platforms": {"squares": "shared"},
    }


def svg(body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">{body}</svg>\n'


def preview():
    parts = shapes()
    html = "<body style='margin:0;background:#dfe3ea;display:flex;flex-wrap:wrap;gap:28px;padding:28px;align-items:center'>"
    for palette in (LIGHT, DARK):
        for size in (360, 180, 120, 76, 58, 40):
            body = "".join(
                f'{parts[name]} fill="{palette[key]}"/>'
                for name, key in (("page", "page"), ("line", "line"), ("handwriting", "ink"))
            )
            html += (
                f"<div style='width:{size}px;height:{size}px;border-radius:{size * 0.225}px;overflow:hidden;"
                f"background:linear-gradient({palette['top']},{palette['bottom']})'>{svg(body)}</div>"
            ).replace('width="1024" height="1024"', f'width="{size}" height="{size}"')
    return html


def main():
    assets = ICON / "Assets"
    assets.mkdir(parents=True, exist_ok=True)
    for name, shape in shapes().items():
        (assets / f"{name}.svg").write_text(svg(shape + ' fill="#000000"/>'), encoding="utf-8", newline="\n")
    text = json.dumps(description(), indent=2) + "\n"
    (ICON / "icon.json").write_text(text, encoding="utf-8", newline="\n")
    if "--preview" in sys.argv:
        Path(sys.argv[sys.argv.index("--preview") + 1]).write_text(preview(), encoding="utf-8")


if __name__ == "__main__":
    main()
