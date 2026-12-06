// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

struct DesktopCompanionPointerSample: Equatable {
    let position: CGPoint
    let timestamp: TimeInterval
}

enum DesktopCompanionAvoidanceDecision: Equatable {
    case none
    case retreat(destination: CGPoint, useHop: Bool)
    case temporaryFadeOut
}

struct DesktopCompanionPointerAvoidanceConfig: Equatable {
    var safetyRadius: CGFloat
    var anticipationRadius: CGFloat
    var lookaheadSeconds: TimeInterval = 0.24
    var cooldownSeconds: TimeInterval = 1.6
    var hysteresisReleaseMultiplier: CGFloat = 1.35

    init(characterSize: CGFloat, accessoryPadding: CGFloat = 12, safetyRadius: CGFloat? = nil) {
        let bodyRadius = characterSize / 2 + accessoryPadding
        self.safetyRadius = safetyRadius ?? max(28, bodyRadius + 16)
        self.anticipationRadius = self.safetyRadius + 44
    }
}

/// Pure deterministic predictor & retreat planner for non-intercepting pointer avoidance.
struct DesktopCompanionPointerAvoidance {
    private(set) var samples: [DesktopCompanionPointerSample] = []
    private(set) var lastRetreatAt: TimeInterval = -.infinity
    private(set) var isTemporarilyFaded: Bool = false
    private(set) var fadedSince: TimeInterval = -.infinity

    mutating func reset() {
        samples.removeAll()
        lastRetreatAt = -.infinity
        isTemporarilyFaded = false
        fadedSince = -.infinity
    }

    mutating func recordSample(_ position: CGPoint, at timestamp: TimeInterval) {
        if let last = samples.last, timestamp <= last.timestamp {
            return
        }
        samples.append(DesktopCompanionPointerSample(position: position, timestamp: timestamp))
        if samples.count > 6 {
            samples.removeFirst(samples.count - 6)
        }
    }

    /// Estimates pointer velocity (points/sec) from recent bounded samples.
    func estimatedVelocity() -> CGVector {
        guard samples.count >= 2,
              let first = samples.first,
              let last = samples.last else {
            return .zero
        }
        let dt = last.timestamp - first.timestamp
        guard dt > 0.01 && dt < 1.0 else { return .zero }
        return CGVector(
            dx: (last.position.x - first.position.x) / CGFloat(dt),
            dy: (last.position.y - first.position.y) / CGFloat(dt)
        )
    }

    /// Evaluates whether the pointer threatens the companion's occupied bounds
    /// and selects a safe perpendicular/away retreat destination, or `.temporaryFadeOut`
    /// when no safe retreat exists.
    mutating func evaluate(
        pointer: CGPoint,
        companionCenter: CGPoint,
        characterSize: CGFloat,
        display: DesktopCompanionDisplay,
        avoidingWindows: [CGRect] = [],
        config: DesktopCompanionPointerAvoidanceConfig,
        explicitInteractionMode: Bool,
        at now: TimeInterval
    ) -> DesktopCompanionAvoidanceDecision {
        recordSample(pointer, at: now)

        guard !explicitInteractionMode else {
            isTemporarilyFaded = false
            return .none
        }

        let distance = hypot(pointer.x - companionCenter.x, pointer.y - companionCenter.y)

        // If faded out, remain clear until pointer leaves hysteresis zone.
        if isTemporarilyFaded {
            if distance >= config.safetyRadius * config.hysteresisReleaseMultiplier,
               now - fadedSince >= 1.0 {
                isTemporarilyFaded = false
            }
            return .none
        }

        // Cooldown prevents jitter and mouse-chasing loops.
        if now - lastRetreatAt < config.cooldownSeconds {
            return .none
        }

        let velocity = estimatedVelocity()
        let speed = hypot(velocity.dx, velocity.dy)
        let predictedPointer = CGPoint(
            x: pointer.x + velocity.dx * CGFloat(config.lookaheadSeconds),
            y: pointer.y + velocity.dy * CGFloat(config.lookaheadSeconds)
        )
        let predictedDistance = hypot(predictedPointer.x - companionCenter.x,
                                      predictedPointer.y - companionCenter.y)

        // Check if pointer is already inside safety radius OR approaching into anticipation region.
        let insideSafety = distance <= config.safetyRadius
        let approaching = distance <= config.anticipationRadius
            && speed > 24
            && predictedDistance < distance - 4
            && predictedDistance <= config.safetyRadius * 1.15

        guard insideSafety || approaching else {
            return .none
        }

        if let destination = selectRetreatDestination(
            from: companionCenter,
            pointer: pointer,
            velocity: velocity,
            characterSize: characterSize,
            display: display,
            avoidingWindows: avoidingWindows,
            config: config
        ) {
            lastRetreatAt = now
            return .retreat(destination: destination, useHop: insideSafety)
        }

        lastRetreatAt = now
        isTemporarilyFaded = true
        fadedSince = now
        return .temporaryFadeOut
    }

    private func selectRetreatDestination(
        from center: CGPoint,
        pointer: CGPoint,
        velocity: CGVector,
        characterSize: CGFloat,
        display: DesktopCompanionDisplay,
        avoidingWindows: [CGRect],
        config: DesktopCompanionPointerAvoidanceConfig
    ) -> CGPoint? {
        let bounds = display.safeCenterBounds(characterSize: characterSize)
        let retreatDistance = max(config.safetyRadius * 1.85, characterSize * 2.5)

        // Away vector from pointer to companion.
        var awayX = center.x - pointer.x
        var awayY = center.y - pointer.y
        let awayLen = hypot(awayX, awayY)
        if awayLen > 0.001 {
            awayX /= awayLen
            awayY /= awayLen
        } else {
            awayX = 0
            awayY = 1
        }

        // Trajectory unit vector (if pointer is moving).
        let speed = hypot(velocity.dx, velocity.dy)
        let velUnit: CGVector = speed > 24
            ? CGVector(dx: velocity.dx / speed, dy: velocity.dy / speed)
            : CGVector(dx: -awayX, dy: -awayY)

        // Perpendicular vectors to pointer trajectory (preferred so we step aside
        // rather than moving into the user's apparent destination).
        let perp1 = CGVector(dx: -velUnit.dy, dy: velUnit.dx)
        let perp2 = CGVector(dx: velUnit.dy, dy: -velUnit.dx)

        let candidateDirections: [CGVector] = [
            perp1,
            perp2,
            CGVector(dx: (perp1.dx + awayX) * 0.7, dy: (perp1.dy + awayY) * 0.7),
            CGVector(dx: (perp2.dx + awayX) * 0.7, dy: (perp2.dy + awayY) * 0.7),
            CGVector(dx: awayX, dy: awayY),
        ]

        let predictedEnd = CGPoint(
            x: pointer.x + velUnit.dx * retreatDistance,
            y: pointer.y + velUnit.dy * retreatDistance
        )

        var bestCandidate: (point: CGPoint, score: CGFloat)?
        for dir in candidateDirections {
            let len = hypot(dir.dx, dir.dy)
            guard len > 0.001 else { continue }
            let nx = dir.dx / len
            let ny = dir.dy / len
            let raw = CGPoint(x: center.x + nx * retreatDistance, y: center.y + ny * retreatDistance)
            let clamped = display.clampCenter(raw, characterSize: characterSize)

            let distFromCenter = hypot(clamped.x - center.x, clamped.y - center.y)
            let distFromPointer = hypot(clamped.x - pointer.x, clamped.y - pointer.y)
            let distFromPredicted = hypot(clamped.x - predictedEnd.x, clamped.y - predictedEnd.y)

            // Must actually move meaningfully clear of the pointer and bounds edge.
            guard distFromCenter >= characterSize * 1.1,
                  distFromPointer >= config.safetyRadius * 1.25,
                  bounds.contains(clamped) else {
                continue
            }

            // Avoid retreating directly into top-left window control strip.
            let hitsTitleControls = avoidingWindows.contains { win in
                let controlStrip = CGRect(x: win.minX, y: win.maxY - 34, width: min(96, win.width * 0.3), height: 34)
                return controlStrip.insetBy(dx: -16, dy: -16).contains(clamped)
            }
            if hitsTitleControls { continue }

            let score = distFromPointer + distFromPredicted * 0.7
            if bestCandidate == nil || score > bestCandidate!.score {
                bestCandidate = (clamped, score)
            }
        }
        return bestCandidate?.point
    }
}
