"""Compose store screenshots from raw app captures. Art direction lives in screenshots.json.

usage: frame_asc_screenshots.py RAW_DIR [TARGET...]
"""
import io
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import resvg_py
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
SPEC = json.loads((ROOT / "scripts/screenshots.json").read_text())
PALETTE = SPEC["palette"]
FONT = "/System/Library/Fonts/SFNSRounded.ttf"
SVG = "http://www.w3.org/2000/svg"

# Per device family, as fractions of canvas width unless noted:
# headline size, subtitle size, headline top (of height), screen width, screen/bezel radius, bezel.
LAYOUT = {
    "iphone": dict(head=.108, sub=.040, top=.045, screen=.800, radius=.140, bezel=.020),
    "ipad": dict(head=.086, sub=.031, top=.040, screen=.840, radius=.022, bezel=.022),
    "mac": dict(head=.050, sub=.020, top=.055, screen=.800, radius=0, bezel=0),
    "tv": dict(head=.040, sub=.0165, top=.052, screen=.760, radius=.006, bezel=.008),
}


def font(size, weight):
    face = ImageFont.truetype(FONT, round(size))
    face.set_variation_by_name(weight)
    return face


def rounded_mask(size, radius):
    big = Image.new("L", (size[0] * 3, size[1] * 3))
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * 3, 255)
    return big.resize(size, Image.Resampling.LANCZOS)


def bird(width):
    """The canary from the approved logo, on a transparent background."""
    ET.register_namespace("", SVG)
    root = ET.parse(ROOT / "docs/branding/miradita-logo.svg").getroot()
    for group in root.findall(f"{{{SVG}}}g"):
        if group.get("id") != "canary-bird":
            # Keep definitions the bird may reference; only stop the other layers drawing.
            group.set("display", "none")
    png = resvg_py.svg_to_bytes(svg_string=ET.tostring(root, encoding="unicode"), width=2048)
    image = Image.open(io.BytesIO(bytes(png))).convert("RGBA")
    image = image.crop(image.getbbox())
    return image.resize((width, round(width * image.height / image.width)), Image.Resampling.LANCZOS)


def headline(canvas, slide, layout):
    """Draws the two headline lines and subtitle; returns the y below them."""
    width, height = canvas.size
    draw = ImageDraw.Draw(canvas)
    wide = width > height
    lines = [" ".join(slide["headline"])] if wide else slide["headline"]
    size = width * layout["head"]
    face = font(size, "Heavy")
    y = height * layout["top"]
    if wide:
        first, second = slide["headline"]
        total = draw.textlength(f"{first} {second}", face)
        x = (width - total) / 2
        draw.text((x, y), first + " ", PALETTE["headline"], face, anchor="la")
        draw.text((x + draw.textlength(first + " ", face), y), second, PALETTE["accent"], face, anchor="la")
        y += size * 1.3
    else:
        for index, line in enumerate(lines):
            if draw.textlength(line, face) > width * .9:
                raise ValueError(f"headline too long: {line}")
            draw.text((width / 2, y), line, PALETTE["accent" if index else "headline"], face, anchor="ma")
            y += size * 1.08
        y += size * .22
    sub = width * layout["sub"]
    face = font(sub, "Medium")
    if draw.textlength(slide["sub"], face) > width * .92:
        raise ValueError(f"subtitle too long: {slide['sub']}")
    draw.text((width / 2, y), slide["sub"], PALETTE["sub"], face, anchor="ma")
    return y + sub * 1.25


def device(screen, layout, canvas_width, family):
    radius = round(canvas_width * layout["radius"])
    bezel = round(canvas_width * layout["bezel"])
    screen = screen.convert("RGBA")
    if family == "iphone":
        # The simulator omits the Dynamic Island from captures.
        w, h = round(screen.width * .29), round(screen.width * .085)
        ImageDraw.Draw(screen).rounded_rectangle(
            ((screen.width - w) // 2, round(screen.width * .033), (screen.width + w) // 2,
             round(screen.width * .033) + h), h // 2, "#000000")
    body = Image.new("RGBA", (screen.width + bezel * 2, screen.height + bezel * 2))
    rim = max(3, bezel // 6)
    body.paste(PALETTE["rim"], (0, 0), rounded_mask(body.size, radius + bezel))
    inner = (body.width - rim * 2, body.height - rim * 2)
    body.paste(PALETTE["bezel"], (rim, rim), rounded_mask(inner, radius + bezel - rim))
    body.paste(screen, (bezel, bezel), rounded_mask(screen.size, radius))
    return body


def shadow(canvas, layer, xy):
    blur = round(canvas.width * .022)
    alpha = Image.new("L", canvas.size)
    alpha.paste(layer.getchannel("A"), (xy[0], xy[1] + blur // 2))
    alpha = alpha.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: round(v * .55))
    canvas.paste("#12031A", (0, 0), alpha)


def compose(name, target, index, scene, raw_root, out_root):
    width, height, family = target["width"], target["height"], target["family"]
    path = raw_root / name / f"{scene}.png"
    if not path.is_file():
        raise FileNotFoundError(path)
    layout = LAYOUT[family]
    slide = SPEC["slides"][scene]
    canvas = Image.new("RGB", (width, height), PALETTE["field"])
    text_bottom = headline(canvas, slide, layout)
    with Image.open(path) as raw:
        raw = raw.convert("RGBA")
        if family != "mac" and raw.size != (width, height):
            raise ValueError(f"{name}/{scene} requires capture at {width}x{height}, got {raw.size}")
        hero = index == 0
        top = text_bottom + height * (.075 if hero and family in ("iphone", "ipad") else .022)
        limit_w = width * layout["screen"]
        limit_h = height - top - height * .028 - 2 * width * layout["bezel"]
        scale = min(limit_w / raw.width, limit_h / raw.height)
        screen = raw.resize((round(raw.width * scale), round(raw.height * scale)), Image.Resampling.LANCZOS)
    layer = screen if family == "mac" else device(screen, layout, width, family)
    xy = ((width - layer.width) // 2, round(top))
    shadow(canvas, layer, xy)
    canvas.paste(layer, xy, layer)
    if hero and family in ("iphone", "ipad"):
        # The canary from the icon perches on the first slide's device.
        art = bird(round(width * (.17 if family == "iphone" else .12)))
        canvas.paste(art, (xy[0] + round(layer.width * .70), xy[1] - art.height + round(art.height * .06)), art)
    out = out_root / name / f"{index + 1:02d}-{scene}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out, optimize=True)
    print(out.relative_to(out_root), canvas.size)


def main():
    raw_root = Path(sys.argv[1])
    out_root = ROOT / "docs/app-store/screenshots"
    for name in sys.argv[2:] or SPEC["targets"]:
        target = SPEC["targets"][name]
        for stale in (out_root / name).glob("*.png"):
            stale.unlink()
        for index, scene in enumerate(target["slides"]):
            compose(name, target, index, scene, raw_root, out_root)


if __name__ == "__main__":
    main()
