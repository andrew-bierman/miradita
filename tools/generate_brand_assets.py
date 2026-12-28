#!/usr/bin/env python3
"""Generate Apple launcher artwork from the approved SVG and a catalog manifest."""
import argparse
import copy
from dataclasses import dataclass
from io import BytesIO
import json
from pathlib import Path
import re
import tempfile
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw, ImageFont
import resvg_py

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / 'docs/branding/assets.json'
SCRATCH = ROOT / '.build/BrandingAssets'
SVG = 'http://www.w3.org/2000/svg'
ET.register_namespace('', SVG)
INFO = {'author': 'xcode', 'version': 1}
GROUPS = ('background', 'dashboard-m', 'canary-bird')


def load_manifest(path=MANIFEST):
    return json.loads(Path(path).read_text())


def fragment_references(root):
    references = set()
    for element in root.iter():
        for key, value in element.attrib.items():
            references.update(re.findall(r'url\(#([^\)]+)\)', value))
            if key.rsplit('}', 1)[-1] == 'href' and value.startswith('#'):
                references.add(value[1:])
    return references


def missing_fragments(root):
    return fragment_references(root) - {element.get('id') for element in root.iter()}


def composed_svg(master, composition, size, groups=None):
    original = ET.parse(master).getroot()
    width, height = size
    selected = GROUPS if groups is None else groups
    root = ET.Element(f'{{{SVG}}}svg', {
        'width': str(width), 'height': str(height), 'viewBox': f'0 0 {width} {height}',
    })
    for child in original:
        if child.tag.rsplit('}', 1)[-1] in ('title', 'desc', 'defs'):
            root.append(copy.deepcopy(child))
    defs = root.find(f'{{{SVG}}}defs')
    artboard_width = float(original.get('viewBox').split()[2])
    scale = min(width, height) * composition['scale'] / artboard_width
    offset_x = (width - artboard_width * scale) / 2
    offset_y = (height - artboard_width * scale) / 2
    artwork = ET.Element(f'{{{SVG}}}g', {
        'transform': f'translate({offset_x:g} {offset_y:g}) scale({scale:.12g})',
    })
    for group in original.findall(f'{{{SVG}}}g'):
        if group.get('id') not in selected:
            continue
        layer = copy.deepcopy(group)
        # The approved master calls both a gradient and a path 'wing'. Keep the
        # gradient identifier; only disambiguate the unreferenced drawing path.
        for element in layer.iter(f'{{{SVG}}}path'):
            if element.get('id') == 'wing':
                element.set('id', 'wing-artwork')
        if group.get('id') == 'background' and composition['background'] == 'full-bleed':
            rectangle = layer.find(f'{{{SVG}}}rect')
            rectangle.set('width', str(width))
            rectangle.set('height', str(height))
            rectangle.set('rx', '0')
            if 'background_fill' in composition:
                rectangle.set('fill', composition['background_fill'])
            root.append(layer)
        else:
            artwork.append(layer)
    root.append(artwork)
    # A retained clipPath uses the bird's body even when only the panels/background
    # are visible. Resolve it as a definition, without drawing an extra bird.
    original_ids = {element.get('id'): element for element in original.iter() if element.get('id')}
    while missing := missing_fragments(root):
        if missing - original_ids.keys():
            raise ValueError(f'Unresolved SVG fragments: {sorted(missing - original_ids.keys())}')
        for identifier in sorted(missing):
            defs.append(copy.deepcopy(original_ids[identifier]))
    return ET.tostring(root, encoding='unicode')


def render_image(document, opaque, grayscale=False):
    png = resvg_py.svg_to_bytes(svg_string=document, skip_system_fonts=True)
    image = Image.open(BytesIO(png)).convert('RGBA')
    if opaque:
        if image.getchannel('A').getextrema() != (255, 255):
            raise ValueError('Opaque composition contains transparent pixels')
        image = image.convert('RGB')
        return image.convert('L').convert('RGB') if grayscale else image
    if grayscale:
        gray = image.convert('L')
        return Image.merge('RGBA', (gray, gray, gray, image.getchannel('A')))
    return image


@dataclass(frozen=True)
class ImageSpec:
    size: tuple
    composition: str
    groups: tuple | None = None

    def opaque(self, manifest):
        return (self.groups is None or 'background' in self.groups) and manifest['compositions'][self.composition]['background'] == 'full-bleed'


def catalog_plan(manifest):
    files = {}

    def contents(path, **fields):
        files[path / 'Contents.json'] = {'info': INFO, **fields}

    def stack(path, definition):
        extension = definition.get('layer_extension', 'imagestacklayer')
        contents(path, layers=[{'filename': f'{layer["name"]}.{extension}'} for layer in definition['layers']])
        for layer in definition['layers']:
            layer_path = path / f'{layer["name"]}.{extension}'
            contents(layer_path, **layer.get('contents', {}))
            images_path = layer_path / 'Content.imageset'
            images = []
            for scale in definition['scales']:
                filename = f'{layer["name"]}@{scale}x.png'
                entry = {'filename': filename, 'idiom': definition['idiom']}
                if definition.get('scale_field', True):
                    entry['scale'] = f'{scale}x'
                images.append(entry)
                files[images_path / filename] = ImageSpec(tuple(value * scale for value in definition['size']), definition['composition'], (layer['group'],))
            contents(images_path, images=images)

    for catalog in manifest['catalogs']:
        if not catalog.get('enabled', True):
            continue
        path = Path(catalog['path'])
        if catalog['kind'] == 'appiconset':
            images = []
            for slot in catalog['images']:
                images.append({key: value for key, value in slot.items() if key != 'composition'})
                scale = int(slot.get('scale', '1x')[:-1])
                size = tuple(int(value) * scale for value in slot['size'].split('x'))
                files[path / slot['filename']] = ImageSpec(size, slot['composition'])
            contents(path, images=images)
        elif catalog['kind'] == 'stack':
            stack(path, catalog)
        elif catalog['kind'] == 'brandassets':
            assets = []
            for definition in catalog['stacks']:
                filename = definition['name'] + '.imagestack'
                assets.append({'filename': filename, 'idiom': 'tv', 'role': 'primary-app-icon', 'size': 'x'.join(map(str, definition['size']))})
                stack(path / filename, definition)
            for definition in catalog['imagesets']:
                filename = definition['name'] + '.imageset'
                assets.append({'filename': filename, 'idiom': 'tv', 'role': definition['role'], 'size': 'x'.join(map(str, definition['size']))})
                images_path = path / filename
                images = []
                for scale in definition['scales']:
                    filename = f'Perch@{scale}x.png'
                    images.append({'filename': filename, 'idiom': 'tv', 'scale': f'{scale}x'})
                    files[images_path / filename] = ImageSpec(tuple(value * scale for value in definition['size']), definition['composition'])
                contents(images_path, images=images)
            contents(path, assets=assets)
        else:
            raise ValueError(f'Unknown catalog kind: {catalog["kind"]}')
    return files


def generate(manifest, output_root):
    master = ROOT / manifest['source']
    for relative, specification in catalog_plan(manifest).items():
        destination = Path(output_root) / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(specification, ImageSpec):
            composition = manifest['compositions'][specification.composition]
            document = composed_svg(master, composition, specification.size, specification.groups)
            render_image(document, specification.opaque(manifest), grayscale=composition.get('grayscale', False)).save(destination, format='PNG')
        else:
            destination.write_text(json.dumps(specification, indent=2, sort_keys=True) + '\n')


def validate(manifest, output_root):
    problems = []
    output_root = Path(output_root)
    for relative, specification in catalog_plan(manifest).items():
        path = output_root / relative
        if not path.is_file():
            problems.append(f'Missing: {relative}')
            continue
        if isinstance(specification, ImageSpec):
            try:
                with Image.open(path) as image:
                    if image.size != specification.size:
                        problems.append(f'Incorrect dimensions: {relative}: {image.size}, expected {specification.size}')
                    alpha = image.convert('RGBA').getchannel('A')
                    if specification.opaque(manifest):
                        if image.mode != 'RGB' or alpha.getextrema() != (255, 255):
                            problems.append(f'Expected opaque RGB: {relative}')
                    elif image.mode != 'RGBA' or alpha.getextrema() != (0, 255):
                        problems.append(f'Expected visible RGBA artwork with transparent pixels: {relative}')
            except OSError as error:
                problems.append(f'Invalid image: {relative}: {error}')
        else:
            try:
                contents = json.loads(path.read_text())
                for field in ('images', 'layers', 'assets'):
                    for item in contents.get(field, []):
                        filename = item.get('filename')
                        if filename and not (path.parent / filename).exists():
                            problems.append(f'Missing reference: {relative}: {filename}')
            except (OSError, ValueError) as error:
                problems.append(f'Invalid catalog: {relative}: {error}')
    return problems


def images_match(actual, expected):
    if actual.read_bytes() == expected.read_bytes():
        return True
    try:
        with Image.open(actual) as actual_image, Image.open(expected) as expected_image:
            return (actual_image.mode, actual_image.size, actual_image.tobytes()) == (
                expected_image.mode, expected_image.size, expected_image.tobytes()
            )
    except OSError:
        return False


def check(manifest, output_root, scratch_root=SCRATCH):
    scratch_root = Path(scratch_root)
    scratch_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='check-', dir=scratch_root) as temporary:
        generated = Path(temporary)
        generate(manifest, generated)
        differences = []
        plan = catalog_plan(manifest)
        for relative, specification in plan.items():
            actual = Path(output_root) / relative
            expected_file = generated / relative
            if not actual.is_file():
                differences.append(f'Missing: {relative}')
            elif isinstance(specification, ImageSpec):
                if not images_match(actual, expected_file):
                    differences.append(f'Changed: {relative}')
            elif actual.read_bytes() != expected_file.read_bytes():
                differences.append(f'Changed: {relative}')
        expected = {str(path) for path in plan}
        for catalog in manifest['catalogs']:
            if catalog.get('enabled', True):
                for path in (Path(output_root) / catalog['path']).rglob('*'):
                    if path.is_file() and str(path.relative_to(output_root)) not in expected:
                        differences.append(f'Unexpected: {path.relative_to(output_root)}')
        return differences + validate(manifest, output_root)


def contact_sheet(manifest, destination):
    previews = manifest['previews']
    tile_width, tile_height = 520, 370
    sheet = Image.new('RGB', (tile_width * 2, tile_height * ((len(previews) + 1) // 2)), '#e8e8ec')
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default(size=18)
    master = ROOT / manifest['source']
    for index, preview in enumerate(previews):
        x, y = (index % 2) * tile_width, (index // 2) * tile_height
        draw.text((x + 20, y + 14), preview['label'], font=font, fill='#241b26')
        composition = manifest['compositions'][preview['composition']]
        groups = preview.get('groups')
        specification = ImageSpec(tuple(preview['size']), preview['composition'], groups)
        opaque = specification.opaque(manifest)
        image = render_image(composed_svg(master, composition, specification.size, groups), opaque, grayscale=composition.get('grayscale', False)).convert('RGBA')
        if preview.get('mask') == 'circle':
            mask = Image.new('L', image.size)
            ImageDraw.Draw(mask).ellipse((0, 0, image.width - 1, image.height - 1), fill=255)
            image.putalpha(mask)
        image.thumbnail((480, 300), Image.Resampling.LANCZOS)
        left, top = x + (tile_width - image.width) // 2, y + 48 + (300 - image.height) // 2
        for cy in range(top, top + image.height, 16):
            for cx in range(left, left + image.width, 16):
                color = '#d3d3da' if ((cx - left) // 16 + (cy - top) // 16) % 2 else '#f6f6f8'
                draw.rectangle((cx, cy, min(cx + 15, left + image.width - 1), min(cy + 15, top + image.height - 1)), fill=color)
        sheet.paste(image, (left, top), image)
    destination = Path(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output-root', type=Path, default=ROOT, help='Catalog root (default: repository).')
    parser.add_argument('--check', action='store_true', help='Report drift without changing catalogs.')
    parser.add_argument('--contact-sheet', type=Path, help='Render this review PNG instead of catalogs.')
    args = parser.parse_args()
    manifest = load_manifest()
    if args.contact_sheet:
        contact_sheet(manifest, args.contact_sheet)
        print(f'Review sheet: {args.contact_sheet}')
        return 0
    if args.check:
        problems = check(manifest, args.output_root)
    else:
        generate(manifest, args.output_root)
        problems = validate(manifest, args.output_root)
    if problems:
        print('\n'.join(problems))
        return 1
    print(f'{"Checked" if args.check else "Generated"} {len(catalog_plan(manifest))} catalog files.')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
