// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct CompanionPresentationTransitionOutcome: Equatable, Sendable {
    let completed: Bool
    let newState: CompanionPresentationState
    let settledMode: CompanionPresentationMode?
    let pendingIntent: CompanionIntent?
    let pendingClipID: String?
    let generation: UInt64
}

/// Pure, deterministic state machine governing character presentation modes (`face` <-> `body`),
/// reversible mid-transition playback, authored frame durations, dwell times, and cooldowns.
struct CompanionPresentationController: Equatable, Sendable {
    private(set) var pack: CharacterPack
    private(set) var state: CompanionPresentationState
    private(set) var currentClipID: String?
    private(set) var currentFrameIndex: Int = 0
    private(set) var playbackDirection: Int = 0 // +1 expanding, -1 collapsing, 0 settled
    private(set) var elapsedInFrameMs: Double = 0
    private(set) var requestedMode: CompanionPresentationMode
    private(set) var pendingIntent: CompanionIntent?
    private(set) var pendingClipID: String?
    private(set) var transitionGeneration: UInt64 = 0

    private(set) var enteredBodyAt: TimeInterval = -.infinity
    private(set) var lastExcursionEndedAt: TimeInterval = -.infinity
    private(set) var quietRestStartedAt: TimeInterval?

    init(pack: CharacterPack, at now: TimeInterval = 0) {
        self.pack = pack
        if let pres = pack.presentation, pres.supportsMultipleModes {
            let initial = CompanionPresentationMode(rawValue: pres.initialMode) ?? .face
            self.requestedMode = initial
            self.state = initial == .face ? .face : .body
            if initial == .body {
                self.enteredBodyAt = now
            }
        } else {
            self.requestedMode = .body
            self.state = .body
            self.enteredBodyAt = now
        }
    }

    mutating func setPack(_ newPack: CharacterPack, at now: TimeInterval) {
        pack = newPack
        transitionGeneration &+= 1
        pendingIntent = nil
        pendingClipID = nil
        currentClipID = nil
        currentFrameIndex = 0
        playbackDirection = 0
        elapsedInFrameMs = 0
        quietRestStartedAt = nil

        if let pres = newPack.presentation, pres.supportsMultipleModes {
            let initial = CompanionPresentationMode(rawValue: pres.initialMode) ?? .face
            requestedMode = initial
            state = initial == .face ? .face : .body
            enteredBodyAt = initial == .body ? now : -.infinity
        } else {
            requestedMode = .body
            state = .body
            enteredBodyAt = now
        }
    }

    /// Requests a target presentation mode (`face` or `body`).
    /// Repeated requests for the same mode do not restart an active or settled transition.
    /// Requests for the opposite mode during an active transition reverse cleanly from the current frame.
    @discardableResult
    mutating func requestMode(_ target: CompanionPresentationMode,
                              at now: TimeInterval,
                              reducedMotion: Bool,
                              pendingIntent: CompanionIntent? = nil,
                              pendingClipID: String? = nil,
                              explicit: Bool = false) -> CompanionPresentationTransitionOutcome {
        guard pack.supportsMultiModePresentation, let pres = pack.presentation else {
            // Single-mode character: immediately fulfill pending action without mode change
            return CompanionPresentationTransitionOutcome(
                completed: true,
                newState: state,
                settledMode: state.settledMode ?? .body,
                pendingIntent: pendingIntent,
                pendingClipID: pendingClipID,
                generation: transitionGeneration
            )
        }

        // Enforce dwell time for non-explicit collapse requests
        if target == .face && !explicit && state == .body {
            guard canCollapseAutonomously(at: now, explicit: false) else {
                return CompanionPresentationTransitionOutcome(
                    completed: false,
                    newState: state,
                    settledMode: nil,
                    pendingIntent: nil,
                    pendingClipID: nil,
                    generation: transitionGeneration
                )
            }
        }

        // Repeated request for already-settled or already-in-progress target mode
        if (target == .body && (state == .body || state == .expanding))
            || (target == .face && (state == .face || state == .collapsing)) {
            if let pendingIntent { self.pendingIntent = pendingIntent }
            if let pendingClipID { self.pendingClipID = pendingClipID }
            if state.settledMode == target {
                let intentOut = self.pendingIntent
                let clipOut = self.pendingClipID
                self.pendingIntent = nil
                self.pendingClipID = nil
                return CompanionPresentationTransitionOutcome(
                    completed: true,
                    newState: state,
                    settledMode: target,
                    pendingIntent: intentOut,
                    pendingClipID: clipOut,
                    generation: transitionGeneration
                )
            }
            return CompanionPresentationTransitionOutcome(
                completed: false,
                newState: state,
                settledMode: nil,
                pendingIntent: nil,
                pendingClipID: nil,
                generation: transitionGeneration
            )
        }

        transitionGeneration &+= 1
        requestedMode = target
        self.pendingIntent = pendingIntent
        self.pendingClipID = pendingClipID
        quietRestStartedAt = nil

        if reducedMotion {
            return finishImmediately(target: target, at: now)
        }

        let enterID = pres.enterClip ?? "expand"
        let exitID = pres.exitClip ?? "collapse"

        if target == .body {
            let enterCount = pack.frameClip(enterID)?.frames.count ?? 0
            guard enterCount > 0 else {
                return finishImmediately(target: .body, at: now)
            }
            if state == .collapsing {
                // Reverse mid-collapse: mirror frame index into expand clip
                let exitCount = pack.frameClip(exitID)?.frames.count ?? enterCount
                let mirrored = max(0, min(enterCount - 1, (exitCount - 1) - currentFrameIndex))
                currentFrameIndex = mirrored
            } else {
                currentFrameIndex = 0
                elapsedInFrameMs = 0
            }
            state = .expanding
            currentClipID = enterID
            playbackDirection = 1
        } else {
            let exitCount = pack.frameClip(exitID)?.frames.count ?? 0
            guard exitCount > 0 else {
                return finishImmediately(target: .face, at: now)
            }
            if state == .expanding {
                // Reverse mid-expand: mirror frame index into collapse clip
                let enterCount = pack.frameClip(enterID)?.frames.count ?? exitCount
                let mirrored = max(0, min(exitCount - 1, (enterCount - 1) - currentFrameIndex))
                currentFrameIndex = mirrored
            } else {
                currentFrameIndex = 0
                elapsedInFrameMs = 0
            }
            state = .collapsing
            currentClipID = exitID
            playbackDirection = -1
        }

        return CompanionPresentationTransitionOutcome(
            completed: false,
            newState: state,
            settledMode: nil,
            pendingIntent: nil,
            pendingClipID: nil,
            generation: transitionGeneration
        )
    }

    /// Advances an active transition by `dtSeconds`, respecting authored frame durations.
    mutating func advance(dtSeconds: TimeInterval, at now: TimeInterval) -> CompanionPresentationTransitionOutcome? {
        guard state.isTransitioning, let clipID = currentClipID,
              let clip = pack.frameClip(clipID), !clip.frames.isEmpty else {
            return nil
        }

        let dtMs = max(0, dtSeconds * 1000.0)
        elapsedInFrameMs += dtMs

        while currentFrameIndex < clip.frames.count {
            let frameDurationMs = Double(max(1, clip.frames[currentFrameIndex].durationMs))
            if elapsedInFrameMs < frameDurationMs {
                return nil
            }
            elapsedInFrameMs -= frameDurationMs
            if currentFrameIndex + 1 < clip.frames.count {
                currentFrameIndex += 1
            } else {
                return finishImmediately(target: requestedMode, at: now)
            }
        }
        return finishImmediately(target: requestedMode, at: now)
    }

    /// Completes an active transition only if `generation` matches the current token.
    /// Stale completion events are safely ignored.
    mutating func completeIfMatching(generation: UInt64, at now: TimeInterval) -> CompanionPresentationTransitionOutcome? {
        guard generation == transitionGeneration, state.isTransitioning else {
            return nil
        }
        return finishImmediately(target: requestedMode, at: now)
    }

    /// Immediately preempts any active transition for cursor safety or lifecycle suspension.
    mutating func preemptForSafety(resetToFace: Bool, at now: TimeInterval) {
        transitionGeneration &+= 1
        pendingIntent = nil
        pendingClipID = nil
        currentClipID = nil
        currentFrameIndex = 0
        playbackDirection = 0
        elapsedInFrameMs = 0
        quietRestStartedAt = nil

        if pack.supportsMultiModePresentation && resetToFace {
            state = .face
            requestedMode = .face
            lastExcursionEndedAt = now
        } else if !pack.supportsMultiModePresentation {
            state = .body
            requestedMode = .body
        }
    }

    func canCollapseAutonomously(at now: TimeInterval, explicit: Bool) -> Bool {
        if explicit { return true }
        guard let pres = pack.presentation else { return true }
        return (now - enteredBodyAt) >= pres.minimumBodyDwellSeconds
    }

    func requiresBodyMode(for intent: CompanionIntent) -> Bool {
        guard pack.supportsMultiModePresentation, let pres = pack.presentation else { return false }
        if let faceOnly = pres.faceOnlyIntents, faceOnly.contains(intent.rawValue) {
            return false
        }
        if let bodyIntents = pres.bodyIntents {
            let key: String
            switch intent {
            case .walk: key = "travel"
            case .music: key = "mediaMusic"
            case .watch: key = "mediaVideo"
            case .sleep: key = "rest"
            default: key = intent.rawValue
            }
            if bodyIntents.contains(key) || bodyIntents.contains(intent.rawValue) {
                return true
            }
        }
        switch intent {
        case .walk, .hop, .jump, .investigate, .greet, .pet, .hug, .flower, .grapple, .glide, .perch, .celebrate:
            return true
        case .idle, .blink, .doubleBlink, .lookAround:
            return false
        default:
            return false
        }
    }

    // MARK: - Compact Desktop Presentation

    mutating func updateQuietRestTracking(at now: TimeInterval,
                                          isStationaryAtSafeAnchor: Bool,
                                          isIncompatibleActivity: Bool) {
        guard pack.supportsMultiModePresentation,
              state == .body,
              isStationaryAtSafeAnchor,
              !isIncompatibleActivity else {
            quietRestStartedAt = nil
            return
        }
        if quietRestStartedAt == nil {
            quietRestStartedAt = now
        }
    }

    func isEligibleForCompactDesktopCollapse(at now: TimeInterval,
                                             compactDesktopEnabled: Bool,
                                             isStationaryAtSafeAnchor: Bool,
                                             isIncompatibleActivity: Bool) -> Bool {
        guard compactDesktopEnabled,
              pack.supportsMultiModePresentation,
              let pres = pack.presentation,
              state == .body,
              isStationaryAtSafeAnchor,
              !isIncompatibleActivity,
              let restStart = quietRestStartedAt else {
            return false
        }
        let idleThreshold = pres.compactEligibleAfterIdleSeconds
        return (now - restStart) >= idleThreshold && canCollapseAutonomously(at: now, explicit: false)
    }

    // MARK: - Private

    private mutating func finishImmediately(target: CompanionPresentationMode,
                                            at now: TimeInterval) -> CompanionPresentationTransitionOutcome {
        let intentOut = pendingIntent
        let clipOut = pendingClipID
        pendingIntent = nil
        pendingClipID = nil
        currentClipID = nil
        currentFrameIndex = 0
        playbackDirection = 0
        elapsedInFrameMs = 0

        if target == .body {
            state = .body
            enteredBodyAt = now
        } else {
            state = .face
            lastExcursionEndedAt = now
        }

        return CompanionPresentationTransitionOutcome(
            completed: true,
            newState: state,
            settledMode: target,
            pendingIntent: intentOut,
            pendingClipID: clipOut,
            generation: transitionGeneration
        )
    }
}
