# Vorssaint — Shared audio wearable system and customizable accessory colors

## 1. Objective and scope

Implement this feature from scratch within the existing Vorssaint macOS companion engine (https://github.com/vorssaint/vorssaint-utils). No earlier headphone/earphone implementation is assumed. Integrate all four supported companions: Default, Claude, Baymax and Batman. The user has approved the existing character artwork; do not redesign their bodies or replace the current engine. Use the supplied audio wearable asset package as the source of truth for accessory appearance and authored timings.

When an appropriate audio wearable is connected and selected as the Mac's output, the companion should put on a miniature version, keep wearing it during normal activity, and remove it when the wearable is no longer in use. Audio wearables must be independent of music playback, navigation, expression, personality and presentation. Add native settings to customize the accessory color, with character-specific defaults and live preview. The same underlying feature must work with future characters without a character-specific audio monitor or duplicated behavior scheduler.

## 2. Audit existing integration points first

Review the current repository, the companion engine and all installed character packs before writing code. Reuse existing Core Audio/device observations, Bluetooth connection events, media playback state, preferences, native renderers, preview UI, desktop window host and safety mechanisms. Previously inspected public repository paths include:

- `Sources/Vorssaint/Services/Audio/SoundOutputSwitcher.swift` (switching delegates to `AppVolumeMixer`)
- `Sources/Vorssaint/Services/Notch/NotchAccessoryConnectionMonitor.swift` (Bluetooth connection notifications, not an active-output classifier)
- `Sources/Vorssaint/Services/Notch/NotchAccessoryService.swift`
- `Sources/Vorssaint/UI/Notch/NotchMascotView.swift` (native `NotchMascotRig`)

Verify these locations against current code. Do not assume that the standalone V3/V5 design prototypes are the actual production implementation. If an audio route observer is missing, extend the existing shared environment layer rather than introducing competing listeners. Keep the default mascot's current shape, palette, eye expressions and robot option. Preserve the other companion features and settings.

## 3. User-approved visual specification

| Character | Default primary tint (both accessory kinds) | Rendering |
|---|---|---|
| Baymax | `#D92C2C` — red | Existing pixel character; smooth curved vector earphones |
| Batman | `#FFFFFF` — pure white | Existing pixel character; smooth curved vector earphones |
| Claude | `#7A4DFF` — purple | Existing pixel character; smooth curved vector earphones |
| Default | `#000000` — pure black | Existing native vector mascot; smooth curved vector earphones |

Use these exact opaque sRGB defaults. The primary earpieces and cables have the chosen tint. Restrained contrast outlines and secondary details are permitted for legibility; they are not additional user-selected colors. Headphone silhouette and shapes are retained from the prior design; use the same tint system for them. All wired earphones use the same smooth, rounded earpiece and short quadratic Bézier Y-shaped cable design, fitted to each character's head/body. The cable must not become pixel-stepped simply because the character is pixel art. Keep character art crisp and pixel-aligned; render only the curved earphone layer with antialiasing at native backing resolution. No gradients, glass, glow or exaggerated trailing wires. Do not cover eyes, change facial proportions or obscure Batman's cowl ears. Fit at supported small sizes and on dark/light backgrounds.

The visual category `wiredEarphones` is a design choice, not a physical transport classification. Wireless in-ear devices, including AirPods, may use this wired-looking visual representation. No separate wireless-earbud artwork is needed. Allow manual appearance override for ambiguous devices. Do not infer that a wireless device is physically wired.

## 4. Shared architecture and state

Use existing equivalent components where available. Suggested responsibilities:

- Audio route observer: publish active output snapshots and changes; optional connected wearable snapshots.
- Device classifier: normalize reliable device metadata into wearable/non-wearable/unknown and in-ear/over-ear/unknown subtype independently of physical transport.
- Audio wearable resolver: use device context, settings and character capabilities to resolve the desired visual kind.
- Accessory controller: own persistent equipped state, target kind, transition frame/progress, cancellation generation and visibility conflicts.
- Tint resolver: resolve character default/custom setting to a palette and apply only to accessory roles.
- Character accessory binding: define form-specific assets, anchors, layers, per-frame overrides and fallback behavior.
- Renderer: compose accessory with existing character pose; own no device detection logic.

Suggested domain types (adapt to repository conventions):

```swift
enum AudioWearableKind: String, Codable { case none, headphones, wiredEarphones }
enum AudioAccessoryAppearance: String, Codable { case automatic, headphones, wiredEarphones }
enum AudioAccessoryColorMode: String, Codable { case characterDefault, custom }
enum AudioAccessorySource: String, Codable { case activeOutput, connectedDevice }
struct AudioAccessoryStyle: Codable, Equatable {
    var colorMode: AudioAccessoryColorMode = .characterDefault
    var customColorHex: String? = nil
}
struct AudioAccessoryPreferences: Codable, Equatable {
    var enabled: Bool = true
    var appearance: AudioAccessoryAppearance = .automatic
    var source: AudioAccessorySource = .activeOutput
    var stylesByCharacterID: [String: AudioAccessoryStyle] = [:]
}
```

Keep settings, route state, playback state, equipped kind, target kind, presentation mode, pose, tint and effective visibility separate. Logical equipment may remain set while temporarily hidden for a conflicting pose. A preference override is scoped per character and shared by headphones and wired earphones. Switching characters restores the selected character's own color preference; do not copy another character's override. Default to `characterDefault`. Normalize valid six-digit sRGB hex, reject or safely fall back for malformed values, and store preferences using the project's current persistence mechanism. Color is not an animation identity, not a device identity and not a reason to restart the scheduler.

## 5. Audio device awareness and policy

Use reliable existing output monitoring or Core Audio property listeners for the default output device and relevant device-list/route changes, with an initial snapshot. Observe wired analog, USB, Bluetooth and supported wireless audio routes where the operating system provides sufficient information. Bluetooth connection alone does not prove active audio output or wearable type. Bluetooth speakers, HDMI displays, docks and built-in speakers must not be mistaken for headsets. Transport alone or device-name heuristics alone must not be treated as authoritative; use available metadata and conservative fallbacks. For a confirmed wearable with unknown subtype, default to headphones; for an uncertain wearable classification, suppress automatic display or offer explicit manual device classification. A visual appearance override selects art, not proof of device type.

Default policy: mirror the selected active wearable output. Optional connected-device policy: prefer the active wearable if available; otherwise select a confidently identified connected wearable deterministically (stable identity, e.g. most recently connected if known, otherwise stable order); never show two simultaneously. Wired devices may not have an independent connected event; selected route remains authoritative in active-output mode. Avoid new microphone permissions, audio recording, listening to audio content or collecting unrelated user data. Keep monitoring event-driven; use bounded reconciliation only where necessary. Observe only what is needed, do not block the main thread on Bluetooth calls, unregister listeners on teardown.

Normalize snapshots, coalesce short route churn (initial tuning 250–500 ms), deduplicate by effective accessory kind, and reconcile on startup, wake, unlock, device changes, character switch and enable/disable. Do not replay put-on for same-kind output changes. Initialize already connected devices directly in their stable wearing state. If audio accessory settings are disabled, clear the rendered accessory safely without affecting playback. A route change must never change the system's actual audio device; this feature is observational only.

## 6. Connection, removal and activity composition

Use the manifest's five staged connection poses with durations `[90,85,85,90,150]` ms (500 ms total), and the reverse frame order with durations `[100,90,85,85,90]` ms (450 ms total) for removal. This is a stylized accessory-arrival animation, not a fully authored hand-grab gesture. For active poses, implement equivalent layer staging on the live head/body transform; do not swap the entire live character to the neutral preview just to equip an item.

Behavior on route changes:

- None → wearable: acknowledge subtly, equip once, then retain the accessory. If idle, the composed reference clip may be used; otherwise use layer-only animation or defer decorative movement to a safe moment while resolving state.
- Wearable → none: remove once, clear persistent accessory; current compatible activity continues.
- Headphones ↔ wired earphones: controlled replacement, no overlap or duplicate layers. Resolve the latest requested state using generation tokens. Reversal should continue from current rendered progress where possible, not restart both animations.
- Rapid disconnect/reconnect: coalesce, cancel stale completions, settle on latest valid target.
- Color change while equipped: recolor the current pose immediately, without replaying equip, resetting frame index, position, expression, media or behavior. During a transition apply new palette to the currently rendered and subsequent frames. Color settings edits in preview must not trigger real device changes or system events.

Maintain a persistent accessory channel separate from the activity animation. Music playback starts: optional occasional sway/nod/dance or notes using existing media behaviors; headphone connection alone never triggers persistent dance or musical notes. Pause/stop: remove media effects but keep equipment. Video: keep accessory while existing watching behavior runs. Playback on speakers should still allow ordinary media reactions without falsely showing a headset. Never infer content or beat synchronization from a generic playback state.

When conflicting accessories exist (Claude's detective hat, chef hat, nightcap), use declarative slot/visibility priority rules. Keep compatible props; hide or restyle a conflicting wearable temporarily if needed, preserving logical equipment and restoring it without replaying connection. Do not let a cable extend outside safe rendering bounds or create hit-test regions. All overlays remain click-through, non-activating and subject to existing interaction safety. Cursor avoidance, lifecycle and disable must never wait for decorative animation.

## 7. Character-specific implementation

### Baymax and Batman (frame-based, multiple forms)

Both have separate face/body fittings plus accessory-equipped activity frames, including expand and collapse. Face mode can equip/remove without expanding. Preserve the existing face-to-body transition durations (Baymax 1,020 ms; Batman 834 ms). Keep the same accessory kind and selected tint when transferring between Dynamic Island and desktop, including mid-transition reversals. A single logical companion and single wearable layer set must be visible. Do not use a static accessory positioned over the head during yaw; use fitted per-frame geometry that changes with authored profile/back poses. Choose baked composited frames OR a per-frame separated overlay, never both. Respect frame timings, original character anchors and world/local motion separation. Do not reset locomotion or surface anchoring for color changes.

The supplied Baymax sleep and low-battery frames omit the head group in some poses; the manifest flags hidden-accessory frames. Prefer authoring a resting-head fit if possible while preserving artwork. Otherwise hide the wearable visually in these poses, keep its logical state, and restore it on wake/settle without replaying equip. Batman's cowl and perching, grappling and gliding animations should keep the wearable fitted to the head and not interfere with scene anchors.

### Claude (articulated pixel rig)

Use the provided 128×140 reference artwork and fitted rear/front overlays. Parent the wearable to the live body transform (behind body artwork and above appropriate foreground layers), not to the desktop window or screen. The pixel body stays crisp; cable and rounded earphone pieces use smooth native paths. Ensure wearing while programming, drinking coffee, cooking, detective activity, walking and resting works. The provided static/transition samples do not include all Claude activity poses; compose the layer on the actual production rig and resolve prop conflicts.

### Default (native vector mascot)

The supplied 64×64 preview is only the minimal ball reference. Use the existing live mascot's vector layers and actual body geometry (ball, egg, squircle, pill and robot where supported). Rear/headband and front/earpieces/cables follow the mascot's transformations, palette and scale independently. Reuse native geometry and adapt fitting to the actual shape, preserving existing mascot behavior. Do not ship a static replacement face or force vector art into a pixel sprite.

## 8. Tintable rendering contract

`manifest.json` schema version 3 includes `style.defaultColors`, `style.customColorScope`, `style.tintRoles` and `style.roleAttributes`. Every tintable SVG property is explicitly tagged `data-tint-fill` or `data-tint-stroke`. The stored SVG color is the approved default, so files remain directly previewable. Never globally replace a color string: the same hex may appear in the character's own artwork.

Palette resolver (same reference algorithm as gallery and generator):

1. Primary = normalized opaque sRGB hex exactly as chosen.
2. Weighted brightness `0.2126*R + 0.7152*G + 0.0722*B` (8-bit channels). If >=140, contrast `#252830`, otherwise `#E1E4E8`.
3. Detail = round each channel of 77% primary + 23% black (bright primary) or white (dark primary). Clamp to 0...255. This is a simple design heuristic, not a formal accessibility contrast guarantee; validate at actual display sizes.

Map each tagged fill/stroke to its role. Preserve all untagged artwork, transforms, shape geometry, opacity, clipping, line caps and joins. Curved wires use quadratic paths (`Q`), rounded caps and `shape-rendering="geometricPrecision"`; the rest of the pixel character uses `crispEdges`. Native rendering should retain this split: nearest-neighbor for pixel art, antialiased vector paths or sufficiently high-resolution accessory textures for smooth wires. Do not tint the full character image via a blanket template tint.

For native articulated rigs, create rear and front CAShapeLayer (or existing renderer equivalents) and update their role colors without replacing the rig. For frame-based characters, either compile native per-frame geometry or precompile role masks/layers from the tagged SVGs and compose in original layer order. Masks must preserve alpha and occlusion. If using a cached composited frame, render the selected palette from tagged source off the main thread, cache by character/form/clip/frame/scale/kind/palette, and present it without advancing or restarting the timeline. Do not multiply tint onto an already flattened character. Limit cache growth; avoid pre-generating every RGB combination or decoding on every frame. A color edit may invalidate only the accessory cache; preserve prior valid frame until the updated color is ready. No WebView, GIF or SVG SMIL as production rendering. Animated SVGs are references.

## 9. Native companion settings and preview

Extend existing Companion settings with a section named **Audio accessories**. Follow native Vorssaint design conventions. Suggested controls:

- Mirror audio accessories (toggle, default on).
- Appearance: Automatic / Headphones / Wired earphones.
- Mirror from: Active audio output (default) / Connected device (optional if reliable support; explain fallback).
- Accessory color: Character default / Custom.
- Native color picker, visible or enabled only in Custom. Accept opaque sRGB colors; display current swatch and optionally hex entry. Reset to character default action.

The chosen color applies to both headphone/earphone styles for the selected character. Persist across relaunch and character switches. Color settings must work even when no audio device is connected, with a simulated accessory preview. The preview should use the actual production palette resolver/renderer, not separately hardcoded drawing. Provide simulated none/headphones/wired earphones, connection/removal, music playing/paused, light/dark backgrounds, small sizes and (for multi-form packs) expand/collapse. Do not change real audio output in preview. Custom color changes should update the live companion when visible without changing its behavior. Reduced Motion should switch accessory state immediately or use existing appropriate minimal transition; disable or hide on lock according to existing policy. Quiet mode suppresses decorative reactions, not the stable equipped state unless user has configured it.

## 10. Assets and integration layout

`manifest.json` is the reference contract; preserve relative paths or remap systematically. Do not copy a second complete companion engine into the repository.

- `overlays/`: transparent rear/front fitted parts for 12 combinations, tintable roles. Use as direct reference for native attachments.
- `wearing/`: complete default-color composed stills.
- `frames/`: 60 equip reference frames, removal reuses reversed poses.
- `activity-frames/`: fitted frame-based Baymax/Batman activity and transformation variants.
- `animations/` and `activity-animations/`: standalone animated SVG motion reference, not required in production.
- `source-inputs/`: only the approved source art/config/frame inputs used by the build script; this is a regeneration reference, not a replacement or complete installable character pack.
- `build.py`, `validate.py`: reproducible generation and static checks. `studio.html`, `lineup.svg`: offline visual reference with live color preview.

Adapt this into existing Companion resources and rendering schema, preferably compile native resources at build time. Ship only needed runtime files, not browser galleries, duplicate source inputs or visual preview clips. All resources are trusted bundled data. Do not execute arbitrary pack scripts or load external assets. Respect existing license and character distribution constraints; confirm permission before public distribution of third-party character art.

## 11. Implementation milestones

1. Audit current engine, integration points and device-observation capabilities; identify missing support and define tests.
2. Implement shared route classifier and desired wearable resolver; implement preferences and deterministic state reconciliation with injectable event source/clock.
3. Integrate four character fittings and native renderer support, tint roles and palette resolver. Keep original character geometry intact.
4. Implement equip/remove state machine and layering; integrate existing activity, media, face/body and lifecycle transitions.
5. Add settings and native preview, per-character persistence and reset, live recoloring.
6. Test real macOS devices, both presentation forms, small-size rendering, safety, accessibility and performance. Document unsupported cases and fallback behavior.

## 12. Acceptance tests and deliverables

Automated tests must include: all four default color hexes; parsing malformed custom colors; palette role mapping (only tagged properties change); per-character persistence and reset; color change during an activity/transition without frame reset; built-in/external/Bluetooth speaker classification; confirmed wearable with unknown subtype; wired, USB and wireless in-ear cases; initial state; inactive connected route; switching same-kind routes; rapid reconnect; cancellation tokens; playback start/pause/stop; character switching; disabled setting; Reduced Motion; slot conflicts; correct per-frame assets and durations; expand/collapse reversal and handoff; no duplicate accessory layers. Include synthetic device events for deterministic tests. Do not mistake fixture tests for real hardware verification.

Manual native verification: use actual wired, Bluetooth headphones and in-ear devices, and USB if available; check device selection and disconnection, sleep/wake/lock, preview independence, current activity continuity, no click/focus/scroll interference, no clipping or drift at small sizes/Retina and across displays, colors on dark/light desktop, default shape variants, Baymax/Batman transformation with custom tint, Claude's prop conflicts. Profile CPU/memory and rendering responsiveness under repeated route and color changes. Verify no unbounded cache or listeners and no behavior regression. Document untested hardware explicitly. Report architectural decisions, files modified, assets compiled, tests and profiling results, missing platform capabilities and actual remaining limitations.

Success means the complete audio wearable capability is integrated natively, reusable for future characters, and customizable from settings — not merely a static preview, not a separate engine per character, and not a collection of hardcoded color variants.
