// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import CoreGraphics
import Foundation

enum AudioWearableTests {
    static func run(_ suite: TestSuite) {
        // 1. Default color hexes
        suite.expect(AudioAccessoryPaletteResolver.defaultPrimaryHex(for: "baymax") == "#D92C2C",
                     "Baymax default accessory hex")
        suite.expect(AudioAccessoryPaletteResolver.defaultPrimaryHex(for: "batman") == "#FFFFFF",
                     "Batman default accessory hex")
        suite.expect(AudioAccessoryPaletteResolver.defaultPrimaryHex(for: "claude") == "#7A4DFF",
                     "Claude default accessory hex")
        suite.expect(AudioAccessoryPaletteResolver.defaultPrimaryHex(for: "default") == "#000000",
                     "Default mascot accessory hex")

        // 2. Hex normalization & malformed color rejection
        suite.expect(AudioAccessoryPaletteResolver.normalizeHex(" #7a4dff ") == "#7A4DFF",
                     "Normalizes lowercase hex with whitespace")
        suite.expect(AudioAccessoryPaletteResolver.normalizeHex("d92c2c") == "#D92C2C",
                     "Normalizes hex without leading hash")
        suite.expect(AudioAccessoryPaletteResolver.normalizeHex(nil) == nil, "Rejects nil hex")
        suite.expect(AudioAccessoryPaletteResolver.normalizeHex("") == nil, "Rejects empty hex")
        suite.expect(AudioAccessoryPaletteResolver.normalizeHex("#FFF") == nil, "Rejects 3-digit hex")
        suite.expect(AudioAccessoryPaletteResolver.normalizeHex("#11223344") == nil, "Rejects 8-digit alpha hex")
        suite.expect(AudioAccessoryPaletteResolver.normalizeHex("#GGGGGG") == nil, "Rejects non-hex characters")

        // 3. Palette role derivation
        let brightPalette = AudioAccessoryPaletteResolver.resolvePalette(primaryHex: "#FFFFFF")
        suite.expect(brightPalette.primaryHex == "#FFFFFF", "Bright primary preserved")
        suite.expect(brightPalette.contrastHex == "#252830", "Bright primary uses dark contrast")
        suite.expect(brightPalette.detailHex == "#C4C4C4", "Bright primary detail mixes 23% black")

        let darkPalette = AudioAccessoryPaletteResolver.resolvePalette(primaryHex: "#000000")
        suite.expect(darkPalette.primaryHex == "#000000", "Dark primary preserved")
        suite.expect(darkPalette.contrastHex == "#E1E4E8", "Dark primary uses light contrast")
        suite.expect(darkPalette.detailHex == "#3B3B3B", "Dark primary detail mixes 23% white")

        let baymaxPalette = AudioAccessoryPaletteResolver.resolvePalette(for: "baymax", style: nil)
        suite.expect(baymaxPalette.primaryHex == "#D92C2C", "Baymax default palette primary")
        suite.expect(baymaxPalette.contrastHex == "#E1E4E8", "Baymax default palette contrast")

        // 4. Per-character persistence and reset
        let suiteName = "com.vorssaint.tests.audiowearables.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suiteName) {
            var prefs = AudioAccessoryPreferences()
            prefs.setStyle(AudioAccessoryStyle(colorMode: .custom, customColorHex: "#12ab34"), for: "claude")
            prefs.setStyle(AudioAccessoryStyle(colorMode: .custom, customColorHex: "#ff8800"), for: "baymax")
            prefs.save(to: defaults)

            let loaded = AudioAccessoryPreferences.load(from: defaults)
            suite.expect(loaded.style(for: "claude").customColorHex == "#12AB34",
                         "Claude custom color persisted and normalized")
            suite.expect(loaded.style(for: "baymax").customColorHex == "#FF8800",
                         "Baymax custom color persisted independently")
            suite.expect(loaded.style(for: "batman").colorMode == .characterDefault,
                         "Batman remains characterDefault")

            var resetPrefs = loaded
            resetPrefs.resetStyle(for: "claude")
            resetPrefs.save(to: defaults)
            let reloaded = AudioAccessoryPreferences.load(from: defaults)
            suite.expect(reloaded.style(for: "claude") == .default,
                         "Resetting Claude restores characterDefault")
            suite.expect(reloaded.style(for: "baymax").customColorHex == "#FF8800",
                         "Resetting Claude preserves Baymax override")
            defaults.removePersistentDomain(forName: suiteName)
        }

        // 5. Device classification
        let builtInSpeakers = AudioRouteDeviceMetadata(
            id: "BuiltInSpeakerDevice",
            name: "MacBook Pro Speakers",
            transport: .builtIn,
            dataSourceName: "Internal Speakers",
            terminalTypes: [kAudioStreamTerminalTypeSpeaker]
        )
        suite.expect(AudioWearableDeviceClassifier.classify(builtInSpeakers).category == .nonWearable,
                     "Built-in speakers classified as non-wearable")

        let btSpeaker = AudioRouteDeviceMetadata(
            id: "bt-jbl",
            name: "JBL Flip 6",
            transport: .bluetooth,
            bluetoothMajorClass: 0x04,
            bluetoothMinorClass: 0x05
        )
        suite.expect(AudioWearableDeviceClassifier.classify(btSpeaker).category == .nonWearable,
                     "Bluetooth speaker classified as non-wearable")

        let hdmiDisplay = AudioRouteDeviceMetadata(
            id: "hdmi-lg",
            name: "LG UltraFine",
            transport: .displayAudio
        )
        suite.expect(AudioWearableDeviceClassifier.classify(hdmiDisplay).category == .nonWearable,
                     "Display audio classified as non-wearable")

        let unknownSubtypeHeadphones = AudioRouteDeviceMetadata(
            id: "BuiltInHeadphoneJack",
            name: "External Headphones",
            transport: .builtIn,
            dataSourceName: "Headphones",
            terminalTypes: [kAudioStreamTerminalTypeHeadphones]
        )
        let jackClass = AudioWearableDeviceClassifier.classify(unknownSubtypeHeadphones)
        suite.expect(jackClass.category == .wearable, "Wired 3.5mm jack classified as wearable")
        suite.expect(jackClass.subtype == .headphones, "Confirmed wearable with unknown subtype defaults to headphones")

        let usbHeadset = AudioRouteDeviceMetadata(
            id: "usb-headset",
            name: "Logitech USB Headset",
            transport: .usb,
            terminalTypes: [kAudioStreamTerminalTypeHeadphones]
        )
        suite.expect(AudioWearableDeviceClassifier.classify(usbHeadset).category == .wearable,
                     "USB headset classified as wearable")

        let airPodsPro = AudioRouteDeviceMetadata(
            id: "bt-airpods-pro",
            name: "Taranjeet's AirPods Pro",
            transport: .bluetooth,
            bluetoothMajorClass: 0x04,
            bluetoothMinorClass: 0x06
        )
        let airPodsClass = AudioWearableDeviceClassifier.classify(airPodsPro)
        suite.expect(airPodsClass.category == .wearable, "AirPods Pro classified as wearable")
        suite.expect(airPodsClass.subtype == .wiredEarphones, "AirPods Pro uses wiredEarphones visual representation")

        let airPodsMax = AudioRouteDeviceMetadata(
            id: "bt-airpods-max",
            name: "AirPods Max",
            transport: .bluetooth,
            bluetoothMajorClass: 0x04,
            bluetoothMinorClass: 0x06
        )
        suite.expect(AudioWearableDeviceClassifier.classify(airPodsMax).subtype == .headphones,
                     "AirPods Max classified as headphones")

        // 6. Resolver policies (inactive connected route vs connectedDevice mode)
        let inactiveConnectedSnapshot = AudioRouteSnapshot(
            activeOutput: builtInSpeakers,
            connectedDevices: [airPodsPro]
        )
        suite.expect(
            AudioWearableResolver.resolveDesiredKind(
                snapshot: inactiveConnectedSnapshot,
                preferences: AudioAccessoryPreferences(enabled: true, appearance: .automatic, source: .activeOutput)
            ) == .none,
            "activeOutput policy ignores inactive connected Bluetooth device"
        )
        suite.expect(
            AudioWearableResolver.resolveDesiredKind(
                snapshot: inactiveConnectedSnapshot,
                preferences: AudioAccessoryPreferences(enabled: true, appearance: .automatic, source: .connectedDevice)
            ) == .wiredEarphones,
            "connectedDevice policy falls back deterministically to connected wearable"
        )

        // 7. State machine: initial connected, same-kind dedup, color change without reset,
        //    mid-transition reversal, coalesce & cancellation, disabled, reduced motion, character switch
        var scheduled: [(delay: TimeInterval, block: () -> Void)] = []
        let controller = AudioWearableController(
            characterID: "claude",
            characterSupportsAccessories: true,
            preferences: AudioAccessoryPreferences(),
            reduceMotion: false,
            scheduleWork: { delay, block in scheduled.append((delay, block)) }
        )
        controller.coalesceDelay = 0.30

        controller.initialize(snapshot: AudioRouteSnapshot(activeOutput: airPodsMax, connectedDevices: []))
        suite.expect(controller.renderState.kind == .headphones, "Initial connected wearable resolves to headphones")
        suite.expect(controller.renderState.phase == .wearing, "Initial connected wearable starts directly in wearing state")
        suite.expect(scheduled.isEmpty, "Initial connected wearable does not schedule connect animation")

        // Same-kind route switch -> no replay
        let otherHeadphones = AudioRouteDeviceMetadata(id: "usb-2", name: "Sony WH-1000XM5", transport: .bluetooth)
        controller.receiveRouteSnapshot(AudioRouteSnapshot(activeOutput: otherHeadphones, connectedDevices: []))
        while !scheduled.isEmpty { scheduled.removeFirst().block() }
        suite.expect(controller.renderState.phase == .wearing, "Same-kind switch stays in wearing without replaying connect")

        // Disconnect -> starts disconnect sequence
        controller.receiveRouteSnapshot(AudioRouteSnapshot(activeOutput: builtInSpeakers, connectedDevices: []))
        suite.expect(scheduled.count == 1, "Route change schedules coalesced reconcile")
        scheduled.removeFirst().block()
        suite.expect(controller.renderState.phase == .disconnecting, "Disconnect starts disconnecting phase")
        suite.expect(controller.renderState.frameIndex == 0, "Disconnect starts at frame 0")

        // Advance one frame
        scheduled.removeFirst().block()
        suite.expect(controller.renderState.frameIndex == 1, "Disconnect advances to frame 1")

        // Color change mid-transition preserves phase & frameIndex
        var customColorPrefs = controller.preferences
        customColorPrefs.setStyle(AudioAccessoryStyle(colorMode: .custom, customColorHex: "#11AAFF"), for: "claude")
        controller.updatePreferences(customColorPrefs)
        suite.expect(controller.renderState.phase == .disconnecting, "Color edit preserves disconnecting phase")
        suite.expect(controller.renderState.frameIndex == 1, "Color edit preserves frameIndex")
        suite.expect(controller.renderState.palette.primaryHex == "#11AAFF", "Color edit updates palette immediately")

        // Rapid reconnect mid-disconnect reverses from current progress
        controller.receiveRouteSnapshot(AudioRouteSnapshot(activeOutput: airPodsMax, connectedDevices: []))
        scheduled.removeLast().block()
        suite.expect(controller.renderState.phase == .connecting, "Rapid reconnect reverses into connecting")
        suite.expect(controller.renderState.frameIndex == 3, "Reversed connect continues from equivalent progress (4 - 1 = 3)")

        // Complete connecting
        while !scheduled.isEmpty { scheduled.removeFirst().block() }
        suite.expect(controller.renderState.phase == .wearing, "Reversed connect settles into wearing")

        // Character switch preserves equipped state and switches palette
        controller.updateCharacter(id: "baymax", supportsAccessories: true)
        suite.expect(controller.renderState.phase == .wearing, "Character switch keeps wearing without replaying connect")
        suite.expect(controller.renderState.palette.primaryHex == "#D92C2C", "Character switch loads Baymax default palette")

        // Disable setting clears immediately
        var disabledPrefs = controller.preferences
        disabledPrefs.enabled = false
        controller.updatePreferences(disabledPrefs)
        suite.expect(controller.renderState.phase == .none, "Disabling accessory setting clears rendered wearable")

        // Reduced Motion switches instantaneously
        controller.updateReduceMotion(true)
        var reenabledPrefs = controller.preferences
        reenabledPrefs.enabled = true
        controller.updatePreferences(reenabledPrefs)
        suite.expect(controller.renderState.phase == .wearing, "Reduced Motion equips instantaneously")

        // 8. Manifest & asset catalog checks
        let catalog = AudioWearableAssetCatalog.shared
        suite.expect(catalog.manifest != nil, "AudioWearables manifest.json loaded")
        suite.expect(catalog.manifest?.connectFrameDurationsMs == [90, 85, 85, 90, 150],
                     "Connect frame durations match spec")
        suite.expect(catalog.manifest?.disconnectFrameDurationsMs == [100, 90, 85, 85, 90],
                     "Disconnect frame durations match spec")
        let baymaxSleep = catalog.activityClip(characterID: "baymax", clipID: "sleep", kind: .headphones)
        suite.expect(baymaxSleep?.hiddenAccessoryFrames == [0, 1, 2, 3],
                     "Baymax sleep clip flags hiddenAccessoryFrames")
        let batmanExpand = catalog.activityClip(characterID: "batman", clipID: "expand", kind: .wiredEarphones)
        suite.expect(batmanExpand?.frames.count == 15,
                     "Batman expand wiredEarphones has 15 fitted frames")

        // 9. Baymax & Batman pack capabilities + frame resolution regression tests
        let baymaxPack = CharacterRegistry.shared.pack(id: "baymax")
        let batmanPack = CharacterRegistry.shared.pack(id: "batman")
        let defaultPack = CharacterRegistry.builtInMascotPack()
        suite.expect(baymaxPack?.capabilities.supportsAccessories == true,
                     "Baymax supportsAccessories must be true")
        suite.expect(batmanPack?.capabilities.supportsAccessories == true,
                     "Batman supportsAccessories must be true")
        suite.expect(defaultPack.capabilities.supportsAccessories == true,
                     "Default mascot supportsAccessories must be true")

        let baymaxWearingHeadphones = AudioWearableRenderState(
            kind: .headphones, phase: .wearing, frameIndex: 4, palette: baymaxPalette, isVisuallySuppressed: false
        )
        let batmanWearingEarphones = AudioWearableRenderState(
            kind: .wiredEarphones, phase: .wearing, frameIndex: 4, palette: brightPalette, isVisuallySuppressed: false
        )
        let baymaxFacePath = catalog.frameAssetPath(
            characterID: "baymax", presentationState: .face, clipID: "idle", frameIndex: 0, wearable: baymaxWearingHeadphones
        )
        let baymaxExpandPath = catalog.frameAssetPath(
            characterID: "baymax", presentationState: .expanding, clipID: "expand", frameIndex: 7, wearable: baymaxWearingHeadphones
        )
        let batmanFacePath = catalog.frameAssetPath(
            characterID: "batman", presentationState: .face, clipID: "idle", frameIndex: 0, wearable: batmanWearingEarphones
        )
        let batmanCollapsePath = catalog.frameAssetPath(
            characterID: "batman", presentationState: .collapsing, clipID: "collapse", frameIndex: 3, wearable: batmanWearingEarphones
        )
        suite.expect(baymaxFacePath?.path == "wearing/baymax/face/headphones.svg",
                     "Baymax face headphones resolves wearing SVG")
        suite.expect(baymaxExpandPath?.path == "activity-frames/baymax/headphones/expand/07.svg",
                     "Baymax expand headphones resolves mid-transition frame")
        suite.expect(batmanFacePath?.path == "wearing/batman/face/wiredEarphones.svg",
                     "Batman face wiredEarphones resolves wearing SVG")
        suite.expect(batmanCollapsePath?.path.contains("batman/wiredEarphones/expand/") == true,
                     "Batman collapse wiredEarphones resolves fitted frame")

        // 10. Dynamic Island resting size tests
        let sizeSuite = "com.vorssaint.tests.restingsize.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: sizeSuite) {
            suite.expect(NotchMascotSupport.homeRestingScale(for: "baymax", in: defaults) == 1.0,
                         "Default resting scale is 1.0")
            suite.expect(NotchMascotSupport.sanitizedHomeRestingScale(.nan) == 1.0,
                         "Sanitizes NaN resting scale to 1.0")
            suite.expect(NotchMascotSupport.sanitizedHomeRestingScale(-0.5) == 1.0,
                         "Sanitizes negative resting scale to 1.0")
            suite.expect(NotchMascotSupport.sanitizedHomeRestingScale(3.0) == 1.5,
                         "Clamps oversized resting scale to 1.5")

            NotchMascotSupport.setHomeRestingScale(1.35, for: "baymax", in: defaults)
            NotchMascotSupport.setHomeRestingScale(0.70, for: "claude", in: defaults)
            suite.expect(abs(NotchMascotSupport.homeRestingScale(for: "baymax", in: defaults) - 1.35) < 0.001,
                         "Persists Baymax resting scale independently")
            suite.expect(abs(NotchMascotSupport.homeRestingScale(for: "claude", in: defaults) - 0.70) < 0.001,
                         "Persists Claude resting scale independently")

            NotchMascotSupport.resetHomeRestingScale(for: "baymax", in: defaults)
            suite.expect(abs(NotchMascotSupport.homeRestingScale(for: "baymax", in: defaults) - 1.0) < 0.001,
                         "Resets Baymax resting scale to default")

            let clampedNotchSize = NotchMascotSupport.size(stripHeight: 32, floats: false, restingScale: 1.5)
            suite.expect(clampedNotchSize <= 26 && clampedNotchSize >= 12,
                         "Resting size stays safely bounded inside Dynamic Island strip")
            defaults.removePersistentDomain(forName: sizeSuite)
        }

        // 11. Autonomous randomized audio accessory switching tests
        var switchScheduled: [(delay: TimeInterval, block: () -> Void)] = []
        var randomPrefs = AudioAccessoryPreferences(
            enabled: true,
            appearance: .randomized,
            source: .activeOutput,
            switchFrequency: .normal
        )
        randomPrefs.setStyle(AudioAccessoryStyle(colorMode: .custom, customColorHex: "#33CC99"), for: "claude")
        let randomController = AudioWearableController(
            characterID: "claude",
            characterSupportsAccessories: true,
            preferences: randomPrefs,
            reduceMotion: false,
            nextRandomUnit: { 0.5 },
            scheduleWork: { delay, block in switchScheduled.append((delay, block)) }
        )
        randomController.initialize(snapshot: AudioRouteSnapshot(activeOutput: airPodsMax, connectedDevices: []))
        suite.expect(randomController.renderState.kind == .headphones,
                     "Randomized mode starts wearing initial eligible kind")
        suite.expect(switchScheduled.count == 1 && abs(switchScheduled[0].delay - 330) < 0.01,
                     "Normal randomized switch schedules within 180...480s (midpoint 330s)")

        // Defer when ineligible (e.g. dragging or transforming)
        randomController.setSwitchEligible(false)
        switchScheduled.removeFirst().block()
        suite.expect(randomController.pendingDeferredSwitch == true,
                     "Defers autonomous switch when companion is ineligible")
        suite.expect(randomController.renderState.kind == .headphones,
                     "Keeps current accessory while deferred")

        // Resume eligibility -> executes switch via disconnect -> connect
        randomController.setSwitchEligible(true)
        suite.expect(randomController.renderState.phase == .disconnecting,
                     "Becoming eligible starts disconnect transition")
        // Complete disconnect + connect frames (deferring long switch timers >= 10s)
        var deferredSwitchTimers: [(delay: TimeInterval, block: () -> Void)] = []
        while !switchScheduled.isEmpty {
            let next = switchScheduled.removeFirst()
            if next.delay < 10 {
                next.block()
            } else {
                deferredSwitchTimers.append(next)
            }
        }
        switchScheduled = deferredSwitchTimers
        suite.expect(randomController.renderState.kind == .wiredEarphones,
                     "Autonomous switch transitions to wiredEarphones")
        suite.expect(randomController.renderState.phase == .wearing,
                     "Autonomous switch settles into wearing")
        suite.expect(randomController.renderState.palette.primaryHex == "#33CC99",
                     "Autonomous switch preserves custom tint color")

        // Physical disconnect cancels pending switch
        randomController.receiveRouteSnapshot(AudioRouteSnapshot(activeOutput: builtInSpeakers, connectedDevices: []))
        while !switchScheduled.isEmpty {
            let item = switchScheduled.removeFirst()
            if item.delay < 10 { item.block() }
        }
        suite.expect(randomController.renderState.phase == .none,
                     "Physical disconnect clears wearable during randomized mode")

        // 12. Thinking cloud interval & filtering tests
        suite.expect(CompanionThoughtPreferences.sanitizedCustomInterval(-5) == 900,
                     "Rejects negative custom thought interval")
        suite.expect(CompanionThoughtPreferences.sanitizedCustomInterval(.nan) == 900,
                     "Rejects NaN custom thought interval")
        suite.expect(CompanionThoughtPreferences.sanitizedCustomInterval(5) == 30,
                     "Clamps too-frequent custom interval to 30s minimum")

        let fixedPrefs = CompanionThoughtPreferences(
            intervalPreset: .frequent,
            customIntervalSeconds: 300,
            scheduleMode: .fixed,
            remindersOnly: true,
            allowedCategories: Set(CompanionThoughtKind.allCases)
        )
        suite.expect(fixedPrefs.nextDelaySeconds() == 300, "Fixed schedule uses exact interval")
        suite.expect(fixedPrefs.effectiveAllowedCategories == [.reminder],
                     "Reminders-only restricts autonomous categories to .reminder")

        var scheduler = CompanionThoughtScheduler()
        let firstEval = scheduler.evaluate(
            at: 100, thoughtsEnabled: true, isQuiet: false, isReduceWhileWorking: false,
            isSuspended: false, isPausedForGuardian: false, isThoughtVisible: false, preferences: fixedPrefs
        )
        suite.expect(firstEval == false && scheduler.nextThoughtAt == 400,
                     "Initial evaluation schedules next thought at 100 + 300 = 400")
        let dueEval = scheduler.evaluate(
            at: 400, thoughtsEnabled: true, isQuiet: false, isReduceWhileWorking: false,
            isSuspended: false, isPausedForGuardian: false, isThoughtVisible: false, preferences: fixedPrefs
        )
        suite.expect(dueEval == true, "Scheduler fires when deadline is reached")
        let pausedForGuardianEval = scheduler.evaluate(
            at: 800, thoughtsEnabled: true, isQuiet: false, isReduceWhileWorking: false,
            isSuspended: false, isPausedForGuardian: true, isThoughtVisible: false, preferences: fixedPrefs
        )
        suite.expect(pausedForGuardianEval == false,
                     "Scheduler pauses autonomous thoughts during Guardian Mode")

        // 13. Pinned reminders & Guardian Mode tests
        let thoughtSuiteName = "com.vorssaint.tests.pinned.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: thoughtSuiteName) {
            let thoughtStore = CompanionThoughtStore(defaults: defaults)
            let pinnedStore = CompanionPinnedReminderStore(defaults: defaults)

            let customRem = thoughtStore.addCustomItem(kind: .reminder, text: "Ship release", characterID: "claude")!
            let customQuote = thoughtStore.addCustomItem(kind: .quote, text: "Quote only", characterID: "claude")!

            suite.expect(pinnedStore.pin(item: customQuote, displayIdentifier: "1", normalizedPosition: CGPoint(x: 0.8, y: 0.8)) == nil,
                         "Quotes cannot be pinned as persistent reminders")
            let pin1 = pinnedStore.pin(item: customRem, displayIdentifier: "1", normalizedPosition: CGPoint(x: 0.8, y: 0.8))
            suite.expect(pin1 != nil, "Pins custom reminder")
            let dupPin = pinnedStore.pin(item: customRem, displayIdentifier: "1", normalizedPosition: CGPoint(x: 0.2, y: 0.2))
            suite.expect(dupPin?.id == pin1?.id && pinnedStore.pinnedReminders.count == 1,
                         "Prevents duplicate pin of same reminder")

            // Reload persistence
            let reloadedPinned = CompanionPinnedReminderStore(defaults: defaults)
            suite.expect(reloadedPinned.pinnedReminders.count == 1, "Persists pinned reminder across reload")
            suite.expect(reloadedPinned.eligiblePinnedReminders(for: "baymax", in: thoughtStore).isEmpty,
                         "Character-scoped pinned reminder excluded for ineligible character")
            suite.expect(reloadedPinned.eligiblePinnedReminders(for: "claude", in: thoughtStore).count == 1,
                         "Character-scoped pinned reminder eligible for matching character")

            // Guardian surrounding points & display disconnection fallback
            let disp1 = DesktopCompanionDisplay(
                id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
                backingScale: 2, isPrimary: true
            )
            let disp2 = DesktopCompanionDisplay(
                id: 2, frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055),
                backingScale: 2, isPrimary: false
            )
            let resolvedOnMissingDisplay = CompanionGuardianCoordinator.resolvedPinnedScreenFrame(
                for: PinnedCompanionThought(thoughtID: customRem.id, displayIdentifier: "999", normalizedPosition: CGPoint(x: 0.5, y: 0.5)),
                displays: [disp1]
            )
            suite.expect(resolvedOnMissingDisplay?.display.id == 1,
                         "Relocates pinned reminder safely when original display disconnects")

            if let resolved = CompanionGuardianCoordinator.resolvedPinnedScreenFrame(for: pin1!, displays: [disp1, disp2]) {
                let spots = CompanionGuardianCoordinator.surroundingRestingPoints(
                    around: resolved.frame, characterSize: 48, displayBounds: disp1.visibleFrame
                )
                suite.expect(!spots.isEmpty, "Computes safe surrounding resting points around pinned cloud")
                suite.expect(spots.allSatisfy { !resolved.frame.contains($0.point) },
                             "Guardian resting points never overlap reminder text/controls")
            }

            // Completing reminder removes its pin
            thoughtStore.toggleReminderCompletion(id: customRem.id)
            reloadedPinned.reconcileWithThoughtStore(thoughtStore)
            suite.expect(reloadedPinned.pinnedReminders.isEmpty,
                         "Completing pinned reminder removes its pin")
            defaults.removePersistentDomain(forName: thoughtSuiteName)
        }
    }
}
