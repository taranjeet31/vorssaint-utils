# Vorssaint Desktop Companion Engine

The Vorssaint Desktop Companion Engine transforms the Dynamic Island mascot into a character-independent, autonomous desktop creature. The engine decides **what** the companion intends to do (`CompanionIntent`), while each **Character Pack** defines **how** that intention is expressed through anatomy, animations, expressions, and accessories.

## 1. Architecture

| Layer | Files | Responsibility |
|---|---|---|
| **Core** | `Sources/Vorssaint/Services/Companion/CompanionTypes.swift` | Shared `CompanionIntent`, `CompanionExpression`, `CompanionEvent`, `CompanionBehaviorPriority`, and multi-axis `CompanionEntityState`. |
| **Characters** | `Sources/Vorssaint/Services/Companion/CharacterPack.swift` | Versioned `CharacterPack` schema (`schemaVersion: 1`), `CharacterPackValidator`, `CharacterPackLoader`, and `CharacterRegistry`. |
| **Behavior** | `Sources/Vorssaint/Services/Companion/CompanionBehaviorEngine.swift` | 10-level priority scheduler, `CompanionActivityHistory` (cooldowns & anti-repetition), composite activities, and deterministic seeded PRNG (`DesktopCompanionSeededRNG`). |
| **Animation** | `Sources/Vorssaint/Services/Companion/CompanionPoseMixer.swift` | Multi-track `CompanionPoseMixer` supporting stepped pixel-art and smooth vector interpolation, interruption continuity, gaze/expression layering, automatic blinking, and accessory cleanup. |
| **Rendering** | `Sources/Vorssaint/UI/Companion/CompanionRenderers.swift`<br>`Sources/Vorssaint/UI/Companion/CompanionPixelRenderer.swift`<br>`Sources/Vorssaint/UI/Companion/CompanionHostView.swift` | `CompanionRenderer` protocol, crisp nearest-neighbor `CGImage` + `CALayer` `CompanionPixelRenderer`, `CompanionVectorRenderer` (wrapping `NotchMascotRig`), and unified `CompanionCharacterHostView`. |
| **World & Safety** | `Sources/Vorssaint/Services/Notch/DesktopCompanionWorld.swift`<br>`Sources/Vorssaint/Services/Notch/DesktopCompanionWindowTracker.swift`<br>`Sources/Vorssaint/Services/Notch/DesktopCompanionPointerAvoidance.swift` | Multi-display routing, window edge anchoring, AX/CGWindow observation, and predictive click-through pointer avoidance. |
| **Integration** | `Sources/Vorssaint/Services/Notch/DesktopCompanionService.swift`<br>`Sources/Vorssaint/UI/Notch/DesktopCompanionPanelHost.swift`<br>`Sources/Vorssaint/UI/Notch/NotchMascotView.swift`<br>`Sources/Vorssaint/UI/Settings/NotchMascotSettings.swift` | Coordinates Dynamic Island home handoff, desktop panel hosting, system/media event reactions, and Settings + Interactive Preview. |

## 2. Priority Hierarchy

From highest to lowest:
1. `lifecycleSafety`: disabled, suspended, screen locked, system sleep.
2. `inputSafety`: pointer threat avoidance (never waits for animation completion; always click-through).
3. `invalidSurface`: anchored window disappeared or display disconnected.
4. `userInteraction`: deliberate drag mode (`explicitInteractionMode`), petting, click.
5. `quietPolicy`: quiet mode, focus mode, keep-at-home, fullscreen hiding.
6. `systemReaction`: timer, calendar, AI agent, download, screenshot, mic, Keep Awake, battery, unlock (rate-limited & deduplicated).
7. `mediaReaction`: music & video playback transitions.
8. `windowExploration`: new window discovery (`notice -> walk -> investigate -> settle`).
9. `autonomousActivity`: weighted selection from `pack.behaviors` with cooldowns and anti-repetition.
10. `idle`: natural blinking, looking around, yawning when tired.

## 3. Adding a New Character Pack

1. Create a folder `Resources/CharacterPacks/<CharacterName>/`.
2. Add `character.json` conforming to `schemaVersion: 1`:
   - `id`, `name`, `description`, `artStyle` (`"pixel"` or `"vector"`), `canvasSize` (`[width, height]`), `pixelGridSize` (for pixel art).
   - `capabilities`: supported `locomotion`, `expressions`, `gazeLimits` (`maxX`, `maxY`), `supportsAccessories`, `supportsSteppedAnimation`.
   - `traits`: 8 normalized traits (`energy`, `curiosity`, `affection`, `playfulness`, `independence`, `sociability`, `patience`, `restfulness`) in `0...1`.
   - `rig`: hierarchical `RigNode` tree rooted at `"root"`. Every node has `id`, `pivot`, `art` (SVG fragment), and `children`.
   - `anchors`: `"ground"`, `"grab"`, `"home"`, etc.
   - `expressions`: map of expression names (`neutral`, `happy`, `curious`, `sleepy`, etc.) to `eyeArt`, optional `tiltDegrees`, and `allowsBlink`.
   - `clips`: `AnimationClip` array (must include `"idle"`). Keyframes use normalized `time` (`0.0` to `1.0`) and 6-element pose tuples `[x, y, angleDegrees, scaleX, scaleY, opacity]`.
   - `props`: `AccessoryDefinition` array with `attachTo` referencing a valid rig node ID.
   - `bindings`: map `CompanionIntent` raw values to clip IDs.
   - `behaviors`: array of `BehaviorDefinition` entries.
3. `CharacterRegistry.shared` automatically discovers and validates bundled packs in `Resources/CharacterPacks/*/character.json`. Invalid packs are rejected safely with diagnostic `CharacterPackValidationError`s without crashing.

## 4. Adding a New Autonomous Behavior

To add a new activity (e.g. `waterPlant`) without modifying the shared engine:
1. Add the required prop(s) to `props` (e.g. `prop_wateringCan` with `attachTo: "armR"`).
2. Author the `AnimationClip` in `clips` (and optionally `entryAction` / `exitAction` clips).
3. Add a `BehaviorDefinition` to `behaviors`:
   ```json
   {
     "identifier": "waterPlant",
     "semanticIntent": "play",
     "eligibilityConditions": ["desktop"],
     "requiredCapabilities": [],
     "priority": 2,
     "weight": 0.9,
     "cooldown": 60,
     "minimumDuration": 3.0,
     "maximumDuration": 6.0,
     "activityAction": "waterPlant",
     "interruptionPolicy": "cancel"
   }
   ```
   For multi-step composite behaviors, include a `steps` array (`[{"intent": "notice", "duration": 0.6}, {"intent": "walk", "duration": 1.4}, {"intent": "waterPlant", "duration": 3.0}, {"intent": "settle", "duration": 0.7}]`).

## 5. Permissions & Limitations

- **Accessibility (`AXIsProcessTrusted`)**: Optional. When granted, `DesktopCompanionWindowTracker` uses `AXObserver` for real-time window move/resize/close events. When not granted, it falls back conservatively to `NSWorkspace` notifications and bounded `CGWindowListCopyWindowInfo` snapshots without prompting the user.
- **Click-Through Safety**: `DesktopCompanionPanel` sets `ignoresMouseEvents = true` and `canBecomeKey = false` / `canBecomeMain = false` at all times except when the user explicitly enables Drag Mode.
- **Distribution Note**: The `Claude` character pack in `Resources/CharacterPacks/Claude/` is intended for local/development builds until third-party branding/artwork distribution rights are established. The built-in `vorssaint-mascot` pack remains available as a self-contained fallback.
