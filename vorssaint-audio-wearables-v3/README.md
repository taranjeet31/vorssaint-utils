# Vorssaint Audio Wearables — final handoff (schema 3)

This is the **complete first-time audio accessory handoff**. No earlier audio package is required. It extends the already approved character packs without replacing them. Read `IMPLEMENTATION-PROMPT.md` first. The final primary tint defaults for both headphones and wired earphones are Baymax #D92C2C, Batman #FFFFFF, Claude #7A4DFF, and Default #000000. The smooth rounded earphone pieces and quadratic Y cables are shared across all characters; fit is character/presentation-specific. Pixel artwork remains crisp. The primary color is exactly the user-selected opaque sRGB color; contrast and detail roles are derived as specified in the manifest and prompt.

## Start here

1. Give the agent this entire extracted archive plus the existing Vorssaint repo and ask it to follow `IMPLEMENTATION-PROMPT.md`.
2. Open `studio.html` in a browser to compare default/custom colors, replay equip/removal, preview transforms and export tinted SVGs. Each character's preview color applies to both accessory kinds; reset returns to default. Color edits in this reference gallery return its tiles to the wearing still for immediate comparison; the native implementation must instead preserve live playback position.
3. Review `manifest.json` for schema, timings, style/tint roles and asset references. Use `lineup.svg` for the static SVG design board.

## Contents

- 573 authored output SVG files: 24 transparent rear/front overlays, 12 wearing stills, 60 connect frames, 24 connect/remove animated SVGs, 388 fitted activity frames, 64 fitted activity animated SVGs, 1 lineup board. The removal and collapse clips reuse existing frames in reverse.
- `source-inputs/` contains 229 source SVGs and two source character configs used to reproduce the output. These are input fixtures, **not** complete replacement packs; only referenced model/frame files necessary for generation are copied.
- `build.py` regenerates the output in place using the included source inputs, Python 3, Pillow and CairoSVG (geometry inspection only). `validate.py` checks references, role colors, curve geometry, timeline integrity and preservation of approved source art. `browser-test.py` tests the gallery in Chromium with Playwright; optional development-only. No runtime Python or browser requirement.
- `IMPLEMENTATION-PROMPT.md`: full native implementation specification, including routing, detection, persistent state, settings, tint composition, activity integration and acceptance criteria.

## Notes

The package uses no raster artwork. The SVGs are editable reference assets; animated previews are not a native rendering solution. The approved output carries explicit `data-tint-fill` and `data-tint-stroke` roles. Do not recolor the entire flattened character. The runtime must derive tintable native shapes/masks or compile per-palette frames while preserving draw order and animation state. Baymax's flattened sleep and low-battery poses still need resting-head fitting, or a temporary hide fallback. Claude and default native poses require attachment to their existing rigs, including fitting for default alternate shapes. Native audio detection, settings, performance and macOS behavior are not implemented or tested here. No repository modifications were made. The browser gallery was tested using its HTML content because local-file navigation is blocked by the test environment. See `verification.txt` for actual checks.
