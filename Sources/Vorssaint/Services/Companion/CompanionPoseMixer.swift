// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Multi-track, interruptible animation mixer supporting both stepped pixel-art
/// and smooth vector rigs. World-space navigation is handled separately.
struct CompanionPoseMixer {
    typealias Pose = [String: [Double]]

    private(set) var pack: CharacterPack
    private(set) var currentClip: AnimationClip
    private(set) var clipStartedAt: TimeInterval
    private var sourcePose: Pose = [:]
    private var blendDuration: TimeInterval = 0
    private var lastSampledAt: TimeInterval = 0
    private var firedMarkers: Set<String> = []
    private var completionNotified: Bool = false

    // Independent expression, gaze, and blink overlay state
    private(set) var expressionState: CompanionExpressionState = CompanionExpressionState()
    private var nextBlinkAt: TimeInterval = 2.8
    private var blinkEndsAt: TimeInterval = 0
    private var blinkSeed: UInt64 = 0x517cc1b727220a95

    var onClipCompleted: ((String) -> Void)?
    var onMarkerReached: ((String, String) -> Void)?

    /// Current frame index when playing a frame-based character pack.
    private(set) var currentFrameIndex: Int = 0
    /// Optional explicit frame override (used during reversible presentation transitions).
    var overrideFrameIndex: Int?
    var overrideClipID: String?

    init(pack: CharacterPack, at time: TimeInterval = 0) {
        self.pack = pack
        self.currentClip = pack.resolveClip(for: .idle)
        self.clipStartedAt = time
        self.lastSampledAt = time
        self.nextBlinkAt = time + 2.5
    }

    mutating func updatePack(_ newPack: CharacterPack, at time: TimeInterval) {
        guard newPack.id != pack.id else { return }
        pack = newPack
        sourcePose = [:]
        _ = play(newPack.resolveClip(for: .idle).id, at: time, reducedMotion: false, immediate: true)
    }

    mutating func setExpression(_ expression: CompanionExpression, gaze: CGPoint? = nil) {
        expressionState.expression = expression
        if let gaze {
            let maxX = max(0.5, pack.capabilities.gazeLimits.maxX)
            let maxY = max(0.5, pack.capabilities.gazeLimits.maxY)
            expressionState.gaze = CGPoint(
                x: max(-1, min(1, gaze.x / maxX)),
                y: max(-1, min(1, gaze.y / maxY))
            )
        }
    }

    mutating func setNormalizedGaze(_ normalizedGaze: CGPoint) {
        expressionState.gaze = CGPoint(
            x: max(-1, min(1, normalizedGaze.x)),
            y: max(-1, min(1, normalizedGaze.y))
        )
    }

    var isClipComplete: Bool {
        guard !currentClip.loop else { return false }
        return lastSampledAt >= clipStartedAt + currentClip.duration
    }

    var activeAccessories: [String] {
        let pose = samplePoseOnly(at: lastSampledAt, reducedMotion: false)
        return pack.props.compactMap { prop in
            guard let tuple = pose[prop.id], tuple.count == 6, tuple[5] > 0.05 else { return nil }
            return prop.id
        }
    }

    @discardableResult
    mutating func play(_ clipID: String, at time: TimeInterval, reducedMotion: Bool = false, immediate: Bool = false) -> Bool {
        guard let next = pack.clip(clipID) else { return false }
        sourcePose = samplePoseOnly(at: time, reducedMotion: reducedMotion)
        currentClip = next
        clipStartedAt = time
        lastSampledAt = time
        firedMarkers.removeAll()
        completionNotified = false

        let isStepped = pack.artStyle == .pixel || next.interpolation == "stepped"
        if reducedMotion || immediate || isStepped {
            blendDuration = 0
        } else if clipID == pack.resolveIntentName(for: .yield) {
            blendDuration = pack.transition?.yieldSeconds ?? 0.09
        } else {
            blendDuration = pack.transition?.blendSeconds ?? 0.22
        }
        return true
    }

    mutating func playIntent(_ intent: CompanionIntent, at time: TimeInterval, reducedMotion: Bool = false, immediate: Bool = false) -> Bool {
        let clip = pack.resolveClip(for: intent)
        return play(clip.id, at: time, reducedMotion: reducedMotion, immediate: immediate)
    }

    /// Advances timeline state (markers, completion, natural blink) and returns the composed pose + expression.
    mutating func sample(at time: TimeInterval, reducedMotion: Bool = false) -> (pose: Pose, expression: CompanionExpressionState) {
        lastSampledAt = time
        let elapsed = max(0, time - clipStartedAt)

        // Check animation markers & completion
        if let markers = currentClip.markers, currentClip.duration > 0 {
            let norm = currentClip.loop
                ? (elapsed.truncatingRemainder(dividingBy: currentClip.duration) / currentClip.duration)
                : min(1.0, elapsed / currentClip.duration)
            for marker in markers where !firedMarkers.contains(marker.name) && norm >= marker.time {
                firedMarkers.insert(marker.name)
                onMarkerReached?(currentClip.id, marker.name)
            }
        }
        if !currentClip.loop && !completionNotified && elapsed >= currentClip.duration {
            completionNotified = true
            onClipCompleted?(currentClip.id)
        }

        // Update automatic blinking on the expression channel without fighting body clips
        updateBlink(at: time, reducedMotion: reducedMotion)

        let pose = samplePoseOnly(at: time, reducedMotion: reducedMotion)
        if pack.isFrameBased, let fclip = pack.frameClip(overrideClipID ?? currentClip.id) {
            if let overrideIdx = overrideFrameIndex {
                currentFrameIndex = max(0, min(fclip.frames.count - 1, overrideIdx))
            } else if reducedMotion {
                currentFrameIndex = 0
            } else {
                currentFrameIndex = Self.frameIndex(for: fclip, elapsedMs: elapsed * 1000.0)
            }
        }
        var effectiveExpression = expressionState
        if let keyExpr = currentKeyExpression(at: elapsed),
           let parsed = CompanionExpression(rawValue: keyExpr) {
            // Clip-authored keyframe expression overrides neutral, while explicit reactions take precedence
            if effectiveExpression.expression == .neutral {
                effectiveExpression.expression = parsed
            }
        }
        if reducedMotion {
            effectiveExpression.isBlinking = false
        }
        return (pose, effectiveExpression)
    }

    func samplePoseOnly(at time: TimeInterval, reducedMotion: Bool) -> Pose {
        let isStepped = pack.artStyle == .pixel || currentClip.interpolation == "stepped"
        let elapsed = max(0, time - clipStartedAt)
        let target: Pose
        if reducedMotion {
            target = pack.resolveClip(for: .idle).keys.first?.pose ?? [:]
        } else {
            target = Self.sampleClip(currentClip, at: elapsed, stepped: isStepped)
        }

        let blendT: Double
        if reducedMotion || isStepped || blendDuration <= 0 {
            blendT = 1.0
        } else {
            blendT = min(1.0, elapsed / blendDuration)
        }
        let w = blendT * blendT * (3.0 - 2.0 * blendT)

        let allIDs = pack.rig.allNodeIDs + pack.props.map(\.id)
        var result = Pose()
        result.reserveCapacity(allIDs.count)
        for id in allIDs {
            let a = sourcePose[id] ?? Self.neutralTuple(for: id, pack: pack)
            let b = target[id] ?? Self.neutralTuple(for: id, pack: pack)
            if w >= 1.0 {
                result[id] = b
            } else {
                result[id] = [
                    a[0] + (b[0] - a[0]) * w,
                    a[1] + (b[1] - a[1]) * w,
                    a[2] + (b[2] - a[2]) * w,
                    a[3] + (b[3] - a[3]) * w,
                    a[4] + (b[4] - a[4]) * w,
                    a[5] + (b[5] - a[5]) * w,
                ]
            }
        }
        return result
    }

    private mutating func updateBlink(at time: TimeInterval, reducedMotion: Bool) {
        guard !reducedMotion, expressionState.expression.allowsAutomaticBlink else {
            expressionState.isBlinking = false
            return
        }
        if time < blinkEndsAt {
            expressionState.isBlinking = true
            return
        }
        expressionState.isBlinking = false
        if time >= nextBlinkAt {
            expressionState.isBlinking = true
            blinkEndsAt = time + 0.13
            blinkSeed = blinkSeed &* 6364136223846793005 &+ 1442695040888963407
            let unit = Double(blinkSeed >> 11) / 9007199254740992.0
            // Occasional quick double-blink (15% chance)
            nextBlinkAt = unit < 0.15 ? (time + 0.28) : (time + 2.4 + unit * 3.8)
        }
    }

    private func currentKeyExpression(at elapsed: TimeInterval) -> String? {
        guard currentClip.duration > 0, !currentClip.keys.isEmpty else { return nil }
        let t = currentClip.loop
            ? max(0, elapsed).truncatingRemainder(dividingBy: currentClip.duration) / currentClip.duration
            : min(1.0, max(0, elapsed / currentClip.duration))
        var active: String?
        for key in currentClip.keys where key.time <= t {
            if let expr = key.expression { active = expr }
        }
        return active
    }

    static func neutralTuple(for id: String, pack: CharacterPack) -> [Double] {
        let isAccessory = pack.props.contains { $0.id == id }
        return [0, 0, 0, 1, 1, isAccessory ? 0 : 1]
    }

    static func sampleClip(_ clip: AnimationClip, at elapsed: TimeInterval, stepped: Bool) -> Pose {
        guard let first = clip.keys.first, let last = clip.keys.last, clip.duration > 0 else {
            return [:]
        }
        let t = clip.loop
            ? max(0, elapsed).truncatingRemainder(dividingBy: clip.duration) / clip.duration
            : min(1.0, max(0, elapsed / clip.duration))
        if t >= last.time { return last.pose }
        guard let hi = clip.keys.firstIndex(where: { $0.time > t }), hi > 0 else {
            return first.pose
        }
        let a = clip.keys[hi - 1]
        let b = clip.keys[hi]
        if stepped || a.easing == "stepped" {
            return a.pose
        }
        let span = max(0.0001, b.time - a.time)
        let u = (t - a.time) / span
        let f = solveEaseInOutCubicBezier(u)
        var out = Pose()
        for (key, startVec) in a.pose {
            if let endVec = b.pose[key], startVec.count == 6, endVec.count == 6 {
                out[key] = [
                    startVec[0] + (endVec[0] - startVec[0]) * f,
                    startVec[1] + (endVec[1] - startVec[1]) * f,
                    startVec[2] + (endVec[2] - startVec[2]) * f,
                    startVec[3] + (endVec[3] - startVec[3]) * f,
                    startVec[4] + (endVec[4] - startVec[4]) * f,
                    startVec[5] + (endVec[5] - startVec[5]) * f,
                ]
            } else {
                out[key] = startVec
            }
        }
        return out
    }

    static func frameIndex(for clip: FrameAnimationClip, elapsedMs: Double) -> Int {
        guard !clip.frames.isEmpty else { return 0 }
        let total = Double(max(1, clip.frames.reduce(0) { $0 + $1.durationMs }))
        let effectiveMs: Double
        if clip.loop {
            effectiveMs = elapsedMs.truncatingRemainder(dividingBy: total)
        } else {
            if elapsedMs >= total {
                return clip.frames.count - 1
            }
            effectiveMs = max(0, elapsedMs)
        }
        var acc = 0.0
        for (idx, frame) in clip.frames.enumerated() {
            acc += Double(frame.durationMs)
            if effectiveMs < acc {
                return idx
            }
        }
        return clip.frames.count - 1
    }

    private static func solveEaseInOutCubicBezier(_ u: Double) -> Double {
        func bezier(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * p1 + 3 * (1 - t) * t * t * p2 + t * t * t
        }
        var lo = 0.0
        var high = 1.0
        for _ in 0..<16 {
            let mid = (lo + high) * 0.5
            if bezier(mid, 0.42, 0.58) < u { lo = mid } else { high = mid }
        }
        return bezier((lo + high) * 0.5, 0.0, 1.0)
    }
}
