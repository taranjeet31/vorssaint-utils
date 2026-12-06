// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Preferences

enum DesktopCompanionSize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }

    /// Character body square in points when presented on the desktop.
    var points: CGFloat {
        switch self {
        case .small: return 28
        case .medium: return 36
        case .large: return 46
        }
    }

    /// Square panel extent in points, reserving room for hop, squash and tilt
    /// without clipping or requiring a full-screen overlay.
    var panelExtent: CGFloat { (points * 2.2).rounded(.up) }
}

enum DesktopCompanionSpeed: String, CaseIterable, Identifiable {
    case slow, normal, fast

    var id: String { rawValue }

    /// Multiplier applied to movement durations.
    var durationScale: TimeInterval {
        switch self {
        case .slow: return 1.35
        case .normal: return 1.0
        case .fast: return 0.72
        }
    }
}

enum DesktopCompanionPlayableAction: String, CaseIterable, Identifiable {
    case float, hop, peek

    var id: String { rawValue }
}

// MARK: - Actions & Motion Specifications

enum DesktopCompanionAction: Equatable {
    case float
    case hop
    case doubleHop
    case glide
    case roll
    case sidestep
    case rest
    case peek
    case returnHome
}

enum DesktopCompanionTimingCurve: Equatable {
    case easeInOut
    case parabolicArc(height: CGFloat)
    case easeOut
    case immediate
}

enum DesktopCompanionInterruptionPolicy: Equatable {
    /// Return-home requests always preempt active exploration or movement.
    case yieldToReturnHome
    /// New movement cancels and replaces the active one from the current position.
    case cancelAndReplace
    /// Ignore duplicate requests of the same kind while already in flight.
    case ignoreDuplicate
}

enum DesktopCompanionCompletionBehavior: Equatable {
    case settleOnDesktop
    case returnToIslandHome
    case remainAtHome
}

enum DesktopCompanionReducedMotionBehavior: Equatable {
    case shortDirectMove(duration: TimeInterval)
    case immediateRelocation
    case crossfadeInPlace(duration: TimeInterval)
}

struct DesktopCompanionMotionSpec: Equatable {
    let action: DesktopCompanionAction
    let startingPosition: CGPoint
    let destination: CGPoint
    let duration: TimeInterval
    let timingCurve: DesktopCompanionTimingCurve
    let interruptionPolicy: DesktopCompanionInterruptionPolicy
    let completionBehavior: DesktopCompanionCompletionBehavior
    let reducedMotionAlternative: DesktopCompanionReducedMotionBehavior

    /// Evaluates the character's global screen center at normalized progress `t` in `0...1`.
    func position(atProgress rawT: Double) -> CGPoint {
        let t = max(0, min(1, rawT))
        let eased: Double
        switch timingCurve {
        case .immediate:
            return t >= 1 ? destination : startingPosition
        case .easeInOut:
            eased = t * t * (3 - 2 * t)
        case .easeOut:
            eased = 1 - pow(1 - t, 2.2)
        case .parabolicArc:
            eased = t * t * (3 - 2 * t)
        }
        let x = startingPosition.x + (destination.x - startingPosition.x) * CGFloat(eased)
        var y = startingPosition.y + (destination.y - startingPosition.y) * CGFloat(eased)
        if case .parabolicArc(let height) = timingCurve {
            // AppKit global coordinates have +Y pointing upward.
            y += height * CGFloat(4 * t * (1 - t))
        }
        return CGPoint(x: x, y: y)
    }

    static func make(action: DesktopCompanionAction, from start: CGPoint, to destination: CGPoint,
                     characterSize: CGFloat, speed: DesktopCompanionSpeed,
                     reduceMotion: Bool) -> DesktopCompanionMotionSpec {
        let distance = hypot(destination.x - start.x, destination.y - start.y)
        let scale = speed.durationScale
        switch action {
        case .float, .glide:
            let base = max(0.75, min(1.8, 0.65 + Double(distance) / 520)) * scale
            if reduceMotion {
                return DesktopCompanionMotionSpec(
                    action: action, startingPosition: start, destination: destination,
                    duration: 0.16, timingCurve: .easeOut,
                    interruptionPolicy: .yieldToReturnHome, completionBehavior: .settleOnDesktop,
                    reducedMotionAlternative: .shortDirectMove(duration: 0.16))
            }
            return DesktopCompanionMotionSpec(
                action: action, startingPosition: start, destination: destination,
                duration: base, timingCurve: .easeInOut,
                interruptionPolicy: .yieldToReturnHome, completionBehavior: .settleOnDesktop,
                reducedMotionAlternative: .shortDirectMove(duration: 0.16))

        case .hop, .doubleHop, .roll:
            let arcHeight = max(14, min(characterSize * 1.15, 22 + distance * 0.12))
            let base = max(0.58, min(1.15, 0.55 + Double(distance) / 680)) * scale
            if reduceMotion {
                return DesktopCompanionMotionSpec(
                    action: action, startingPosition: start, destination: destination,
                    duration: 0.14, timingCurve: .easeOut,
                    interruptionPolicy: .yieldToReturnHome, completionBehavior: .settleOnDesktop,
                    reducedMotionAlternative: .shortDirectMove(duration: 0.14))
            }
            return DesktopCompanionMotionSpec(
                action: action, startingPosition: start, destination: destination,
                duration: base, timingCurve: .parabolicArc(height: arcHeight),
                interruptionPolicy: .yieldToReturnHome, completionBehavior: .settleOnDesktop,
                reducedMotionAlternative: .shortDirectMove(duration: 0.14))

        case .sidestep:
            let base = max(0.28, min(0.55, 0.25 + Double(distance) / 900)) * scale
            if reduceMotion {
                return DesktopCompanionMotionSpec(
                    action: .sidestep, startingPosition: start, destination: destination,
                    duration: 0.10, timingCurve: .easeOut,
                    interruptionPolicy: .cancelAndReplace, completionBehavior: .settleOnDesktop,
                    reducedMotionAlternative: .shortDirectMove(duration: 0.10))
            }
            return DesktopCompanionMotionSpec(
                action: .sidestep, startingPosition: start, destination: destination,
                duration: base, timingCurve: .easeOut,
                interruptionPolicy: .cancelAndReplace, completionBehavior: .settleOnDesktop,
                reducedMotionAlternative: .shortDirectMove(duration: 0.10))

        case .rest:
            return DesktopCompanionMotionSpec(
                action: .rest, startingPosition: destination, destination: destination,
                duration: 0, timingCurve: .immediate,
                interruptionPolicy: .cancelAndReplace, completionBehavior: .settleOnDesktop,
                reducedMotionAlternative: .crossfadeInPlace(duration: 0.15))

        case .peek:
            let base = 0.72 * scale
            if reduceMotion {
                return DesktopCompanionMotionSpec(
                    action: .peek, startingPosition: start, destination: destination,
                    duration: 0.15, timingCurve: .immediate,
                    interruptionPolicy: .yieldToReturnHome, completionBehavior: .remainAtHome,
                    reducedMotionAlternative: .crossfadeInPlace(duration: 0.15))
            }
            return DesktopCompanionMotionSpec(
                action: .peek, startingPosition: start, destination: destination,
                duration: base, timingCurve: .easeInOut,
                interruptionPolicy: .yieldToReturnHome, completionBehavior: .remainAtHome,
                reducedMotionAlternative: .crossfadeInPlace(duration: 0.15))

        case .returnHome:
            let base = max(0.55, min(1.35, 0.5 + Double(distance) / 620)) * scale
            if reduceMotion {
                return DesktopCompanionMotionSpec(
                    action: .returnHome, startingPosition: start, destination: destination,
                    duration: 0.14, timingCurve: .easeOut,
                    interruptionPolicy: .ignoreDuplicate, completionBehavior: .returnToIslandHome,
                    reducedMotionAlternative: .shortDirectMove(duration: 0.14))
            }
            return DesktopCompanionMotionSpec(
                action: .returnHome, startingPosition: start, destination: destination,
                duration: base, timingCurve: .easeInOut,
                interruptionPolicy: .ignoreDuplicate, completionBehavior: .returnToIslandHome,
                reducedMotionAlternative: .shortDirectMove(duration: 0.14))
        }
    }
}

// MARK: - Environment & Coordinate Geometry

struct DesktopCompanionDisplay: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let visibleFrame: CGRect
    let backingScale: CGFloat
    let isPrimary: Bool

    /// Safe bounds for the companion's center, keeping the entire visible
    /// character and its animation extent inside `visibleFrame` (excluding
    /// menu bar and Dock).
    func safeCenterBounds(characterSize: CGFloat, animationMargin: CGFloat? = nil) -> CGRect {
        let margin = animationMargin ?? max(16, characterSize * 0.65)
        let inset = characterSize / 2 + margin
        let rect = visibleFrame.insetBy(dx: inset, dy: inset)
        if rect.width <= 0 || rect.height <= 0 {
            return CGRect(x: visibleFrame.midX, y: visibleFrame.midY, width: 1, height: 1)
        }
        return rect
    }

    func clampCenter(_ point: CGPoint, characterSize: CGFloat) -> CGPoint {
        let bounds = safeCenterBounds(characterSize: characterSize)
        return CGPoint(
            x: max(bounds.minX, min(bounds.maxX, point.x)),
            y: max(bounds.minY, min(bounds.maxY, point.y))
        )
    }
}

enum DesktopCompanionEnvironment {
    /// Resolves the global AppKit screen coordinate of the companion's resting
    /// position inside the Dynamic Island for either physical or simulated notch
    /// geometry (or floating capsule).
    static func islandHomeAnchor(geometry: NotchGeometry, side: NotchMascotSide,
                                 restingSize: CGSize) -> CGPoint {
        let islandFrame = geometry.frame(for: restingSize)
        let track: NotchMascotTrack
        if geometry.floats {
            track = NotchMascotSupport.track(
                stripWidth: restingSize.width, stripHeight: geometry.stripHeight,
                wing: 0, cameraWidth: 0, floats: true, bodyHeight: geometry.stripBodyHeight, side: side)
        } else {
            track = NotchMascotSupport.track(
                stripWidth: restingSize.width, stripHeight: geometry.stripHeight,
                wing: geometry.restingWingWidth, cameraWidth: geometry.cameraWidth,
                floats: false, bodyHeight: geometry.stripBodyHeight, side: side)
        }
        // Track coordinates are flipped from the top of the island frame.
        return CGPoint(x: islandFrame.minX + track.rest, y: islandFrame.maxY - track.baseline)
    }

    /// Pixel-aligned panel frame in global AppKit coordinates centered at `center`.
    static func panelFrame(center: CGPoint, panelExtent: CGFloat, backingScale: CGFloat) -> CGRect {
        let scale = max(1, backingScale)
        let half = panelExtent / 2
        let rawX = center.x - half
        let rawY = center.y - half
        let alignedX = (rawX * scale).rounded() / scale
        let alignedY = (rawY * scale).rounded() / scale
        let alignedExtent = (panelExtent * scale).rounded() / scale
        return CGRect(x: alignedX, y: alignedY, width: alignedExtent, height: alignedExtent)
    }

    /// Converts a global AppKit screen point (+Y up) to flipped panel-local
    /// coordinates (+Y down) for `NotchMascotHostView`.
    static func screenToPanelLocal(_ screenPoint: CGPoint, panelFrame: CGRect) -> CGPoint {
        CGPoint(x: screenPoint.x - panelFrame.minX, y: panelFrame.maxY - screenPoint.y)
    }

    /// Chooses a safe desktop destination on `display` within `safeCenterBounds`,
    /// avoiding the island area and ensuring a noticeable travel distance from `current`.
    static func safeDestination(on display: DesktopCompanionDisplay, from current: CGPoint?,
                                avoiding islandAnchor: CGPoint?, characterSize: CGFloat,
                                randomX: Double = Double.random(in: 0...1),
                                randomY: Double = Double.random(in: 0...1)) -> CGPoint {
        let bounds = display.safeCenterBounds(characterSize: characterSize)
        let minDistance = max(64, min(bounds.width, bounds.height) * 0.25)
        let islandClearance = max(72, characterSize * 2)

        func candidate(_ rx: Double, _ ry: Double) -> CGPoint {
            let x = bounds.minX + bounds.width * CGFloat(max(0, min(1, rx)))
            let y = bounds.minY + bounds.height * CGFloat(max(0, min(1, ry)))
            return CGPoint(x: x, y: y)
        }

        let candidates: [(Double, Double)] = [
            (randomX, randomY),
            (1 - randomX, max(0.15, min(0.75, randomY * 0.7))),
            (0.28, 0.35),
            (0.72, 0.35),
            (0.5, 0.45),
        ]

        for (rx, ry) in candidates {
            let pt = candidate(rx, ry)
            let farFromCurrent = current.map { hypot(pt.x - $0.x, pt.y - $0.y) >= minDistance } ?? true
            let farFromIsland = islandAnchor.map { hypot(pt.x - $0.x, pt.y - $0.y) >= islandClearance } ?? true
            if farFromCurrent && farFromIsland { return pt }
        }
        return candidate(0.5, 0.42)
    }

    /// Picks the target display for a requested `preferredDisplayID`, falling back
    /// to primary or first available display.
    static func resolveDisplay(preferredID: CGDirectDisplayID?,
                               in displays: [DesktopCompanionDisplay]) -> DesktopCompanionDisplay? {
        if let preferredID, let match = displays.first(where: { $0.id == preferredID }) {
            return match
        }
        return displays.first(where: { $0.isPrimary }) ?? displays.first
    }
}

// MARK: - State Machine

enum DesktopCompanionSuspensionReason: String, Equatable {
    case screenLocked
    case systemSleeping
    case displaysSleeping
    case sessionInactive
    case missionControl
    case fullscreenApp
    case screenCapture
    case displayDisconnected
    case appQuitting
}

enum DesktopCompanionPresentationOwner: Equatable {
    case none
    case island
    case handoffToDesktop
    case desktop
    case handoffToIsland
}

enum DesktopCompanionState: Equatable {
    case disabled
    case atHome
    case leavingHome(generation: UInt64)
    case moving(action: DesktopCompanionAction, generation: UInt64)
    case restingOnDesktop(position: CGPoint, displayID: CGDirectDisplayID)
    case returningHome(generation: UInt64)
    case suspended(reason: DesktopCompanionSuspensionReason, wasOnDesktop: Bool,
                   lastPosition: CGPoint?, displayID: CGDirectDisplayID?)

    var isOnDesktopOrInFlight: Bool {
        switch self {
        case .leavingHome, .moving, .restingOnDesktop, .returningHome: return true
        case .disabled, .atHome, .suspended: return false
        }
    }

    var presentationOwner: DesktopCompanionPresentationOwner {
        switch self {
        case .disabled, .suspended: return .none
        case .atHome: return .island
        case .leavingHome: return .handoffToDesktop
        case .moving, .restingOnDesktop: return .desktop
        case .returningHome: return .handoffToIsland
        }
    }
}

enum DesktopCompanionCommandResult: Equatable {
    case ignored
    case startMotion(DesktopCompanionMotionSpec, displayID: CGDirectDisplayID, generation: UInt64)
    case settleAt(position: CGPoint, displayID: CGDirectDisplayID)
    case returnImmediateToHome
    case hideDesktopHost
}

struct DesktopCompanionMachine {
    private(set) var state: DesktopCompanionState = .disabled
    private(set) var generation: UInt64 = 0
    private(set) var currentPosition: CGPoint?
    private(set) var activeDisplayID: CGDirectDisplayID?

    var presentationOwner: DesktopCompanionPresentationOwner { state.presentationOwner }

    private mutating func nextGeneration() -> UInt64 {
        generation &+= 1
        return generation
    }

    /// Enables or disables the desktop companion feature.
    @discardableResult
    mutating func setEnabled(_ enabled: Bool) -> DesktopCompanionCommandResult {
        if !enabled {
            guard state != .disabled else { return .ignored }
            _ = nextGeneration()
            state = .disabled
            currentPosition = nil
            activeDisplayID = nil
            return .hideDesktopHost
        }
        if state == .disabled {
            _ = nextGeneration()
            state = .atHome
        }
        return .ignored
    }

    /// Requests leaving the Dynamic Island to explore the desktop (or moving to a
    /// new desktop location if already resting on the desktop).
    mutating func requestExplore(homeAnchor: CGPoint?, display: DesktopCompanionDisplay?,
                                 characterSize: CGFloat, speed: DesktopCompanionSpeed,
                                 reduceMotion: Bool, randomX: Double = Double.random(in: 0...1),
                                 randomY: Double = Double.random(in: 0...1)) -> DesktopCompanionCommandResult {
        guard let display else { return .ignored }
        switch state {
        case .disabled, .suspended, .leavingHome, .returningHome:
            return .ignored
        case .moving(let action, _) where action == .returnHome:
            return .ignored
        case .moving:
            // Ignore duplicate explore while already moving on desktop.
            return .ignored
        case .atHome:
            guard let start = homeAnchor else { return .ignored }
            let destination = DesktopCompanionEnvironment.safeDestination(
                on: display, from: start, avoiding: homeAnchor, characterSize: characterSize,
                randomX: randomX, randomY: randomY)
            let gen = nextGeneration()
            let spec = DesktopCompanionMotionSpec.make(
                action: .hop, from: start, to: destination,
                characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
            state = .leavingHome(generation: gen)
            currentPosition = start
            activeDisplayID = display.id
            return .startMotion(spec, displayID: display.id, generation: gen)
        case .restingOnDesktop(let pos, _):
            let destination = DesktopCompanionEnvironment.safeDestination(
                on: display, from: pos, avoiding: homeAnchor, characterSize: characterSize,
                randomX: randomX, randomY: randomY)
            let gen = nextGeneration()
            let spec = DesktopCompanionMotionSpec.make(
                action: .float, from: pos, to: destination,
                characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
            state = .moving(action: .float, generation: gen)
            currentPosition = pos
            activeDisplayID = display.id
            return .startMotion(spec, displayID: display.id, generation: gen)
        }
    }

    /// Plays a specific movement action (`.float`, `.hop`, or `.peek`).
    mutating func requestAction(_ playable: DesktopCompanionPlayableAction,
                                visiblePosition: CGPoint?, homeAnchor: CGPoint?,
                                display: DesktopCompanionDisplay?,
                                characterSize: CGFloat, speed: DesktopCompanionSpeed,
                                reduceMotion: Bool, randomX: Double = Double.random(in: 0...1),
                                randomY: Double = Double.random(in: 0...1)) -> DesktopCompanionCommandResult {
        guard let display else { return .ignored }
        switch state {
        case .disabled, .suspended, .returningHome:
            return .ignored
        case .atHome:
            if playable == .peek {
                // Peek starts from home, steps slightly below/out and returns home.
                guard let start = homeAnchor else { return .ignored }
                let peekTarget = display.clampCenter(
                    CGPoint(x: start.x, y: start.y - max(28, characterSize * 1.1)),
                    characterSize: characterSize)
                let gen = nextGeneration()
                let spec = DesktopCompanionMotionSpec.make(
                    action: .peek, from: start, to: peekTarget,
                    characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
                state = .moving(action: .peek, generation: gen)
                currentPosition = start
                activeDisplayID = display.id
                return .startMotion(spec, displayID: display.id, generation: gen)
            }
            return requestExplore(homeAnchor: homeAnchor, display: display, characterSize: characterSize,
                                  speed: speed, reduceMotion: reduceMotion, randomX: randomX, randomY: randomY)

        case .leavingHome, .moving, .restingOnDesktop:
            let start = visiblePosition ?? currentPosition ?? display.clampCenter(
                CGPoint(x: display.visibleFrame.midX, y: display.visibleFrame.midY),
                characterSize: characterSize)
            if playable == .peek {
                // On desktop, peek does a short curious hop in place.
                let gen = nextGeneration()
                let spec = DesktopCompanionMotionSpec.make(
                    action: .hop, from: start, to: start,
                    characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
                state = .moving(action: .peek, generation: gen)
                currentPosition = start
                activeDisplayID = display.id
                return .startMotion(spec, displayID: display.id, generation: gen)
            }
            let action: DesktopCompanionAction = playable == .hop ? .hop : .float
            let destination = DesktopCompanionEnvironment.safeDestination(
                on: display, from: start, avoiding: homeAnchor, characterSize: characterSize,
                randomX: randomX, randomY: randomY)
            let gen = nextGeneration()
            let spec = DesktopCompanionMotionSpec.make(
                action: action, from: start, to: destination,
                characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
            state = .moving(action: action, generation: gen)
            currentPosition = start
            activeDisplayID = display.id
            return .startMotion(spec, displayID: display.id, generation: gen)
        }
    }

    /// Moves the companion to an explicit target `destination` on `display`,
    /// starting from its current `visiblePosition` (or `homeAnchor` if at home).
    mutating func requestMoveTo(_ destination: CGPoint,
                                action: DesktopCompanionAction = .float,
                                on display: DesktopCompanionDisplay,
                                visiblePosition: CGPoint?,
                                homeAnchor: CGPoint?,
                                characterSize: CGFloat,
                                speed: DesktopCompanionSpeed,
                                reduceMotion: Bool,
                                allowInterrupt: Bool = false) -> DesktopCompanionCommandResult {
        switch state {
        case .disabled, .suspended, .returningHome:
            return .ignored
        case .leavingHome, .moving:
            guard allowInterrupt else { return .ignored }
            let start = visiblePosition ?? currentPosition ?? homeAnchor ?? destination
            let clamped = display.clampCenter(destination, characterSize: characterSize)
            let gen = nextGeneration()
            let spec = DesktopCompanionMotionSpec.make(
                action: action, from: start, to: clamped,
                characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
            state = .moving(action: action, generation: gen)
            currentPosition = start
            activeDisplayID = display.id
            return .startMotion(spec, displayID: display.id, generation: gen)
        case .atHome:
            guard let start = homeAnchor else { return .ignored }
            let clamped = display.clampCenter(destination, characterSize: characterSize)
            let gen = nextGeneration()
            let spec = DesktopCompanionMotionSpec.make(
                action: action == .sidestep ? .hop : action, from: start, to: clamped,
                characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
            state = .leavingHome(generation: gen)
            currentPosition = start
            activeDisplayID = display.id
            return .startMotion(spec, displayID: display.id, generation: gen)
        case .restingOnDesktop(let pos, _):
            let start = visiblePosition ?? pos
            let clamped = display.clampCenter(destination, characterSize: characterSize)
            let gen = nextGeneration()
            let spec = DesktopCompanionMotionSpec.make(
                action: action, from: start, to: clamped,
                characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
            state = .moving(action: action, generation: gen)
            currentPosition = start
            activeDisplayID = display.id
            return .startMotion(spec, displayID: display.id, generation: gen)
        }
    }

    /// Requests returning to the Dynamic Island home. Takes priority over active movement.
    mutating func requestReturnHome(visiblePosition: CGPoint?, homeAnchor: CGPoint?,
                                    targetDisplayID: CGDirectDisplayID?,
                                    characterSize: CGFloat, speed: DesktopCompanionSpeed,
                                    reduceMotion: Bool) -> DesktopCompanionCommandResult {
        switch state {
        case .disabled, .atHome, .returningHome:
            return .ignored
        case .suspended(let reason, _, _, let displayID):
            // Clear saved desktop state so resume brings it back at home.
            _ = nextGeneration()
            state = .suspended(reason: reason, wasOnDesktop: false, lastPosition: nil, displayID: displayID)
            currentPosition = nil
            return .hideDesktopHost
        case .leavingHome, .moving, .restingOnDesktop:
            guard let homeAnchor, let displayID = targetDisplayID ?? activeDisplayID else {
                // Island or display unavailable: hide cleanly and fall back to home.
                _ = nextGeneration()
                state = .atHome
                currentPosition = nil
                activeDisplayID = nil
                return .returnImmediateToHome
            }
            let start = visiblePosition ?? currentPosition ?? homeAnchor
            let gen = nextGeneration()
            let spec = DesktopCompanionMotionSpec.make(
                action: .returnHome, from: start, to: homeAnchor,
                characterSize: characterSize, speed: speed, reduceMotion: reduceMotion)
            state = .returningHome(generation: gen)
            currentPosition = start
            activeDisplayID = displayID
            return .startMotion(spec, displayID: displayID, generation: gen)
        }
    }

    /// Completes an in-flight animation if its `callbackGeneration` matches the current one.
    /// Stale callbacks are strictly rejected.
    mutating func completeAnimation(generation callbackGeneration: UInt64,
                                    finalPosition: CGPoint) -> DesktopCompanionCommandResult {
        guard callbackGeneration == generation else { return .ignored }
        switch state {
        case .leavingHome(let gen) where gen == callbackGeneration:
            let displayID = activeDisplayID ?? 0
            currentPosition = finalPosition
            state = .restingOnDesktop(position: finalPosition, displayID: displayID)
            return .settleAt(position: finalPosition, displayID: displayID)

        case .moving(let action, let gen) where gen == callbackGeneration:
            if action == .peek {
                // Peek from home returns to atHome and hides desktop host.
                if activeDisplayID != nil && currentPosition != nil {
                    // Check if we started from home or desktop based on whether we have a resting desktop position.
                    // If destination == start (in-place hop on desktop), stay on desktop; otherwise return home.
                    if hypot(finalPosition.x - (currentPosition?.x ?? finalPosition.x),
                             finalPosition.y - (currentPosition?.y ?? finalPosition.y)) < 1 {
                        let displayID = activeDisplayID ?? 0
                        state = .restingOnDesktop(position: finalPosition, displayID: displayID)
                        return .settleAt(position: finalPosition, displayID: displayID)
                    }
                }
                state = .atHome
                currentPosition = nil
                activeDisplayID = nil
                return .returnImmediateToHome
            }
            let displayID = activeDisplayID ?? 0
            currentPosition = finalPosition
            state = .restingOnDesktop(position: finalPosition, displayID: displayID)
            return .settleAt(position: finalPosition, displayID: displayID)

        case .returningHome(let gen) where gen == callbackGeneration:
            state = .atHome
            currentPosition = nil
            activeDisplayID = nil
            return .returnImmediateToHome

        default:
            return .ignored
        }
    }

    /// Suspends the companion, cancelling any in-flight animation generation.
    @discardableResult
    mutating func suspend(reason: DesktopCompanionSuspensionReason,
                          visiblePosition: CGPoint? = nil) -> DesktopCompanionCommandResult {
        switch state {
        case .disabled:
            return .ignored
        case .suspended:
            return .ignored
        case .atHome:
            _ = nextGeneration()
            state = .suspended(reason: reason, wasOnDesktop: false, lastPosition: nil, displayID: nil)
            return .hideDesktopHost
        case .leavingHome, .returningHome:
            _ = nextGeneration()
            state = .suspended(reason: reason, wasOnDesktop: false, lastPosition: nil, displayID: activeDisplayID)
            currentPosition = nil
            return .hideDesktopHost
        case .moving, .restingOnDesktop:
            let pos = visiblePosition ?? currentPosition
            let displayID = activeDisplayID
            _ = nextGeneration()
            state = .suspended(reason: reason, wasOnDesktop: true, lastPosition: pos, displayID: displayID)
            return .hideDesktopHost
        }
    }

    /// Resumes from suspension, restoring only a valid state. Never replays stale animations.
    mutating func resume(displays: [DesktopCompanionDisplay],
                         characterSize: CGFloat) -> DesktopCompanionCommandResult {
        guard case .suspended(_, let wasOnDesktop, let lastPosition, let displayID) = state else {
            return .ignored
        }
        _ = nextGeneration()
        if wasOnDesktop, let displayID,
           let display = displays.first(where: { $0.id == displayID }),
           let lastPosition {
            let clamped = display.clampCenter(lastPosition, characterSize: characterSize)
            currentPosition = clamped
            activeDisplayID = display.id
            state = .restingOnDesktop(position: clamped, displayID: display.id)
            return .settleAt(position: clamped, displayID: display.id)
        }
        currentPosition = nil
        activeDisplayID = nil
        state = .atHome
        return .returnImmediateToHome
    }

    /// Handles display configuration changes (e.g. display disconnected or resized).
    mutating func displayConfigurationChanged(displays: [DesktopCompanionDisplay],
                                              characterSize: CGFloat) -> DesktopCompanionCommandResult {
        switch state {
        case .disabled, .atHome:
            return .ignored
        case .suspended(let reason, let wasOnDesktop, _, let displayID):
            if wasOnDesktop, let displayID, !displays.contains(where: { $0.id == displayID }) {
                state = .suspended(reason: reason, wasOnDesktop: false, lastPosition: nil, displayID: nil)
            }
            return .ignored
        case .leavingHome, .moving, .returningHome, .restingOnDesktop:
            guard let activeID = activeDisplayID,
                  let display = displays.first(where: { $0.id == activeID }) else {
                // Active display was disconnected: hide cleanly and return to home state.
                _ = nextGeneration()
                state = .atHome
                currentPosition = nil
                activeDisplayID = nil
                return .returnImmediateToHome
            }
            if case .restingOnDesktop(let pos, _) = state {
                let clamped = display.clampCenter(pos, characterSize: characterSize)
                if clamped != pos {
                    currentPosition = clamped
                    state = .restingOnDesktop(position: clamped, displayID: display.id)
                    return .settleAt(position: clamped, displayID: display.id)
                }
            }
            return .ignored
        }
    }
}

/// Lightweight bridge so `NotchService` and `NotchWindowHost` can coordinate
/// with `DesktopCompanionService` without pulling AppKit panel code into
/// standalone contract test targets.
final class DesktopCompanionBridge {
    static let shared = DesktopCompanionBridge()

    var suppressesIslandMascot: () -> Bool = { false }
    var wantsMediaMonitoring: () -> Bool = { false }
    var onSyncPreferences: () -> Void = {}
    var onStop: () -> Void = {}
    var onSuspendedChange: (Bool, DesktopCompanionSuspensionReason) -> Void = { _, _ in }
    var onMoodChange: (NotchMascotMood) -> Void = { _ in }
    var onSystemReaction: (NotchMascotReaction) -> Void = { _ in }
}
