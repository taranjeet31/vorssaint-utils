# Vorssaint — Claude-only implementation handoff

This is a curated subset of the existing V3 design kit, not a new or completed native implementation. Use it as input to the coding agent. Preserve the approved flat pixel-art silhouette.

## Runtime candidates
- `characters/claude.json`: primary authoring source; includes rig, inline SVG geometry, 15 normalized animation timelines, 20 prop definitions, traits, anchor points and intent bindings. Validate and migrate to a versioned native resource format. The JSON contains SVG fragments, not native layer objects. Its model path is relative to the pack root.
- `models/claude.svg`: static visual reference and optional selection thumbnail source. Runtime may instead use a generated pixel atlas or native layers.

## Development-only references
- `animations/claude/`: 15 standalone animated SVG previews; not intended as AppKit runtime animations.
- `gifs/claude/`: 7 GIF previews; do not bundle as the runtime animation engine.
- `reference/swift/`: original standalone scheduler and mixer source. The original V3 tests reference the full eight-pack kit; they are examples, not a runnable test suite in this subset. Port relevant tests and add native integration tests. The scheduler/mixer are prototypes, not drop-in production code.
- `reference/inspiration/`: four user-provided visual references, for private design review only.
- `reference/V3-README.md` and test log: original full-kit notes and test results, not verification of native integration or of this subset as a Swift package.

## Existing clips
- `idle` — 3.6 s, loop
- `travel` — 0.8 s, loop
- `greet` — 1.8 s, one shot
- `sleep` — 3.6 s, loop
- `yield` — 0.6 s, one shot
- `investigate` — 2.4 s, one shot
- `music` — 1.6 s, loop
- `watch` — 2.8 s, loop
- `pet` — 1.65 s, one shot
- `celebrate` — 1.25 s, one shot
- `code` — 1.2 s, loop
- `cook` — 1.2 s, loop
- `detective` — 2.4 s, one shot
- `coffee` — 2.2 s, one shot
- `settle` — 0.7 s, one shot

## Missing work
The pack does not include every required interaction. Author additional pixel poses/props, enter/exit sequences, wake, drag/drop, precise pixel gaze, alerts, system responses and navigation/contact behavior. The existing mixer deliberately snaps pixel poses; implement authored pixel transitions without fractional scaling. The `yield` clip is local recoil only, not movement across the desktop. Some included props are generic vector artwork; redraw used props on the pixel grid. A playback icon is not media detection. Real desktop observation, safe pass-through windows, movement and all native integration remain to be implemented.

No original third-party reference artwork should be committed or shipped without appropriate rights. Keep the Claude/Clawd-inspired pack out of public release builds until distribution permission is resolved. A neutral original fallback can use the same engine.
