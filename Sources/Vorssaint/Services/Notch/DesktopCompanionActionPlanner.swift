// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Action Priority & Compatibility

/// Strict priority order (highest numeric value wins):
/// 1. System safety & suspension
/// 2. Pointer avoidance
/// 3. Explicit user commands
/// 4. Important contextual reactions (media, new window)
/// 5. Autonomous exploration
/// 6. Idle gestures
enum DesktopCompanionActionPriority: Int, Comparable, Equatable {
    case idleGesture = 1
    case autonomousExploration = 2
    case contextualReaction = 3
    case userCommand = 4
    case pointerAvoidance = 5
    case systemSafety = 6

    static func < (lhs: DesktopCompanionActionPriority, rhs: DesktopCompanionActionPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum DesktopCompanionActionChannel: Equatable {
    case locomotion
    case expressionOrGesture
    case accessoryEffect
}

enum DesktopCompanionPlannedInterruptionPolicy: Equatable {
    case cancelPermanently
    case resumeLater
    case restartIfContextValid
}

struct DesktopCompanionPlannedAction: Equatable {
    let id: UUID
    let priority: DesktopCompanionActionPriority
    let channel: DesktopCompanionActionChannel
    let locomotion: DesktopCompanionLocomotion?
    let gesture: DesktopCompanionGesture?
    let effect: DesktopCompanionEffectKind?
    let destination: CGPoint?
    let targetDisplayID: CGDirectDisplayID?
    let targetWindowID: CGWindowID?
    let interruptionPolicy: DesktopCompanionPlannedInterruptionPolicy
    let coalesceKey: String?
    let expiresAt: TimeInterval

    init(id: UUID = UUID(),
         priority: DesktopCompanionActionPriority,
         channel: DesktopCompanionActionChannel,
         locomotion: DesktopCompanionLocomotion? = nil,
         gesture: DesktopCompanionGesture? = nil,
         effect: DesktopCompanionEffectKind? = nil,
         destination: CGPoint? = nil,
         targetDisplayID: CGDirectDisplayID? = nil,
         targetWindowID: CGWindowID? = nil,
         interruptionPolicy: DesktopCompanionPlannedInterruptionPolicy = .cancelPermanently,
         coalesceKey: String? = nil,
         expiresAt: TimeInterval) {
        self.id = id
        self.priority = priority
        self.channel = channel
        self.locomotion = locomotion
        self.gesture = gesture
        self.effect = effect
        self.destination = destination
        self.targetDisplayID = targetDisplayID
        self.targetWindowID = targetWindowID
        self.interruptionPolicy = interruptionPolicy
        self.coalesceKey = coalesceKey
        self.expiresAt = expiresAt
    }
}

enum DesktopCompanionSubmissionOutcome: Equatable {
    case acceptedImmediate(interrupted: DesktopCompanionPlannedAction?)
    case queued
    case coalesced
    case rejectedLowerPriority
    case rejectedExpired
}

/// Arbitrates concurrent locomotion, expression/gesture, and accessory requests.
/// Allows compatible channels (e.g. resting + blinking, floating + looking,
/// listening + musical notes) while preventing incompatible simultaneous movements.
struct DesktopCompanionActionPlanner {
    let maxPendingCount: Int
    private(set) var activeLocomotion: DesktopCompanionPlannedAction?
    private(set) var activeGesture: DesktopCompanionPlannedAction?
    private(set) var pendingQueue: [DesktopCompanionPlannedAction] = []

    init(maxPendingCount: Int = 6) {
        self.maxPendingCount = maxPendingCount
    }

    mutating func reset() {
        activeLocomotion = nil
        activeGesture = nil
        pendingQueue.removeAll()
    }

    mutating func pruneExpired(at now: TimeInterval) {
        pendingQueue.removeAll { $0.expiresAt <= now }
    }

    mutating func submit(_ action: DesktopCompanionPlannedAction,
                         at now: TimeInterval) -> DesktopCompanionSubmissionOutcome {
        pruneExpired(at: now)
        guard action.expiresAt > now else { return .rejectedExpired }

        // Coalesce repetitive events with the same coalesceKey in pending queue.
        if let key = action.coalesceKey,
           let idx = pendingQueue.firstIndex(where: { $0.coalesceKey == key }) {
            pendingQueue[idx] = action
            return .coalesced
        }

        switch action.channel {
        case .locomotion:
            if let current = activeLocomotion {
                if action.priority > current.priority || action.priority == .pointerAvoidance || action.priority == .userCommand {
                    let interrupted = current
                    if interrupted.interruptionPolicy == .resumeLater {
                        enqueueBounded(interrupted)
                    }
                    activeLocomotion = action
                    return .acceptedImmediate(interrupted: interrupted)
                }
                if action.priority < current.priority {
                    return .rejectedLowerPriority
                }
                // Equal priority locomotion does not stack simultaneously; queue if room.
                enqueueBounded(action)
                return .queued
            }
            activeLocomotion = action
            return .acceptedImmediate(interrupted: nil)

        case .expressionOrGesture:
            if let current = activeGesture {
                if action.priority >= current.priority {
                    let interrupted = current
                    activeGesture = action
                    return .acceptedImmediate(interrupted: interrupted)
                }
                return .rejectedLowerPriority
            }
            activeGesture = action
            return .acceptedImmediate(interrupted: nil)

        case .accessoryEffect:
            // Accessory effects are compatible with locomotion and gestures.
            return .acceptedImmediate(interrupted: nil)
        }
    }

    mutating func completeLocomotion(at now: TimeInterval) -> DesktopCompanionPlannedAction? {
        activeLocomotion = nil
        return popNextEligible(for: .locomotion, at: now)
    }

    mutating func completeGesture(at now: TimeInterval) -> DesktopCompanionPlannedAction? {
        activeGesture = nil
        return popNextEligible(for: .expressionOrGesture, at: now)
    }

    private mutating func popNextEligible(for channel: DesktopCompanionActionChannel,
                                          at now: TimeInterval) -> DesktopCompanionPlannedAction? {
        pruneExpired(at: now)
        guard let bestIndex = pendingQueue.indices
            .filter({ pendingQueue[$0].channel == channel })
            .max(by: { pendingQueue[$0].priority < pendingQueue[$1].priority }) else {
            return nil
        }
        let next = pendingQueue.remove(at: bestIndex)
        if channel == .locomotion {
            activeLocomotion = next
        } else if channel == .expressionOrGesture {
            activeGesture = next
        }
        return next
    }

    private mutating func enqueueBounded(_ action: DesktopCompanionPlannedAction) {
        pendingQueue.append(action)
        if pendingQueue.count > maxPendingCount {
            // Drop lowest priority oldest item.
            if let minIdx = pendingQueue.indices.min(by: { pendingQueue[$0].priority < pendingQueue[$1].priority }) {
                pendingQueue.remove(at: minIdx)
            }
        }
    }
}
