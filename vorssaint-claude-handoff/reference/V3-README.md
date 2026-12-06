# Vorssaint Companion Engine V3 — refinement handoff

## Review first
Open `studio.html` in a browser. It embeds all character data and works without a server. Select a character and preview a clip. Interrupt a hug with Cursor approaching, then observe the settle and idle sequence. Use light/dark/black backgrounds and the small-size toggle to review legibility. Export an animated SVG or character JSON. SVG exports contain individual clips, not the live mixer transitions. The downloadable GIFs are preview loops on a neutral background, not runtime animation assets.

## Character roster and migration
- `claude` (formerly `byte`), `patch`, `doxie`: existing V2 rig geometry kept unchanged; motion refinements only.
- `baymax` (formerly `halo`), `baymax-armor` (formerly `sentinel`): same articulated node IDs, shared traits and semantic bindings; armor is a visual variant. These currently have separate pack IDs so the existing loader can read both. Persist a single logical Baymax identity and mood when switching variants in the native integration. `baymax-armor` adds a salute clip.
- `spider-man` (formerly `thread`): oversized webbed mask, eye lenses, suit, articulated run, wall climb, perch and swing. Web tether tracks the wrist at authored keys; exact continuously constrained hand contact requires runtime IK/geometry.
- `miso`, `shade`: optional experimental cat redesigns. Do not ship as approved characters yet.

These are private design studies. Baymax, Spider-Man and Claude/Clawd are recognizable third-party characters/branding, and Patch may resemble a protected comic character. Original vector drawing does not establish permission to distribute a branded character. Confirm the appropriate permissions before public release; keep these out of the default distributed pack if rights are unresolved.

## Integration contract
`manifest.json` lists the packs. Each character JSON contains a hierarchy of editable artwork, anchors, local pose keys, intent bindings, autonomous weights, transition settings and status. Every pose track contains `[x, y, rotationDegrees, scaleX, scaleY, opacity]`. Omitted body layers default to identity; omitted prop layers default to opacity 0. Scale and rotate around each node's declared pivot. The local canvas is 128 × 140. Keep world navigation independent of local poses. In particular, `yield` is an in-place recoil/recovery cue and must not be used as an actual screen displacement.

`swift/Sources/CompanionEngine/CharacterEngine.swift` contains the V2 scheduler. `PoseMixer.swift` is the new renderer-neutral mixer. Sample the mixer on the render clock; apply a decision only once per generation. The mixer snapshots the currently rendered pose before switching, blends all nodes including accessories with smoothstep (220 ms normal, 90 ms yield), uses the existing clip cubic interpolation internally, and intentionally holds pixel frames. Reduced Motion returns a neutral pose. The browser demonstrates a yield → settle → idle sequence; the standalone scheduler does not yet enqueue this exact sequence in the app. One-shot clips in the browser return to idle, looping clips are explicitly interrupted. The mixer preserves position continuity, not exact velocity continuity.

Suggested native pipeline:
1. Observe permitted desktop metadata and media playback state; do not infer media content.
2. Evaluate safety and quiet/full-screen conditions before any behavioral intent. Use a pass-through overlay by default. Only deliberate grab mode may accept mouse events. Actual click-through is the window host's responsibility, not the scheduler.
3. Resolve semantic intent to the pack's animation. Compute destination/path separately from the pose. Keep a valid rest surface, avoid app controls, and handle missing windows/display changes.
4. On decision generation change, sample current pose and blend to new clip. Do not restart the animation on every refresh. Apply transforms using CALayer/CAShapeLayer or a pixel-aligned texture renderer; use presentation state if native compositor owns the timeline.
5. Use actual contact surfaces and anchored props for hand/foot/edge contacts; replan on interruptions. For Spider-Man, avoid swing/climb when no safe anchor exists, using ordinary travel instead. Keep sleep/low battery loops interruptible.
6. Persist existing user selection aliases using the migration mapping above. Keep experimental/rights-sensitive packs opt-in and not default. Provide per-character motion intensity and an off switch.

## Animation polish decisions
- Baymax: gentle waddle, very small head tilt, slow hug and recovery, sideways exhausted/sleeping pose. Armor variant inherits the same motion rig.
- Spider-Man: agile run, crouched perch, wall climb and tether swing; alert lens expansion rather than mouth expressions. The wall climb is an artboard preview, not actual surface traversal.
- Claude: stepped pixel movement, accessories for work, cooking, coffee, detective and sleep. No non-integer translation in stored clips.
- Doxie: alternating paws, ear follow-through, tail wag, sniff and fetch. Patch is calmer, with a reclined nap. Approved dog models remain exactly V2 geometry.
- Miso/Shade: wider heads and quieter facial shapes, alternate peeking studies. Native occlusion by actual window edge is not implemented in this preview.

## Verification
115 animated SVG clips and 50 GIF preview loops across 8 packs (including armor and optional cat studies). XML validation and readable multi-frame GIF checks passed. Swift package compiled on Linux and eight tests passed; see `swift-test-results.txt`. Browser smoke test in headless Chromium loaded the HTML content, switched characters, interrupted hug with yield, returned to idle, and exported SVG; direct file:// navigation was blocked by the container's browser policy so standalone file access on macOS is not separately verified. No native macOS app compilation, actual display traversal, physical contact solver, or repository modifications performed. Motion and art are still prototypes; body-specific contact, subtle acting and full native integration are remaining work.

## Regenerate
`python source/build.py` (Python with Pillow and CairoSVG). `source/base.py` contains the prior geometry and clip functions; V3 refinements are in `source/build.py`. `source/studio-template.html` defines the preview. Swift tests: `cd swift && swift test`.
