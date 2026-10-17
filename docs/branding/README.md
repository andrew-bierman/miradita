# Miradita brand assets

`miradita-logo.svg` is the approved editable canary-and-dashboard master. The
manifest in `assets.json` defines the catalog paths, pixel sizes, scale slots,
layer order and compositions. `tools/generate_brand_assets.py` selects the
master's existing groups; it does not redraw the logo.

The approved master SHA-256 is
`70a1a7d794142e30bb456071d91c0a0553917cf214c784ab886c977ac6713f23`.
The branding test locks that approval baseline. An intentional, newly approved
master replacement must update this documented hash and the test's
`APPROVED_SHA256` in the same change, regenerate the catalogs, and receive a new
visual review. Generation never rewrites the master.

## Environment

Run from the repository root with Python 3.14. On Andrew's Mac, keep the checkout
and its `.build` directory on the external SSD. Before creating the local
environment, run this **Mac-specific storage preflight**; hosted runners do not
use it:

```sh
PYTHONDONTWRITEBYTECODE=1 python3.14 -c 'import sys; sys.path.insert(0, "tools"); from storage_preflight import preflight; preflight([".build/BrandingAssets"])'
```

Create the project-local environment and install the pinned dependencies on
either the local checkout or a hosted runner:

```sh
python3.14 -m venv .build/BrandingAssets/venv
.build/BrandingAssets/venv/bin/python -m pip install --cache-dir .build/BrandingAssets/pip-cache -r tools/requirements-branding.txt
```

The exact dependencies are `resvg-py==0.5.0` and `Pillow==12.3.0`. resvg bundles
its Rust SVG rasterizer; neither Homebrew Cairo nor Quick Look is used. System
fonts are disabled when rasterizing the artwork. The generator uses paths
relative to this checkout, so a hosted runner can install the same requirements
and run the same checks without a Mac-specific volume path or global packages.

## Generate and check

```sh
# Reproduce the enabled catalogs in place.
PYTHONDONTWRITEBYTECODE=1 .build/BrandingAssets/venv/bin/python tools/generate_brand_assets.py

# Render into ignored scratch and compare bytes without changing catalogs.
PYTHONDONTWRITEBYTECODE=1 .build/BrandingAssets/venv/bin/python tools/generate_brand_assets.py --check

# Run the focused artwork tests.
PYTHONDONTWRITEBYTECODE=1 .build/BrandingAssets/venv/bin/python -m unittest discover -s tools/tests -p test_brand_assets.py

# Review compositions and separated layers; this does not write catalogs.
PYTHONDONTWRITEBYTECODE=1 .build/BrandingAssets/venv/bin/python tools/generate_brand_assets.py --contact-sheet .build/BrandingAssets/contact-sheet.png
```

For an isolated generation, add
`--output-root .build/BrandingAssets/preview-catalogs` to generate or check.
Check reports changed, missing and unexpected files with their relative paths.
It also checks actual image dimensions, RGB/RGBA and opacity expectations, and
catalog filename references. Generated PNGs and JSON contain no timestamps.

The existing Native checks workflow uses `actions/setup-python@v7` with explicit
Python 3.14, creates this same environment, runs the focused artwork tests and
then checks all generated files. It does not regenerate or commit artwork.

## Composition and catalog choices

- TV uses aligned bird, dashboard-panel and background layers. The existing
  `PerchTV`, `PerchMobile` and `PerchMac` catalog identifiers and filenames remain
  the compatibility baseline; their artwork comes only from this master.
- TV, mobile, watch and vision compositions extend the SVG's plum background to
  the canvas edges. The platform applies its launcher mask. Foreground artwork
  scales uniformly and stays centered; landscape canvases never stretch it.
- Mac retains the approved rounded background tile, inset on a transparent canvas.
- The contact sheet's circular watch/vision masks are review aids. They are not
  baked into catalog PNGs. Watch artwork uses the verified single-size 1024
  appiconset and is integrated only in the watch target. Vision artwork is
  generated at `prepared/PerchVision.solidimagestack`, outside target source
  membership: three 1024-pixel layers tagged 2x for a 512-point icon. It remains
  prepared artwork, not a qualified app icon, because this Mac has no visionOS
  simulator runtime. The vision target is unchanged.
- Top Shelf uses the same identity on standard and wide opaque plum canvases.
  It adds no unapproved marketing copy or interface screenshots.

The master uses `id="wing"` for both a gradient and a drawing path. resvg resolves
that ambiguous name differently from the original preview renderer. The derived
render document renames only the unreferenced drawing path to `wing-artwork`,
retaining the gradient ID and approved master bytes. A pixel check verifies that
the olive wing remains visible. Layer selection also retains the body's path as
an SVG definition when the breast clipping reference needs it; no extra bird is
drawn on other layers.

## Unsigned TV compile

On the Mac with the checkout on the external SSD, select the intended Xcode
toolchain, then run the repository's guarded build entrypoint:

```sh
PYTHONDONTWRITEBYTECODE=1 python3.14 tools/build.py --log .build/BrandingAssets/tvos-release-build.log -- \
  xcodebuild -project Miradita.xcodeproj -scheme Miradita \
  -configuration Release -sdk appletvsimulator \
  -destination 'generic/platform=tvOS Simulator' \
  -derivedDataPath .build/BrandingAssets/DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

The wrapper checks storage before building and keeps its log, temporary files
and derived data in the checkout. It refuses to overwrite a log; choose a fresh
log filename when repeating the command. This compiles the TV app and its asset
catalog without installing or signing it.

## Evidence boundary

The generated catalog set contains 55 files, including 28 PNGs. The focused
branding suite has eight tests; the existing storage suite has four. The mobile,
Mac and watch catalogs passed their platform asset compiler checks without
warnings. Vision artwork remains outside target membership because both the
device and simulator asset compilers require a visionOS runtime missing from
this Mac. It has not passed platform compilation.

On 2026-10-17, the guarded unsigned TV Release build passed with the app icon and
both Top Shelf resources selected in the compiled asset metadata. It emitted no
asset diagnostics; the only warning skipped App Intents metadata extraction
because the app has no AppIntents.framework dependency. XcodeBuildMCP's installed
CLI offered an iOS simulator build route and no asset compiler route, so this
bounded TV check used the guarded command above without changing MCP defaults.

These commands verify artwork and catalogs. They do not establish physical Apple
TV acceptance or qualify the companion apps for release. The integration review
records asset compiler results and an unsigned TV build separately. No signing,
installation, archive, upload, TestFlight delivery or submission is performed by
the artwork tooling.
