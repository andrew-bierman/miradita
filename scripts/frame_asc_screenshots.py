"""Cirque v1 framing for storefront slides per target, without glow or shadow."""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

root = Path(__file__).resolve().parents[1]
spec = json.loads((root / "scripts/screenshots.json").read_text())
slides_by_id = {s["id"]: s for s in spec["slides"]}
fonts = Path("/System/Library/Fonts/Supplemental")


def frame(name, target, slide):
    width, height = target["width"], target["height"]
    colors = spec["background"]["gradient"]
    ramp = Image.new("RGB", (1, len(colors)))
    for index, color in enumerate(colors):
        ramp.paste(color, (0, index, 1, index + 1))
    canvas = ramp.resize((width, height), Image.Resampling.BILINEAR)
    draw = ImageDraw.Draw(canvas)
    desktop = target["device_family"] in ("mac", "tv")
    scale = min(width, height)
    for key, position, fraction, face, color in [
        ("title", .077, .066, "Arial Bold.ttf", "white"),
        ("subtitle", .137, .033, "Arial.ttf", slide["accent"]),
    ]:
        size = round(scale * fraction)
        font = ImageFont.truetype(str(fonts / face), size)
        while draw.textlength(slide[key], font) > width * .9:
            size -= 1
            font = font.font_variant(size=size)
        draw.text((width // 2, round(height * position)), slide[key], color, font, anchor="mm")

    raw_path = Path(sys.argv[1]) / name / f"{slide['id']}.png"
    if not raw_path.is_file():
        print(f"skip {name}/{slide['id']} (no raw)")
        return
    with Image.open(raw_path) as raw:
        if not desktop and raw.size != (width, height):
            raise ValueError(f"{name}/{slide['id']} requires capture at {width}x{height}, got {raw.size}")
        screen = ImageOps.contain(raw.convert("RGB"), (int(width * .88), int(height * .75)),
                                  Image.Resampling.LANCZOS)
    x, y = (width - screen.width) // 2, round(height * .57) - screen.height // 2
    radius, edge = target["corner_radius"], target["bezel_width"]
    draw.rounded_rectangle((x-edge, y-edge, x+screen.width+edge-1, y+screen.height+edge-1),
                           radius+edge, "#0B1220", outline="#94A3B8", width=2)
    mask = Image.new("L", screen.size)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, screen.width-1, screen.height-1), radius, 255)
    canvas.paste(screen, (x, y), mask)
    output = root / "docs/app-store/screenshots" / name / slide["filename"]
    output.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output)
    print(name, canvas.size, output.name)


for name, target in spec["targets"].items():
    slide_ids = target.get("slides", [s["id"] for s in spec["slides"]])
    for sid in slide_ids:
        frame(name, target, slides_by_id[sid])
