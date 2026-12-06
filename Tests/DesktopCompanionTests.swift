// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum DesktopCompanionTests {
    static func run(_ suite: TestSuite) {
        preferencesAndLocalization(suite)
        environmentAndCoordinates(suite)
        stateMachineTransitions(suite)
        handoffAndInterruption(suite)
        suspensionAndDisplayRemoval(suite)
        reduceMotionAndMotionSpecs(suite)
        autonomousBehaviorAndSeededClock(suite)
        worldModelAndWindowAttachment(suite)
        multiDisplayRoutingAndDwell(suite)
        pointerAvoidanceAndRetreat(suite)
        mediaClassificationAndTransitions(suite)
        actionPlannerAndAccessories(suite)
        characterPackValidationAndRegistry(suite)
        companionBehaviorSchedulerAndPriorities(suite)
        poseMixerAndAnimationContinuity(suite)
        syntheticCharacterIndependence(suite)
        baymaxAndBatmanPacksAndValidation(suite)
        presentationControllerAndReversal(suite)
        compactDesktopAndSingleModeCompatibility(suite)
        companionThoughtStoreAndReminders(suite)
    }

    private static func preferencesAndLocalization(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchMascotDesktopEnabled] as? Bool == false,
                     "desktop companion defaults to disabled so island-only behavior is preserved")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchMascotDesktopSize] as? String == DesktopCompanionSize.medium.rawValue,
                     "desktop companion size defaults to medium")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchMascotDesktopSpeed] as? String == DesktopCompanionSpeed.normal.rawValue,
                     "desktop companion speed defaults to normal")

        for language in AppLanguage.allCases {
            let text = FeatureStrings.desktopCompanion(language)
            suite.expect(!text.title.isEmpty && !text.enable.isEmpty && !text.enableHint.isEmpty
                         && !text.exploreDesktop.isEmpty && !text.returnHome.isEmpty
                         && !text.companionSize.isEmpty && !text.movementSpeed.isEmpty
                         && !text.playAnimation.isEmpty,
                         "\(language.rawValue) provides all desktop companion labels")
            suite.expect(DesktopCompanionSize.allCases.allSatisfy { !text.size($0).isEmpty }
                         && DesktopCompanionSpeed.allCases.allSatisfy { !text.speed($0).isEmpty }
                         && DesktopCompanionPlayableAction.allCases.allSatisfy { !text.action($0).isEmpty },
                         "\(language.rawValue) localizes every size, speed, and playable action")
        }
    }

    private static func environmentAndCoordinates(_ suite: TestSuite) {
        // Primary display with menu bar (25pt top) and Dock (60pt bottom).
        let primary = DesktopCompanionDisplay(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 60, width: 1512, height: 897),
            backingScale: 2,
            isPrimary: true
        )
        // Secondary display with negative coordinates to the left of primary.
        let secondary = DesktopCompanionDisplay(
            id: 2,
            frame: CGRect(x: -1920, y: -120, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: -120, width: 1920, height: 1055),
            backingScale: 2,
            isPrimary: false
        )

        let size: CGFloat = 36
        let safePrimary = primary.safeCenterBounds(characterSize: size)
        suite.expect(safePrimary.minY > primary.visibleFrame.minY && safePrimary.maxY < primary.visibleFrame.maxY,
                     "safe bounds exclude Dock and menu bar with character and animation margin")

        let homeAnchor = CGPoint(x: 690, y: 965)
        let dest = DesktopCompanionEnvironment.safeDestination(
            on: primary, from: homeAnchor, avoiding: homeAnchor,
            characterSize: size, randomX: 0.4, randomY: 0.5)
        suite.expect(safePrimary.contains(dest) && hypot(dest.x - homeAnchor.x, dest.y - homeAnchor.y) >= 64,
                     "safe destination lies inside safe bounds and away from island home")

        // Negative coordinate clamping and conversion.
        let negDest = DesktopCompanionEnvironment.safeDestination(
            on: secondary, from: nil, avoiding: nil,
            characterSize: size, randomX: 0.25, randomY: 0.4)
        let safeSecondary = secondary.safeCenterBounds(characterSize: size)
        suite.expect(safeSecondary.contains(negDest) && negDest.x < 0,
                     "safe destination works on displays with negative coordinates")

        let panelFrame = DesktopCompanionEnvironment.panelFrame(
            center: CGPoint(x: -500.25, y: 300.75), panelExtent: 80, backingScale: 2)
        suite.expect((panelFrame.minX * 2).rounded() == panelFrame.minX * 2
                     && (panelFrame.minY * 2).rounded() == panelFrame.minY * 2,
                     "panel frame aligns to Retina backing scale")

        let local = DesktopCompanionEnvironment.screenToPanelLocal(
            CGPoint(x: panelFrame.midX, y: panelFrame.midY), panelFrame: panelFrame)
        suite.expect(abs(local.x - panelFrame.width / 2) < 0.01 && abs(local.y - panelFrame.height / 2) < 0.01,
                     "screen-to-panel-local conversion centers accurately on flipped coordinates")

        // Physical and simulated notch geometry home anchor.
        let physical = NotchGeometry(
            screen: primary.frame, safeAreaTop: 32, cameraWidth: 184, menuBarHeight: 32)
        let physAnchor = DesktopCompanionEnvironment.islandHomeAnchor(
            geometry: physical, side: .left, restingSize: physical.restingSize(showsContent: true))
        suite.expect(primary.frame.contains(physAnchor) && physAnchor.y > primary.frame.maxY - 40,
                     "physical notch home anchor sits inside the island near the top of the screen")

        let simulated = NotchGeometry(
            screen: secondary.frame, safeAreaTop: 0, cameraWidth: 0, menuBarHeight: 28)
        let simAnchor = DesktopCompanionEnvironment.islandHomeAnchor(
            geometry: simulated, side: .right, restingSize: simulated.restingSize(showsContent: true))
        suite.expect(secondary.frame.contains(simAnchor) && simAnchor.x < 0,
                     "simulated notch home anchor resolves accurately on negative-coordinate displays")
    }

    private static func stateMachineTransitions(_ suite: TestSuite) {
        let display = DesktopCompanionDisplay(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 50, width: 1440, height: 825),
            backingScale: 2,
            isPrimary: true
        )
        let home = CGPoint(x: 660, y: 884)
        var machine = DesktopCompanionMachine()

        suite.expect(machine.state == .disabled && machine.presentationOwner == .none,
                     "machine starts disabled with no presentation owner")
        suite.expect(machine.requestExplore(homeAnchor: home, display: display, characterSize: 36,
                                            speed: .normal, reduceMotion: false) == .ignored,
                     "explore is ignored while disabled")

        machine.setEnabled(true)
        suite.expect(machine.state == .atHome && machine.presentationOwner == .island,
                     "enabling puts companion at home with island as presentation owner")

        // Explore from home -> leavingHome.
        let res1 = machine.requestExplore(homeAnchor: home, display: display, characterSize: 36,
                                          speed: .normal, reduceMotion: false, randomX: 0.3, randomY: 0.5)
        guard case .startMotion(let spec1, _, let gen1) = res1 else {
            suite.expect(false, "explore from home starts departure motion")
            return
        }
        suite.expect(machine.state == .leavingHome(generation: gen1)
                     && machine.presentationOwner == .handoffToDesktop,
                     "leaving home transfers presentation owner to handoffToDesktop")

        // Duplicate explore while leavingHome is ignored.
        let dup = machine.requestExplore(homeAnchor: home, display: display, characterSize: 36,
                                         speed: .normal, reduceMotion: false)
        suite.expect(dup == .ignored, "duplicate explore while leaving home is ignored")

        // Stale animation callback with wrong generation is rejected.
        let stale = machine.completeAnimation(generation: gen1 + 99, finalPosition: spec1.destination)
        suite.expect(stale == .ignored && machine.state == .leavingHome(generation: gen1),
                     "stale animation callback cannot alter state")

        // Valid completion -> restingOnDesktop.
        let settled = machine.completeAnimation(generation: gen1, finalPosition: spec1.destination)
        suite.expect(settled == .settleAt(position: spec1.destination, displayID: 1)
                     && machine.presentationOwner == .desktop,
                     "completing departure settles companion on desktop")

        // Disabling from desktop hides desktop host and cancels active generation.
        let genBeforeDisable = machine.generation
        let disableResult = machine.setEnabled(false)
        suite.expect(disableResult == .hideDesktopHost && machine.state == .disabled
                     && machine.presentationOwner == .none && machine.generation != genBeforeDisable,
                     "disabling hides desktop host and invalidates prior generation")
    }

    private static func handoffAndInterruption(_ suite: TestSuite) {
        let display = DesktopCompanionDisplay(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 50, width: 1440, height: 825),
            backingScale: 2,
            isPrimary: true
        )
        let home = CGPoint(x: 660, y: 884)
        var machine = DesktopCompanionMachine()
        machine.setEnabled(true)

        // Start leaving home, then immediately interrupt with returnHome!
        guard case .startMotion(_, _, let leaveGen) = machine.requestExplore(
            homeAnchor: home, display: display, characterSize: 36, speed: .normal, reduceMotion: false) else {
            suite.expect(false, "explore starts")
            return
        }
        let midFlightPos = CGPoint(x: 640, y: 720)
        let ret = machine.requestReturnHome(
            visiblePosition: midFlightPos, homeAnchor: home, targetDisplayID: 1,
            characterSize: 36, speed: .normal, reduceMotion: false)
        guard case .startMotion(let retSpec, _, let retGen) = ret else {
            suite.expect(false, "returnHome preempts leavingHome")
            return
        }
        suite.expect(retGen != leaveGen && retSpec.startingPosition == midFlightPos && retSpec.destination == home
                     && machine.state == .returningHome(generation: retGen)
                     && machine.presentationOwner == .handoffToIsland,
                     "returnHome starts from current visible position and hands off to island")

        // Old leaveGen callback must be rejected.
        suite.expect(machine.completeAnimation(generation: leaveGen, finalPosition: CGPoint(x: 500, y: 500)) == .ignored,
                     "cancelled departure callback is rejected after returnHome")

        // Complete returnHome -> atHome.
        let homeRes = machine.completeAnimation(generation: retGen, finalPosition: home)
        suite.expect(homeRes == .returnImmediateToHome && machine.state == .atHome
                     && machine.presentationOwner == .island,
                     "completing returnHome restores atHome and island presentation owner")

        // Return home when island/display unavailable falls back cleanly.
        _ = machine.requestExplore(homeAnchor: home, display: display, characterSize: 36,
                                   speed: .normal, reduceMotion: false)
        let fallback = machine.requestReturnHome(visiblePosition: midFlightPos, homeAnchor: nil,
                                                 targetDisplayID: nil, characterSize: 36,
                                                 speed: .normal, reduceMotion: false)
        suite.expect(fallback == .returnImmediateToHome && machine.state == .atHome,
                     "returnHome falls back cleanly when island geometry is unavailable")
    }

    private static func suspensionAndDisplayRemoval(_ suite: TestSuite) {
        let d1 = DesktopCompanionDisplay(
            id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 50, width: 1440, height: 825), backingScale: 2, isPrimary: true)
        let d2 = DesktopCompanionDisplay(
            id: 2, frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055), backingScale: 2, isPrimary: false)

        var machine = DesktopCompanionMachine()
        machine.setEnabled(true)
        let home2 = CGPoint(x: 2400, y: 1060)
        guard case .startMotion(let spec, _, let gen) = machine.requestExplore(
            homeAnchor: home2, display: d2, characterSize: 36, speed: .normal, reduceMotion: false) else {
            suite.expect(false, "explore on display 2")
            return
        }
        _ = machine.completeAnimation(generation: gen, finalPosition: spec.destination)

        // Suspend while resting on display 2.
        let suspendRes = machine.suspend(reason: .screenLocked, visiblePosition: spec.destination)
        suite.expect(suspendRes == .hideDesktopHost && machine.presentationOwner == .none,
                     "suspending hides desktop host")

        // Resume while display 2 is still connected -> restores resting position.
        let resumeSame = machine.resume(displays: [d1, d2], characterSize: 36)
        suite.expect(resumeSame == .settleAt(position: spec.destination, displayID: 2),
                     "resuming with display present restores valid desktop position")

        // Disconnect display 2 -> falls back cleanly to atHome.
        let removed = machine.displayConfigurationChanged(displays: [d1], characterSize: 36)
        suite.expect(removed == .returnImmediateToHome && machine.state == .atHome
                     && machine.presentationOwner == .island,
                     "disconnecting active display hides desktop host and returns to home state")
    }

    private static func reduceMotionAndMotionSpecs(_ suite: TestSuite) {
        let start = CGPoint(x: 200, y: 700)
        let end = CGPoint(x: 800, y: 300)

        let normalHop = DesktopCompanionMotionSpec.make(
            action: .hop, from: start, to: end, characterSize: 36, speed: .normal, reduceMotion: false)
        let reducedHop = DesktopCompanionMotionSpec.make(
            action: .hop, from: start, to: end, characterSize: 36, speed: .normal, reduceMotion: true)

        suite.expect(normalHop.position(atProgress: 0) == start && normalHop.position(atProgress: 1) == end,
                     "motion spec starts at startingPosition and ends at destination")
        let midpoint = normalHop.position(atProgress: 0.5)
        let linearMidY = (start.y + end.y) / 2
        suite.expect(midpoint.y > linearMidY, "hop parabolic arc lifts above linear midpoint")

        suite.expect(reducedHop.duration < 0.2 && reducedHop.timingCurve == .easeOut,
                     "Reduce Motion uses short direct transition without decorative arc")
    }

    private static func autonomousBehaviorAndSeededClock(_ suite: TestSuite) {
        let clock = TestDesktopCompanionClock(now: 1000)
        var rng1 = DesktopCompanionSeededRNG(seed: 42)
        var rng2 = DesktopCompanionSeededRNG(seed: 42)
        var engine1 = DesktopCompanionBehaviorEngine(personality: .balanced, frequency: .normal, now: clock.now)
        var engine2 = DesktopCompanionBehaviorEngine(personality: .balanced, frequency: .normal, now: clock.now)

        let context = DesktopCompanionBehaviorContext(
            isOnDesktop: true, isMoving: false, isPausedByUser: false, supportsRoll: true,
            userIdleDuration: 5, hasEligiblePointOfInterest: true, hasOtherDisplayToExplore: false,
            isMediaPlaying: false, timeAtCurrentLocation: 10
        )

        let deadline1 = engine1.scheduleNextDecision(from: clock.now, context: context, rng: &rng1)
        let deadline2 = engine2.scheduleNextDecision(from: clock.now, context: context, rng: &rng2)
        suite.expect(abs(deadline1 - deadline2) < 0.0001 && deadline1 > clock.now,
                     "seeded RNG and deterministic clock produce identical decision deadlines")

        // Before deadline: evaluateIfDue returns nil.
        clock.advance(by: 1)
        suite.expect(engine1.evaluateIfDue(at: clock.now, context: context, rng: &rng1) == nil,
                     "behavior engine does not fire before scheduled deadline")

        // At deadline: fires and avoids immediate repeat.
        clock.now = deadline1 + 0.1
        let d1 = engine1.evaluateIfDue(at: clock.now, context: context, rng: &rng1)
        suite.expect(d1 != nil, "behavior engine fires when deadline is reached")

        // Ping-pong destination prevention.
        engine1.noteArrivedAtLocation(CGPoint(x: 200, y: 200), at: clock.now)
        engine1.noteArrivedAtLocation(CGPoint(x: 600, y: 400), at: clock.now + 10)
        suite.expect(engine1.isPingPongDestination(CGPoint(x: 210, y: 205)),
                     "ping-pong detector flags returning immediately to previous location")
        suite.expect(!engine1.isPingPongDestination(CGPoint(x: 900, y: 600)),
                     "ping-pong detector allows fresh distant location")

        // Sleep eligibility after prolonged user inactivity & low energy.
        var sleepyEngine = DesktopCompanionBehaviorEngine(personality: .quiet, frequency: .normal, now: 2000)
        sleepyEngine.rescheduleDeadline(to: 2000)
        let idleContext = DesktopCompanionBehaviorContext(
            isOnDesktop: true, isMoving: false, isPausedByUser: false, supportsRoll: false,
            userIdleDuration: 300, hasEligiblePointOfInterest: false, hasOtherDisplayToExplore: false,
            isMediaPlaying: false, timeAtCurrentLocation: 20
        )
        let sleepDecision = sleepyEngine.evaluateIfDue(at: 2000, context: idleContext, rng: &rng1)
        suite.expect(sleepDecision?.intent == .sleep,
                     "companion becomes sleep-eligible after prolonged user inactivity")
    }

    private static func worldModelAndWindowAttachment(_ suite: TestSuite) {
        let primary = DesktopCompanionDisplay(
            id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 60, width: 1512, height: 897), backingScale: 2, isPrimary: true)
        var world = DesktopCompanionWorldModel()
        world.updateDisplays([primary])

        let ownWin = DesktopCompanionWindowInfo(
            windowID: 10, ownerPID: 999, bundleIdentifier: "com.vorssaint.utils.dev",
            title: "Settings", frame: CGRect(x: 200, y: 200, width: 600, height: 400),
            isMinimized: false, isOnScreen: true, isFullscreen: false, layer: 0)
        let authWin = DesktopCompanionWindowInfo(
            windowID: 11, ownerPID: 101, bundleIdentifier: "com.apple.SecurityAgent",
            title: "Auth", frame: CGRect(x: 300, y: 300, width: 400, height: 220),
            isMinimized: false, isOnScreen: true, isFullscreen: false, layer: 0)
        let minimizedWin = DesktopCompanionWindowInfo(
            windowID: 12, ownerPID: 202, bundleIdentifier: "com.apple.Safari",
            title: "Browser", frame: CGRect(x: 100, y: 100, width: 800, height: 600),
            isMinimized: true, isOnScreen: true, isFullscreen: false, layer: 0)
        let validWin = DesktopCompanionWindowInfo(
            windowID: 13, ownerPID: 202, bundleIdentifier: "com.apple.Safari",
            title: "Docs", frame: CGRect(x: 200, y: 180, width: 800, height: 520),
            isMinimized: false, isOnScreen: true, isFullscreen: false, layer: 0)

        world.updateWindows([ownWin, authWin, minimizedWin, validWin], ownPID: 999, ownBundleID: "com.vorssaint.utils.dev")
        suite.expect(world.eligibleWindows.map(\.windowID) == [13],
                     "window eligibility filters out own panels, system auth, and minimized windows")

        guard let landing = DesktopCompanionWorldModel.landingPoint(
            on: validWin, in: [primary], characterSize: 36, randomRatio: 0.6) else {
            suite.expect(false, "valid window produces landing point and attachment")
            return
        }
        suite.expect(landing.point.x > validWin.frame.minX + validWin.frame.width * 0.3,
                     "window landing avoids top-left titlebar controls")

        world.attach(to: landing.attachment)
        let movedWin = DesktopCompanionWindowInfo(
            windowID: 13, ownerPID: 202, bundleIdentifier: "com.apple.Safari",
            title: "Docs", frame: CGRect(x: 320, y: 200, width: 800, height: 520),
            isMinimized: false, isOnScreen: true, isFullscreen: false, layer: 0)
        let reconciled = world.reconcileAttachment(with: movedWin, characterSize: 36)
        suite.expect(reconciled != nil && reconciled!.center.x > landing.point.x,
                     "window movement updates attached companion anchor")

        let closed = world.reconcileAttachment(with: nil, characterSize: 36)
        suite.expect(closed == nil && world.attachment == nil,
                     "closing attached window detaches companion gracefully")
    }

    private static func multiDisplayRoutingAndDwell(_ suite: TestSuite) {
        let left = DesktopCompanionDisplay(
            id: 10, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055), backingScale: 1, isPrimary: false)
        let main = DesktopCompanionDisplay(
            id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 60, width: 1512, height: 897), backingScale: 2, isPrimary: true)
        let gapped = DesktopCompanionDisplay(
            id: 20, frame: CGRect(x: 2000, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 2000, y: 0, width: 1440, height: 875), backingScale: 2, isPrimary: false)

        let contiguousRoute = DesktopCompanionWorldModel.planCrossDisplayRoute(
            from: CGPoint(x: 400, y: 400), source: main,
            to: CGPoint(x: -800, y: 400), target: left, characterSize: 36)
        if case .continuous(let targetID, _) = contiguousRoute {
            suite.expect(targetID == left.id, "contiguous displays plan smooth continuous migration")
        } else {
            suite.expect(false, "contiguous displays should plan continuous route")
        }

        let portalRoute = DesktopCompanionWorldModel.planCrossDisplayRoute(
            from: CGPoint(x: 400, y: 400), source: main,
            to: CGPoint(x: 2600, y: 400), target: gapped, characterSize: 36)
        if case .portalTransition(_, let entry, _, let targetID, _) = portalRoute {
            suite.expect(targetID == gapped.id && gapped.frame.contains(entry),
                         "displays with virtual gap plan portal transition instead of flying through void")
        } else {
            suite.expect(false, "gapped displays should plan portal transition")
        }

        var world = DesktopCompanionWorldModel()
        world.updateDisplays([left, main])
        world.updateCompanionPosition(CGPoint(x: 500, y: 500), displayID: main.id)
        world.updatePointerPosition(CGPoint(x: -500, y: 500))
        suite.expect(world.evaluateDisplayMigration(mode: .followActive, pinnedDisplayID: nil, dwellSeconds: 3.0, at: 100) == nil,
                     "display migration waits for dwell period before migrating")
        suite.expect(world.evaluateDisplayMigration(mode: .followActive, pinnedDisplayID: nil, dwellSeconds: 3.0, at: 103.5)?.id == left.id,
                     "display migration triggers after stable dwell period")
    }

    private static func pointerAvoidanceAndRetreat(_ suite: TestSuite) {
        let display = DesktopCompanionDisplay(
            id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 50, width: 1440, height: 825), backingScale: 2, isPrimary: true)
        let config = DesktopCompanionPointerAvoidanceConfig(characterSize: 36)
        var avoidance = DesktopCompanionPointerAvoidance()
        let companionPos = CGPoint(x: 700, y: 450)

        // Approaching pointer triggers predictive retreat.
        _ = avoidance.evaluate(
            pointer: CGPoint(x: 610, y: 450), companionCenter: companionPos, characterSize: 36,
            display: display, config: config, explicitInteractionMode: false, at: 10.0)
        let decision = avoidance.evaluate(
            pointer: CGPoint(x: 655, y: 450), companionCenter: companionPos, characterSize: 36,
            display: display, config: config, explicitInteractionMode: false, at: 10.1)
        if case .retreat(let dest, _) = decision {
            suite.expect(hypot(dest.x - companionPos.x, dest.y - companionPos.y) >= 36,
                         "approaching pointer triggers retreat to safe nearby destination")
        } else {
            suite.expect(false, "approaching pointer should trigger retreat")
        }

        // Cooldown prevents jitter on immediate subsequent sample.
        let jitter = avoidance.evaluate(
            pointer: CGPoint(x: 690, y: 450), companionCenter: companionPos, characterSize: 36,
            display: display, config: config, explicitInteractionMode: false, at: 10.2)
        suite.expect(jitter == .none, "cooldown prevents evasive jitter")

        // Tiny display with no valid retreat destination falls back to temporaryFadeOut.
        let tinyDisplay = DesktopCompanionDisplay(
            id: 99, frame: CGRect(x: 0, y: 0, width: 120, height: 120),
            visibleFrame: CGRect(x: 0, y: 0, width: 120, height: 120), backingScale: 1, isPrimary: true)
        var tinyAvoidance = DesktopCompanionPointerAvoidance()
        let fade = tinyAvoidance.evaluate(
            pointer: CGPoint(x: 60, y: 60), companionCenter: CGPoint(x: 60, y: 60), characterSize: 36,
            display: tinyDisplay, config: config, explicitInteractionMode: false, at: 20.0)
        suite.expect(fade == .temporaryFadeOut,
                     "fades temporarily when no safe retreat destination exists")

        // Explicit interaction mode suppresses avoidance.
        var interactiveAvoidance = DesktopCompanionPointerAvoidance()
        let stay = interactiveAvoidance.evaluate(
            pointer: companionPos, companionCenter: companionPos, characterSize: 36,
            display: display, config: config, explicitInteractionMode: true, at: 30.0)
        suite.expect(stay == .none, "explicit interaction mode disables automatic avoidance")
    }

    private static func mediaClassificationAndTransitions(_ suite: TestSuite) {
        var classifier = DesktopCompanionMediaClassifier()

        let musicInput = DesktopCompanionMediaInput(
            sourcePID: 100, bundleIdentifier: "com.apple.Music", sourceName: "Music",
            isMusicApp: true, isPlaying: true, title: "Track 1", artist: "Artist",
            album: "Album", duration: 200, sampledAt: 500)
        let s1 = classifier.update(from: musicInput, at: 501)
        suite.expect(s1.kind == .music && s1.trackRevision == 1, "music app classifies as .music")

        let safariGeneric = DesktopCompanionMediaInput(
            sourcePID: 200, bundleIdentifier: "com.apple.Safari", sourceName: "Safari",
            isMusicApp: false, isPlaying: true, title: "Audio Clip", artist: nil,
            album: nil, duration: 60, sampledAt: 510)
        let s2 = classifier.update(from: safariGeneric, at: 511)
        suite.expect(s2.kind == .unknownMedia,
                     "ambiguous browser playback does not falsely classify as YouTube or music")

        let safariYouTube = DesktopCompanionMediaInput(
            sourcePID: 200, bundleIdentifier: "com.apple.Safari", sourceName: "YouTube",
            isMusicApp: false, isPlaying: true, title: "SwiftUI Tutorial - YouTube", artist: nil,
            album: nil, duration: 600, sampledAt: 520)
        let s3 = classifier.update(from: safariYouTube, at: 521)
        suite.expect(s3.kind == .confirmedVideo, "confirmed YouTube video classifies as .confirmedVideo")

        let paused = DesktopCompanionMediaInput(
            sourcePID: 200, bundleIdentifier: "com.apple.Safari", sourceName: "YouTube",
            isMusicApp: false, isPlaying: false, title: "SwiftUI Tutorial - YouTube", artist: nil,
            album: nil, duration: 600, sampledAt: 530)
        suite.expect(classifier.update(from: paused, at: 531).kind == .paused, "paused media classifies as .paused")
        suite.expect(classifier.update(from: paused, at: 900).kind == .none, "stale paused reading expires to .none")
        suite.expect(classifier.update(from: nil, at: 910).kind == .none, "stopped media resets to .none")
    }

    private static func actionPlannerAndAccessories(_ suite: TestSuite) {
        var planner = DesktopCompanionActionPlanner(maxPendingCount: 3)

        let explore = DesktopCompanionPlannedAction(
            priority: .autonomousExploration, channel: .locomotion, locomotion: .float, expiresAt: 100)
        suite.expect(planner.submit(explore, at: 10) == .acceptedImmediate(interrupted: nil),
                     "idle planner accepts autonomous locomotion")

        let idle = DesktopCompanionPlannedAction(
            priority: .idleGesture, channel: .locomotion, locomotion: .hop, expiresAt: 100)
        suite.expect(planner.submit(idle, at: 11) == .rejectedLowerPriority,
                     "lower priority locomotion is rejected while higher priority runs")

        let avoid = DesktopCompanionPlannedAction(
            priority: .pointerAvoidance, channel: .locomotion, locomotion: .sidestep, expiresAt: 100)
        if case .acceptedImmediate(let interrupted) = planner.submit(avoid, at: 12) {
            suite.expect(interrupted?.id == explore.id,
                         "pointer avoidance preempts autonomous exploration")
        } else {
            suite.expect(false, "pointer avoidance should preempt")
        }

        // Compatible channel (accessory effect) coexists with locomotion.
        let note = DesktopCompanionPlannedAction(
            priority: .contextualReaction, channel: .accessoryEffect, effect: .musicalNotes, expiresAt: 100)
        suite.expect(planner.submit(note, at: 12) == .acceptedImmediate(interrupted: nil),
                     "compatible accessory effect coexists with active locomotion")

        // Expired action rejected.
        let expired = DesktopCompanionPlannedAction(
            priority: .userCommand, channel: .locomotion, locomotion: .hop, expiresAt: 5)
        suite.expect(planner.submit(expired, at: 12) == .rejectedExpired,
                     "expired action is rejected")

        // Every accessory defines valid bounds and duration.
        for kind in DesktopCompanionEffectKind.allCases {
            let spec = DesktopCompanionEffectSpec.spec(for: kind, characterSize: 36)
            suite.expect(spec.duration > 0 && spec.visibleBounds.width > 0 && spec.visibleBounds.height > 0,
                         "effect \(kind.rawValue) has bounded duration and visible bounds")
        }
    }

    private static func characterPackValidationAndRegistry(_ suite: TestSuite) {
        let claudeURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/CharacterPacks/Claude/character.json")
        if let claudePack = try? CharacterPackLoader.load(from: claudeURL) {
            suite.expect(claudePack.id == "claude" && claudePack.artStyle == .pixel,
                         "Claude character pack loads and validates cleanly")
            suite.expect(claudePack.clips.count >= 15 && claudePack.props.count >= 20,
                         "Claude pack includes full clip and pixel prop libraries")
            suite.expect(claudePack.expressions.count >= 19,
                         "Claude pack includes all 19 pixel expressions")
            suite.expect(claudePack.resolveClip(for: .investigate).id == "detective" || claudePack.resolveClip(for: .investigate).id == "investigate",
                         "Claude pack resolves investigate intent")
        } else {
            suite.expect(false, "Claude character pack at \(claudeURL.path) must load and validate")
        }

        // Unsupported schema version
        let badSchema = CharacterPack(
            schemaVersion: 99, id: "bad", name: "Bad", description: "", version: "1",
            artStyle: .pixel, canvasSize: [64, 64], pixelGridSize: 4, supportedSizes: nil,
            capabilities: CharacterCapabilities(), traits: .balanced,
            rig: RigNode(id: "root"), anchors: [:], expressions: [:],
            clips: [AnimationClip(id: "idle", duration: 1, loop: true, keys: [
                AnimationKey(time: 0, pose: ["root": [0, 0, 0, 1, 1, 1]]),
                AnimationKey(time: 1, pose: ["root": [0, 0, 0, 1, 1, 1]]),
            ])],
            props: [], bindings: [:], eventMappings: nil, behaviors: [], fallbacks: nil,
            palettes: nil, transition: nil, usesBuiltInVectorRig: false
        )
        do {
            try CharacterPackValidator.validate(badSchema)
            suite.expect(false, "unsupported schema version must throw")
        } catch let error as CharacterPackValidationError {
            suite.expect(error == .unsupportedSchemaVersion(99), "detects unsupported schema version")
        } catch {
            suite.expect(false, "unexpected error type: \(error)")
        }

        // Duplicate rig IDs
        let dupRig = CharacterPack(
            schemaVersion: 1, id: "dup", name: "Dup", description: "", version: "1",
            artStyle: .pixel, canvasSize: [64, 64], pixelGridSize: 4, supportedSizes: nil,
            capabilities: CharacterCapabilities(), traits: .balanced,
            rig: RigNode(id: "root", children: [RigNode(id: "arm"), RigNode(id: "arm")]),
            anchors: [:], expressions: [:],
            clips: [AnimationClip(id: "idle", duration: 1, loop: true, keys: [
                AnimationKey(time: 0, pose: ["root": [0, 0, 0, 1, 1, 1]]),
                AnimationKey(time: 1, pose: ["root": [0, 0, 0, 1, 1, 1]]),
            ])],
            props: [], bindings: [:], eventMappings: nil, behaviors: [], fallbacks: nil,
            palettes: nil, transition: nil, usesBuiltInVectorRig: false
        )
        do {
            try CharacterPackValidator.validate(dupRig)
            suite.expect(false, "duplicate rig IDs must throw")
        } catch let error as CharacterPackValidationError {
            suite.expect(error == .duplicateRigNodeID("arm"), "detects duplicate rig node ID")
        } catch {
            suite.expect(false, "unexpected error type")
        }

        // Non-finite keyframe pose
        let badPose = CharacterPack(
            schemaVersion: 1, id: "nan", name: "NaN", description: "", version: "1",
            artStyle: .pixel, canvasSize: [64, 64], pixelGridSize: 4, supportedSizes: nil,
            capabilities: CharacterCapabilities(), traits: .balanced,
            rig: RigNode(id: "root"), anchors: [:], expressions: [:],
            clips: [AnimationClip(id: "idle", duration: 1, loop: true, keys: [
                AnimationKey(time: 0, pose: ["root": [Double.nan, 0, 0, 1, 1, 1]]),
                AnimationKey(time: 1, pose: ["root": [0, 0, 0, 1, 1, 1]]),
            ])],
            props: [], bindings: [:], eventMappings: nil, behaviors: [], fallbacks: nil,
            palettes: nil, transition: nil, usesBuiltInVectorRig: false
        )
        do {
            try CharacterPackValidator.validate(badPose)
            suite.expect(false, "non-finite pose tuple must throw")
        } catch let error as CharacterPackValidationError {
            suite.expect(error == .invalidPoseTuple(clip: "idle", layer: "root"), "detects non-finite pose tuple")
        } catch {
            suite.expect(false, "unexpected error type")
        }

        // Invalid accessory attachment
        let badProp = CharacterPack(
            schemaVersion: 1, id: "prop", name: "Prop", description: "", version: "1",
            artStyle: .pixel, canvasSize: [64, 64], pixelGridSize: 4, supportedSizes: nil,
            capabilities: CharacterCapabilities(), traits: .balanced,
            rig: RigNode(id: "root"), anchors: [:], expressions: [:],
            clips: [AnimationClip(id: "idle", duration: 1, loop: true, keys: [
                AnimationKey(time: 0, pose: ["root": [0, 0, 0, 1, 1, 1]]),
                AnimationKey(time: 1, pose: ["root": [0, 0, 0, 1, 1, 1]]),
            ])],
            props: [AccessoryDefinition(id: "hat", attachTo: "missingBone")],
            bindings: [:], eventMappings: nil, behaviors: [], fallbacks: nil,
            palettes: nil, transition: nil, usesBuiltInVectorRig: false
        )
        do {
            try CharacterPackValidator.validate(badProp)
            suite.expect(false, "invalid accessory attachment must throw")
        } catch let error as CharacterPackValidationError {
            suite.expect(error == .invalidAccessoryAttachment(accessory: "hat", target: "missingBone"),
                         "detects invalid accessory attachment")
        } catch {
            suite.expect(false, "unexpected error type")
        }
    }

    private static func companionBehaviorSchedulerAndPriorities(_ suite: TestSuite) {
        let pack = CharacterRegistry.shared.pack(id: "claude") ?? CharacterRegistry.builtInMascotPack()
        var engineA = CompanionBehaviorEngine(pack: pack, seed: 777)
        var engineB = CompanionBehaviorEngine(pack: pack, seed: 777)
        var ctx = CompanionEnvironmentContext()
        ctx.hasEligibleWindows = true

        // Deterministic seeded scheduling
        let dA1 = engineA.update(at: 100, context: ctx)
        let dB1 = engineB.update(at: 100, context: ctx)
        let dA2 = engineA.update(at: 180, context: ctx)
        let dB2 = engineB.update(at: 180, context: ctx)
        suite.expect(dA1 == dB1 && dA2 == dB2, "seeded behavior scheduling is deterministic")

        // Pointer threat overrides everything except lifecycle safety
        ctx.pointerThreat = true
        let yieldDecision = engineA.update(at: 181, context: ctx)
        suite.expect(yieldDecision.intent == .yield && yieldDecision.priority == .inputSafety && yieldDecision.ignoresMouseEvents,
                     "pointer threat preempts immediately while keeping click-through safety")

        // Screen lock overrides pointer threat
        ctx.isScreenLocked = true
        let lockDecision = engineA.update(at: 182, context: ctx)
        suite.expect(lockDecision.hidden && lockDecision.priority == .lifecycleSafety && lockDecision.ignoresMouseEvents,
                     "screen lock hides companion and releases input capture")

        // Quiet mode forces home idle
        ctx.isScreenLocked = false
        ctx.pointerThreat = false
        ctx.isQuietMode = true
        let quietDecision = engineA.update(at: 185, context: ctx)
        suite.expect(quietDecision.intent == .idle && quietDecision.destination == .home && quietDecision.priority == .quietPolicy,
                     "quiet mode keeps companion at home")

        // System event deduplication
        ctx.isQuietMode = false
        let sys1 = engineA.update(at: 200, context: ctx, events: [.downloadCompleted])
        let sys2 = engineA.update(at: 201, context: ctx, events: [.downloadCompleted])
        suite.expect(sys1.intent == .celebrate && sys2.generation == sys1.generation,
                     "duplicate rapid system events are deduplicated")

        // Media transitions
        ctx.mediaKind = .music
        let musicDecision = engineA.update(at: 220, context: ctx)
        suite.expect(musicDecision.intent == .music && musicDecision.priority == .mediaReaction,
                     "music playback triggers music reaction")
        ctx.mediaKind = .none
        let stopDecision = engineA.update(at: 221, context: ctx)
        suite.expect(stopDecision.intent == .settle, "stopping media settles companion")
    }

    private static func poseMixerAndAnimationContinuity(_ suite: TestSuite) {
        // 1. Vector character smooth interruption continuity
        let vectorPack = CharacterPack(
            schemaVersion: 1, id: "vec-test", name: "Vec", description: "", version: "1",
            artStyle: .vector, canvasSize: [100, 100], pixelGridSize: nil, supportedSizes: nil,
            capabilities: CharacterCapabilities(supportsSteppedAnimation: false), traits: .balanced,
            rig: RigNode(id: "root"), anchors: [:], expressions: [:],
            clips: [
                AnimationClip(id: "idle", duration: 1.0, loop: true, keys: [
                    AnimationKey(time: 0, pose: ["root": [0, 0, 0, 1, 1, 1]]),
                    AnimationKey(time: 1, pose: ["root": [20, 0, 0, 1, 1, 1]]),
                ]),
                AnimationClip(id: "hop", duration: 1.0, loop: false, keys: [
                    AnimationKey(time: 0, pose: ["root": [0, -10, 0, 1, 1, 1]]),
                    AnimationKey(time: 1, pose: ["root": [0, 0, 0, 1, 1, 1]]),
                ]),
            ],
            props: [], bindings: [:], eventMappings: nil, behaviors: [], fallbacks: nil,
            palettes: nil, transition: CharacterTransitionConfig(blendSeconds: 0.2, yieldSeconds: 0.1, interpolation: "smooth"),
            usesBuiltInVectorRig: false
        )
        var vecMixer = CompanionPoseMixer(pack: vectorPack, at: 0)
        let midIdle = vecMixer.sample(at: 0.5).pose["root"]![0]
        suite.expect(midIdle > 5 && midIdle < 15, "vector clip interpolates smoothly")
        _ = vecMixer.play("hop", at: 0.5)
        let interruptStart = vecMixer.sample(at: 0.5).pose["root"]![0]
        suite.expect(abs(interruptStart - midIdle) < 0.001, "interrupted vector animation preserves current pose")

        // 2. Pixel character stepped sampling + accessory cleanup + reduced motion
        if let claudePack = CharacterRegistry.shared.pack(id: "claude") {
            var pixMixer = CompanionPoseMixer(pack: claudePack, at: 0)
            var completedClip: String?
            pixMixer.onClipCompleted = { completedClip = $0 }
            _ = pixMixer.play("code", at: 0)
            _ = pixMixer.sample(at: 0.2)
            suite.expect(pixMixer.activeAccessories.contains("prop_laptop"), "code activity shows laptop accessory")
            _ = pixMixer.play("yield", at: 0.3)
            let yieldSample = pixMixer.sample(at: 0.35)
            suite.expect((yieldSample.pose["prop_laptop"]?[5] ?? 1) == 0, "interrupting code cleans up laptop accessory")
            _ = pixMixer.sample(at: 1.5)
            suite.expect(completedClip == "yield", "one-shot clip fires completion callback")

            let reduced = pixMixer.sample(at: 1.6, reducedMotion: true)
            suite.expect(!reduced.expression.isBlinking, "reduced motion suppresses automatic blinking")
        }
    }

    private static func syntheticCharacterIndependence(_ suite: TestSuite) {
        // Synthetic character with completely different anatomy (stem + leafL + leafR, no arms/legs/eyes)
        let sprout = CharacterPack(
            schemaVersion: 1, id: "sprout-test", name: "Sprout", description: "Synthetic plant", version: "1",
            artStyle: .vector, canvasSize: [80, 80], pixelGridSize: nil, supportedSizes: nil,
            capabilities: CharacterCapabilities(locomotion: ["hop"], expressions: ["neutral", "happy"], supportsAccessories: false),
            traits: CharacterPersonalityTraits(energy: 0.4, curiosity: 0.9, affection: 0.8, playfulness: 0.5,
                                               independence: 0.6, sociability: 0.7, patience: 0.8, restfulness: 0.7),
            rig: RigNode(id: "root", children: [
                RigNode(id: "stem", children: [RigNode(id: "leafL"), RigNode(id: "leafR")]),
            ]),
            anchors: ["ground": [40, 76]],
            expressions: [:],
            clips: [
                AnimationClip(id: "idle", duration: 2.0, loop: true, keys: [
                    AnimationKey(time: 0, pose: ["stem": [0, 0, -2, 1, 1, 1]]),
                    AnimationKey(time: 1, pose: ["stem": [0, 0, 2, 1, 1, 1]]),
                ]),
                AnimationClip(id: "sway", duration: 1.0, loop: false, keys: [
                    AnimationKey(time: 0, pose: ["leafL": [0, 0, -10, 1, 1, 1], "leafR": [0, 0, 10, 1, 1, 1]]),
                    AnimationKey(time: 1, pose: ["leafL": [0, 0, 0, 1, 1, 1], "leafR": [0, 0, 0, 1, 1, 1]]),
                ]),
            ],
            props: [],
            bindings: ["greet": "sway", "music": "sway"],
            eventMappings: nil,
            behaviors: [
                BehaviorDefinition(identifier: "photosynthesize", semanticIntent: "greet",
                                   weight: 1.0, cooldown: 10, minimumDuration: 1, maximumDuration: 2,
                                   activityAction: "sway"),
            ],
            fallbacks: nil, palettes: nil, transition: nil, usesBuiltInVectorRig: false
        )

        let registry = CharacterRegistry()
        suite.expect(registry.register(sprout, visibility: .testOnly), "synthetic character registers as testOnly")
        suite.expect(!registry.productionCharacters.contains(where: { $0.id == "sprout-test" }),
                     "testOnly synthetic character is excluded from production character selector")

        var engine = CompanionBehaviorEngine(pack: sprout, seed: 123)
        var ctx = CompanionEnvironmentContext()
        ctx.mediaKind = .music
        let decision = engine.update(at: 10, context: ctx)
        suite.expect(decision.clipID == "sway", "engine resolves shared music intent to synthetic character's sway clip")

        var mixer = CompanionPoseMixer(pack: sprout, at: 10)
        _ = mixer.play(decision.clipID, at: 10)
        let pose = mixer.sample(at: 10.25).pose
        suite.expect(pose["leafL"] != nil && pose["leafR"] != nil, "mixer animates synthetic plant anatomy")
    }

    private static func baymaxAndBatmanPacksAndValidation(_ suite: TestSuite) {
        let registry = CharacterRegistry.shared
        guard let baymax = registry.pack(id: "baymax"),
              let batman = registry.pack(id: "batman"),
              let claude = registry.pack(id: "claude") else {
            suite.expect(false, "registry loads claude, baymax, and batman packs")
            return
        }

        suite.expect(baymax.isFrameBased && baymax.supportsMultiModePresentation,
                     "Baymax loads as frame-based multi-mode pack")
        suite.expect(batman.isFrameBased && batman.supportsMultiModePresentation,
                     "Batman loads as frame-based multi-mode pack")
        suite.expect(!claude.isFrameBased && !claude.supportsMultiModePresentation,
                     "Claude remains articulated single-mode pack")

        suite.expect(baymax.allClipIDs.count == 16, "Baymax has all 16 clips")
        suite.expect(batman.allClipIDs.count == 16, "Batman has all 16 clips")

        suite.expect(baymax.frameClip("expand")?.durationMs == 1020 && baymax.frameClip("expand")?.frames.count == 15,
                     "Baymax expand is 1020ms across 15 authored frames")
        suite.expect(batman.frameClip("expand")?.durationMs == 834 && batman.frameClip("expand")?.frames.count == 15,
                     "Batman expand is 834ms across 15 authored frames")

        // Verify exact reverse-frame ordering & endpoint correspondence
        if let bExp = baymax.frameClip("expand"), let bCol = baymax.frameClip("collapse") {
            suite.expect(bExp.frames.count == bCol.frames.count, "Baymax expand/collapse frame counts match")
            let firstExp = bExp.frames.first?.file.split(separator: "/").last
            let lastCol = bCol.frames.last?.file.split(separator: "/").last
            suite.expect(firstExp == "00.svg" && lastCol == "14.svg", "Baymax expand/collapse endpoints valid")
        }

        // Semantic bindings
        suite.expect(baymax.resolveIntentName(for: .pet) == "hug", "Baymax pet resolves to hug")
        suite.expect(baymax.resolveIntentName(for: .lowBattery) == "low-battery", "Baymax lowBattery resolves to low-battery")
        suite.expect(batman.resolveIntentName(for: .pet) == "greet", "Batman pet resolves to greet")
        suite.expect(batman.resolveIntentName(for: .grapple) == "grapple", "Batman grapple resolves to grapple")
        suite.expect(batman.resolveIntentName(for: .glide) == "glide", "Batman glide resolves to glide")
        suite.expect(batman.resolveIntentName(for: .perch) == "perch", "Batman perch resolves to perch")

        // Personality traits
        suite.expect(abs(baymax.traits.energy - 0.32) < 0.001 && abs(baymax.traits.affection - 0.90) < 0.001,
                     "Baymax personality matches specification")
        suite.expect(abs(batman.traits.energy - 0.72) < 0.001 && abs(batman.traits.curiosity - 0.82) < 0.001,
                     "Batman personality matches specification")

        // Invalid frame-based pack fails gracefully
        let invalidJSON = """
        {
          "id": "broken",
          "name": "Broken",
          "artStyle": "pixel",
          "logicalCanvas": [64, 64],
          "traits": { "energy": 0.5, "curiosity": 0.5, "affection": 0.5 },
          "clips": {
            "walk": { "durationMs": 0, "loop": true, "frames": [] }
          }
        }
        """.data(using: .utf8)!
        do {
            _ = try CharacterPackLoader.load(from: invalidJSON)
            suite.expect(false, "invalid frame pack should throw validation error")
        } catch {
            suite.expect(true, "invalid frame pack fails gracefully without crashing")
        }
    }

    private static func presentationControllerAndReversal(_ suite: TestSuite) {
        guard let baymax = CharacterRegistry.shared.pack(id: "baymax") else { return }
        var ctrl = CompanionPresentationController(pack: baymax, at: 0)
        suite.expect(ctrl.state == .face, "Baymax starts in face presentation state")

        // Request body expansion with pending intent
        let startOutcome = ctrl.requestMode(.body, at: 1.0, reducedMotion: false, pendingIntent: .flower, explicit: true)
        suite.expect(!startOutcome.completed && ctrl.state == .expanding && ctrl.currentFrameIndex == 0,
                     "expand starts at frame 0 in expanding state")
        let initialGen = ctrl.transitionGeneration

        // Repeated request for .body must NOT restart transition
        let repeated = ctrl.requestMode(.body, at: 1.1, reducedMotion: false, explicit: true)
        suite.expect(!repeated.completed && ctrl.transitionGeneration == initialGen,
                     "repeated expand request does not restart transition")

        // Advance partway (~400ms into 1020ms expand)
        _ = ctrl.advance(dtSeconds: 0.40, at: 1.4)
        let midIndex = ctrl.currentFrameIndex
        suite.expect(midIndex > 0 && midIndex < 14 && ctrl.state == .expanding,
                     "expand advances through authored frame timings")

        // Mid-transition reversal: request .face while expanding
        let reverseOutcome = ctrl.requestMode(.face, at: 1.4, reducedMotion: false, explicit: true)
        suite.expect(!reverseOutcome.completed && ctrl.state == .collapsing,
                     "mid-expand collapse reverses into collapsing state")
        suite.expect(ctrl.currentFrameIndex == 14 - midIndex,
                     "reversal mirrors exact current frame index instead of restarting")
        let reverseGen = ctrl.transitionGeneration

        // Stale completion with old generation is ignored
        suite.expect(ctrl.completeIfMatching(generation: initialGen, at: 1.5) == nil,
                     "stale transition generation completion is ignored")

        // Advance collapse to completion
        var settled: CompanionPresentationTransitionOutcome?
        for step in 1...15 {
            if let out = ctrl.advance(dtSeconds: 0.1, at: 1.4 + Double(step) * 0.1) {
                settled = out
                break
            }
        }
        suite.expect(settled?.completed == true && settled?.settledMode == .face && settled?.generation == reverseGen,
                     "reversed collapse settles cleanly in face mode")

        // Complete expand + pending action executes once
        _ = ctrl.requestMode(.body, at: 5.0, reducedMotion: false, pendingIntent: .hug, explicit: true)
        var expandDone: CompanionPresentationTransitionOutcome?
        for step in 1...20 {
            if let out = ctrl.advance(dtSeconds: 0.08, at: 5.0 + Double(step) * 0.08) {
                expandDone = out
                break
            }
        }
        suite.expect(expandDone?.completed == true && expandDone?.settledMode == .body && expandDone?.pendingIntent == .hug,
                     "expand completes and delivers pending intent once")
        suite.expect(ctrl.pendingIntent == nil, "pending intent cleared after delivery")

        // Minimum body dwell blocks non-explicit collapse until 12s elapsed
        let earlyCollapse = ctrl.requestMode(.face, at: 10.0, reducedMotion: false, explicit: false)
        suite.expect(!earlyCollapse.completed && ctrl.state == .body,
                     "non-explicit collapse blocked before Baymax 12s minimum dwell")
        let explicitCollapse = ctrl.requestMode(.face, at: 10.0, reducedMotion: false, explicit: true)
        suite.expect(ctrl.state == .collapsing && !explicitCollapse.completed,
                     "explicit dock bypasses minimum dwell")

        // Reduced motion swaps immediately
        let rmOutcome = ctrl.requestMode(.body, at: 11.0, reducedMotion: true, pendingIntent: .flower, explicit: true)
        suite.expect(rmOutcome.completed && ctrl.state == .body && rmOutcome.pendingIntent == .flower,
                     "Reduced Motion swaps presentation mode immediately")

        // Safety preemption
        _ = ctrl.requestMode(.face, at: 30.0, reducedMotion: false, explicit: true)
        ctrl.preemptForSafety(resetToFace: true, at: 30.1)
        suite.expect(ctrl.state == .face && ctrl.pendingIntent == nil,
                     "safety preemption cancels transition and resets to face")
    }

    private static func compactDesktopAndSingleModeCompatibility(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchMascotDesktopCompactEnabled] as? Bool == false,
                     "compact desktop presentation defaults to disabled")

        guard let baymax = CharacterRegistry.shared.pack(id: "baymax"),
              let batman = CharacterRegistry.shared.pack(id: "batman"),
              let claude = CharacterRegistry.shared.pack(id: "claude") else { return }

        var bCtrl = CompanionPresentationController(pack: baymax, at: 0)
        _ = bCtrl.requestMode(.body, at: 10.0, reducedMotion: true, explicit: true)
        bCtrl.updateQuietRestTracking(at: 10.0, isStationaryAtSafeAnchor: true, isIncompatibleActivity: false)
        suite.expect(!bCtrl.isEligibleForCompactDesktopCollapse(at: 50.0, compactDesktopEnabled: true, isStationaryAtSafeAnchor: true, isIncompatibleActivity: false),
                     "Baymax not eligible for compact desktop before 45s")
        suite.expect(bCtrl.isEligibleForCompactDesktopCollapse(at: 55.1, compactDesktopEnabled: true, isStationaryAtSafeAnchor: true, isIncompatibleActivity: false),
                     "Baymax eligible for compact desktop after 45s quiet rest")
        suite.expect(!bCtrl.isEligibleForCompactDesktopCollapse(at: 55.1, compactDesktopEnabled: false, isStationaryAtSafeAnchor: true, isIncompatibleActivity: false),
                     "compact desktop disabled setting prevents collapse")
        suite.expect(!bCtrl.isEligibleForCompactDesktopCollapse(at: 55.1, compactDesktopEnabled: true, isStationaryAtSafeAnchor: false, isIncompatibleActivity: false),
                     "compact desktop blocked when not at safe stationary anchor")

        var batCtrl = CompanionPresentationController(pack: batman, at: 0)
        _ = batCtrl.requestMode(.body, at: 10.0, reducedMotion: true, explicit: true)
        batCtrl.updateQuietRestTracking(at: 10.0, isStationaryAtSafeAnchor: true, isIncompatibleActivity: false)
        suite.expect(!batCtrl.isEligibleForCompactDesktopCollapse(at: 60.0, compactDesktopEnabled: true, isStationaryAtSafeAnchor: true, isIncompatibleActivity: false),
                     "Batman not eligible for compact desktop before 60s")
        suite.expect(batCtrl.isEligibleForCompactDesktopCollapse(at: 70.1, compactDesktopEnabled: true, isStationaryAtSafeAnchor: true, isIncompatibleActivity: false),
                     "Batman eligible for compact desktop after 60s quiet rest")

        // Single-mode character compatibility
        var claudeCtrl = CompanionPresentationController(pack: claude, at: 0)
        suite.expect(claudeCtrl.state == .body, "single-mode Claude stays in body mode")
        let claudeOut = claudeCtrl.requestMode(.face, at: 5.0, reducedMotion: false, pendingIntent: .idle, explicit: true)
        suite.expect(claudeOut.completed && claudeCtrl.state == .body,
                     "single-mode character ignores face-to-body transitions cleanly")
    }

    private static func companionThoughtStoreAndReminders(_ suite: TestSuite) {
        let suiteName = "com.vorssaint.tests.thoughts.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let store = CompanionThoughtStore(defaults: testDefaults)
        let baymaxItems = store.items(for: "baymax")
        let batmanItems = store.items(for: "batman")
        suite.expect(baymaxItems.contains(where: { $0.characterID == "baymax" }),
                     "Baymax has companion-specific default thoughts")
        suite.expect(batmanItems.contains(where: { $0.characterID == "batman" }),
                     "Batman has companion-specific default thoughts")
        suite.expect(!baymaxItems.contains(where: { $0.characterID == "batman" }),
                     "Baymax pool excludes Batman-only thoughts")

        suite.expect(!CompanionThoughtKind.reminder.autoDismisses, "reminders do not auto-dismiss")
        suite.expect(CompanionThoughtKind.quote.autoDismisses
                     && CompanionThoughtKind.motivation.autoDismisses
                     && CompanionThoughtKind.cheeringUp.autoDismisses,
                     "quotes, motivations, and cheering-up auto-dismiss")

        let added = store.addCustomItem(kind: .reminder, text: "Test custom reminder", characterID: "baymax")
        suite.expect(added != nil && added?.isCustom == true && added?.isCompleted == false,
                     "adds custom reminder")

        if let id = added?.id {
            store.toggleReminderCompletion(id: id)
            suite.expect(store.customItems.first(where: { $0.id == id })?.isCompleted == true,
                         "checkbox toggle marks reminder completed")
            suite.expect(!store.activeThoughts(for: "baymax").contains(where: { $0.id == id }),
                         "completed reminder excluded from active random thought pool")

            let reloaded = CompanionThoughtStore(defaults: testDefaults)
            suite.expect(reloaded.customItems.first(where: { $0.id == id })?.isCompleted == true,
                         "custom reminder and completion state persist across reload")

            reloaded.deleteCustomItem(id: id)
            suite.expect(reloaded.customItems.isEmpty, "deletes custom item")
        }
    }
}
