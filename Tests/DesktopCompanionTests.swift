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
}
