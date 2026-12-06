// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum CompanionDestination: Equatable, Sendable {
    case home
    case window(CGWindowID)
    case display(CGDirectDisplayID)
    case safeRest
    case awayFromPointer
}

struct CompanionDecision: Equatable, Sendable {
    let intent: CompanionIntent
    let clipID: String
    let expression: CompanionExpression
    let destination: CompanionDestination?
    let lifecycle: CompanionLifecycleState
    let priority: CompanionBehaviorPriority
    let hidden: Bool
    let ignoresMouseEvents: Bool
    let reducedMotion: Bool
    let interruptionReason: String?
    let generation: UInt64
}

struct CompanionActivityRecord: Equatable, Sendable {
    let identifier: String
    let startedAt: TimeInterval
    let endedAt: TimeInterval
}

/// Tracks recent autonomous activities & per-behavior cooldowns to prevent mechanical repetition.
struct CompanionActivityHistory: Equatable, Sendable {
    private(set) var recent: [CompanionActivityRecord] = []
    private(set) var lastCompletedAt: [String: TimeInterval] = [:]
    let maxRecords: Int

    init(maxRecords: Int = 12) {
        self.maxRecords = maxRecords
    }

    mutating func record(identifier: String, startedAt: TimeInterval, endedAt: TimeInterval) {
        recent.append(CompanionActivityRecord(identifier: identifier, startedAt: startedAt, endedAt: endedAt))
        if recent.count > maxRecords {
            recent.removeFirst(recent.count - maxRecords)
        }
        lastCompletedAt[identifier] = endedAt
    }

    func isOnCooldown(_ identifier: String, cooldown: TimeInterval, at now: TimeInterval) -> Bool {
        guard let last = lastCompletedAt[identifier] else { return false }
        return (now - last) < cooldown
    }

    func wasMostRecent(_ identifier: String) -> Bool {
        recent.last?.identifier == identifier
    }

    mutating func reset() {
        recent.removeAll()
        lastCompletedAt.removeAll()
    }
}

/// Character-independent behavior scheduler with deterministic seeded randomness.
/// Decides *what* the companion intends to do; the active `CharacterPack` resolves *how*.
struct CompanionBehaviorEngine {
    private(set) var pack: CharacterPack
    private(set) var state: CompanionEntityState
    private(set) var history = CompanionActivityHistory()

    private var rng: DesktopCompanionSeededRNG
    private var lastUpdateAt: TimeInterval = -.infinity
    private var actionUntil: TimeInterval = 0
    private var nextAutonomyAt: TimeInterval = 0
    private var lastReactionAt: TimeInterval = -.infinity
    private var lastSystemEventKind: String?
    private var lastMediaKind: DesktopCompanionMediaKind = .none
    private var currentPriority: CompanionBehaviorPriority = .idle
    private var currentTarget: CompanionDestination?
    private var lastInterruptionReason: String?
    private var activeCompositeSteps: [CompositeBehaviorStep] = []
    private var activeBehaviorID: String?
    private var activeBehaviorStartedAt: TimeInterval = 0

    init(pack: CharacterPack, seed: UInt64 = 42) {
        self.pack = pack
        self.rng = DesktopCompanionSeededRNG(seed: seed)
        self.state = CompanionEntityState(
            characterID: pack.id,
            lifecycle: .atHome,
            currentIntent: .idle,
            currentAnimation: pack.resolveClip(for: .idle).id,
            energy: pack.traits.energy,
            curiosity: pack.traits.curiosity
        )
    }

    mutating func setPack(_ newPack: CharacterPack, at now: TimeInterval) {
        guard newPack.id != pack.id else { return }
        pack = newPack
        state.characterID = newPack.id
        state.energy = newPack.traits.energy
        state.curiosity = newPack.traits.curiosity
        activeCompositeSteps.removeAll()
        activeBehaviorID = nil
        history.reset()
        begin(intent: .idle, expression: .neutral, lifecycle: state.lifecycle, priority: .idle,
              destination: currentTarget, at: now, hold: nil, reason: "characterSwitched")
    }

    mutating func update(at time: TimeInterval,
                         context: CompanionEnvironmentContext,
                         events: [CompanionEvent] = []) -> CompanionDecision {
        let now = max(lastUpdateAt, time)
        let dt = lastUpdateAt.isFinite ? max(0, min(5.0, now - lastUpdateAt)) : 0
        lastUpdateAt = now

        updateInternalState(dt: dt, context: context)

        // 1. Lifecycle & screen lock safety (highest priority)
        if !context.isEnabled {
            return transitionToHidden(lifecycle: .disabled, priority: .lifecycleSafety,
                                      reason: "disabled", at: now, context: context)
        }
        if context.isScreenLocked || context.isSystemAsleep || context.isSuspended {
            return transitionToHidden(lifecycle: .suspended, priority: .lifecycleSafety,
                                      reason: context.isScreenLocked ? "screenLocked" : "suspended",
                                      at: now, context: context)
        }
        if context.isFullscreenActive {
            return transitionToHidden(lifecycle: .suspended, priority: .quietPolicy,
                                      reason: "fullscreen", at: now, context: context)
        }

        // 2. Input safety & pointer avoidance (never waits for animation completion)
        if context.pointerThreat && context.interactionModeAllowsAvoidance {
            if currentPriority != .inputSafety || state.currentIntent != .yield {
                activeCompositeSteps.removeAll()
                begin(intent: .yield, expression: .surprised, lifecycle: .repositioning,
                      priority: .inputSafety, destination: .awayFromPointer, at: now,
                      hold: pack.resolveClip(for: .yield).duration, reason: "pointerThreat")
            }
            return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
        }

        // 3. Invalid destinations / disappearing surface
        for event in events {
            if case .windowGone(let wid) = event, currentTarget == .window(wid) {
                activeCompositeSteps.removeAll()
                begin(intent: .walk, expression: .surprised, lifecycle: .repositioning,
                      priority: .invalidSurface, destination: .safeRest, at: now,
                      hold: 1.6, reason: "windowGone")
                scheduleNextAutonomy(from: now, context: context)
                return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
            }
            if case .displayChanged(let did) = event, context.activeDisplayID != did {
                state.displayID = did
            }
        }

        // 4. Explicit user interaction & deliberate repositioning
        if context.deliberateGrab {
            if state.interactionMode != .dragging {
                state.interactionMode = .dragging
                activeCompositeSteps.removeAll()
                begin(intent: .drag, expression: .surprised, lifecycle: .interacting,
                      priority: .userInteraction, destination: nil, at: now,
                      hold: nil, reason: "deliberateGrab")
            }
            return currentDecision(hidden: false, ignoresMouseEvents: false, context: context)
        } else if state.interactionMode == .dragging {
            state.interactionMode = .passive
            begin(intent: .drop, expression: .happy, lifecycle: .resting,
                  priority: .userInteraction, destination: .safeRest, at: now,
                  hold: pack.resolveClip(for: .drop).duration, reason: "grabEnded")
            scheduleNextAutonomy(from: now, context: context)
            return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
        }

        if context.allowCursorInteractions {
            for event in events {
                switch event {
                case .petted:
                    if now - lastReactionAt >= 1.2 {
                        lastReactionAt = now
                        state.interactionMode = .petting
                        state.boredom = max(0, state.boredom - 0.3)
                        begin(intent: .pet, expression: .affectionate, lifecycle: .interacting,
                              priority: .userInteraction, destination: currentTarget, at: now,
                              hold: pack.resolveClip(for: .pet).duration, reason: "petted")
                        scheduleNextAutonomy(from: now, context: context)
                        return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
                    }
                case .clicked:
                    if now - lastReactionAt >= 1.0 {
                        lastReactionAt = now
                        begin(intent: .greet, expression: .playful, lifecycle: .interacting,
                              priority: .userInteraction, destination: currentTarget, at: now,
                              hold: pack.resolveClip(for: .greet).duration, reason: "clicked")
                        scheduleNextAutonomy(from: now, context: context)
                        return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
                    }
                default:
                    break
                }
            }
        }

        // Recover from transient inputSafety/suspended state
        if state.lifecycle == .suspended || state.lifecycle == .disabled || currentPriority == .inputSafety {
            state.interactionMode = .passive
            begin(intent: .settle, expression: .neutral, lifecycle: .resting,
                  priority: .idle, destination: currentTarget, at: now, hold: 0.7, reason: "recovered")
            scheduleNextAutonomy(from: now, context: context)
        }

        // 5. Quiet mode / Focus mode / Keep at home
        if context.isQuietMode || context.isFocusMode || context.keepAtHome || context.isPaused {
            if state.currentIntent != .idle || currentTarget != .home {
                activeCompositeSteps.removeAll()
                begin(intent: .idle, expression: context.isFocusMode ? .focused : .neutral,
                      lifecycle: .atHome, priority: .quietPolicy, destination: .home,
                      at: now, hold: nil, reason: "quietOrHomePolicy")
            }
            return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
        }

        // 6. Important system reactions (rate-limited & deduplicated)
        if context.allowSystemReactions, let systemDecision = handleSystemEvents(events, at: now, context: context) {
            return systemDecision
        }

        if context.isLowBattery {
            if state.currentIntent != .lowBattery && state.currentIntent != .sleep {
                begin(intent: .lowBattery, expression: .tired, lifecycle: .sleeping,
                      priority: .systemReaction, destination: currentTarget, at: now,
                      hold: 5.0, reason: "lowBattery")
            }
            return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
        }

        // 7. Media-aware activities (only act on actual state changes, not metadata updates)
        if context.allowMediaReactions && context.mediaKind != lastMediaKind {
            lastMediaKind = context.mediaKind
            switch context.mediaKind {
            case .music:
                begin(intent: .music, expression: .happy, lifecycle: .performingActivity,
                      priority: .mediaReaction, destination: currentTarget, at: now,
                      hold: 4.8, reason: "musicStarted")
                scheduleNextAutonomy(from: now, context: context)
                return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
            case .confirmedVideo:
                begin(intent: .watch, expression: .curious, lifecycle: .performingActivity,
                      priority: .mediaReaction, destination: currentTarget, at: now,
                      hold: 5.5, reason: "videoStarted")
                scheduleNextAutonomy(from: now, context: context)
                return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
            case .podcastOrAudiobook, .unknownMedia:
                begin(intent: .music, expression: .curious, lifecycle: .performingActivity,
                      priority: .mediaReaction, destination: currentTarget, at: now,
                      hold: 4.0, reason: "neutralMedia")
                scheduleNextAutonomy(from: now, context: context)
                return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
            case .none, .paused:
                if state.currentIntent == .music || state.currentIntent == .watch {
                    begin(intent: .settle, expression: .neutral, lifecycle: .resting,
                          priority: .idle, destination: currentTarget, at: now,
                          hold: 0.7, reason: "mediaStopped")
                    scheduleNextAutonomy(from: now, context: context)
                    return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
                }
            }
        }

        // Respect ongoing higher-priority or non-expired activity
        if now < actionUntil {
            return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
        }

        // Advance composite activity steps if any
        if !activeCompositeSteps.isEmpty {
            let nextStep = activeCompositeSteps.removeFirst()
            let intent = CompanionIntent(rawValue: nextStep.intent) ?? .idle
            let duration = nextStep.duration ?? pack.resolveClip(for: intent).duration
            begin(intent: intent, expression: expression(for: intent), lifecycle: .performingActivity,
                  priority: .autonomousActivity, destination: currentTarget, at: now,
                  hold: duration, reason: "compositeStep")
            return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
        }

        // Record completion of previous autonomous activity
        if let completedID = activeBehaviorID {
            history.record(identifier: completedID, startedAt: activeBehaviorStartedAt, endedAt: now)
            activeBehaviorID = nil
        }

        // 8. Window exploration on new window events
        if context.allowWindowExploration && (now - lastReactionAt) >= 6.0 {
            for event in events {
                if case .newWindow(let wid, _) = event {
                    if nextUnit() < pack.traits.curiosity {
                        lastReactionAt = now
                        activeCompositeSteps = [
                            CompositeBehaviorStep(intent: "walk", duration: 1.4, requiresTarget: true),
                            CompositeBehaviorStep(intent: "investigate", duration: 2.4, requiresTarget: true),
                            CompositeBehaviorStep(intent: "settle", duration: 0.7, requiresTarget: false),
                        ]
                        begin(intent: .notice, expression: .curious, lifecycle: .exploring,
                              priority: .windowExploration, destination: .window(wid), at: now,
                              hold: 0.6, reason: "newWindow")
                        scheduleNextAutonomy(from: now, context: context)
                        return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
                    }
                }
            }
        }

        // 9. Autonomous activities (weighted selection, cooldowns, anti-repetition)
        if nextAutonomyAt == 0 {
            scheduleNextAutonomy(from: now, context: context)
        }
        if context.allowAutonomousActivities && now >= nextAutonomyAt {
            if let chosen = selectAutonomousBehavior(at: now, context: context) {
                activeBehaviorID = chosen.identifier
                activeBehaviorStartedAt = now
                let intent = CompanionIntent(rawValue: chosen.semanticIntent) ?? .idle
                let span = chosen.minimumDuration + nextUnit() * (chosen.maximumDuration - chosen.minimumDuration)
                let dest: CompanionDestination? = chosen.eligibilityConditions.contains("hasWindow")
                    ? currentTarget
                    : (intent == .walk || intent == .explore ? .safeRest : currentTarget)

                if let steps = chosen.steps, !steps.isEmpty {
                    var remaining = steps
                    let first = remaining.removeFirst()
                    activeCompositeSteps = remaining
                    let firstIntent = CompanionIntent(rawValue: first.intent) ?? intent
                    begin(intent: firstIntent, expression: expression(for: firstIntent),
                          lifecycle: .performingActivity, priority: .autonomousActivity,
                          destination: dest, at: now, hold: first.duration ?? span, reason: "autonomous:\(chosen.identifier)")
                } else {
                    begin(intent: intent, expression: expression(for: intent),
                          lifecycle: intent == .sleep ? .sleeping : .performingActivity,
                          priority: .autonomousActivity, destination: dest, at: now,
                          hold: span, reason: "autonomous:\(chosen.identifier)")
                }
                scheduleNextAutonomy(from: now, context: context)
                return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
            }
            scheduleNextAutonomy(from: now, context: context)
        }

        // 10. Ordinary idle behavior (with natural tiredness / media continuation)
        if context.allowMediaReactions && context.mediaKind != .none && nextUnit() < 0.45 {
            let intent: CompanionIntent = context.mediaKind == .music ? .music : .watch
            begin(intent: intent, expression: intent == .music ? .happy : .curious,
                  lifecycle: .performingActivity, priority: .mediaReaction,
                  destination: currentTarget, at: now, hold: 4.0, reason: "mediaContinue")
        } else if state.tiredness > 0.78 {
            begin(intent: .yawn, expression: .sleepy, lifecycle: .resting,
                  priority: .idle, destination: currentTarget, at: now, hold: 1.5, reason: "tiredYawn")
        } else if state.currentIntent != .idle {
            begin(intent: .idle, expression: context.isHovering ? .curious : .neutral,
                  lifecycle: .resting, priority: .idle, destination: currentTarget,
                  at: now, hold: nil, reason: "returnToIdle")
        }

        return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
    }

    // MARK: - Helpers

    private mutating func handleSystemEvents(_ events: [CompanionEvent],
                                             at now: TimeInterval,
                                             context: CompanionEnvironmentContext) -> CompanionDecision? {
        guard now - lastReactionAt >= 2.0 else { return nil }
        for event in events {
            let mapping: (key: String, intent: CompanionIntent, expr: CompanionExpression, dest: CompanionDestination?)?
            switch event {
            case .timerStarted: mapping = ("timerStarted", .focus, .focused, nil)
            case .timerCompleted: mapping = ("timerCompleted", .alert, .surprised, nil)
            case .calendarEventStarting: mapping = ("calendar", .alert, .excited, nil)
            case .agentWorking: mapping = ("agentWorking", .code, .focused, nil)
            case .agentCompleted: mapping = ("agentCompleted", .celebrate, .happy, nil)
            case .downloadCompleted: mapping = ("downloadCompleted", .celebrate, .happy, nil)
            case .downloadFailed: mapping = ("downloadFailed", .confused, .confused, nil)
            case .screenshotTaken: mapping = ("screenshot", .blink, .surprised, nil)
            case .micMuted: mapping = ("micMuted", .hush, .neutral, nil)
            case .micEnabled: mapping = ("micEnabled", .notice, .curious, nil)
            case .keepAwakeEnabled: mapping = ("keepAwakeOn", .alert, .determined, nil)
            case .keepAwakeDisabled: mapping = ("keepAwakeOff", .yawn, .tired, nil)
            case .chargingStarted: mapping = ("charging", .charging, .affectionate, nil)
            case .batteryRecovered: mapping = ("batteryRecovered", .wake, .happy, nil)
            case .screenUnlocked: mapping = ("unlocked", .greet, .happy, .home)
            default: mapping = nil
            }
            if let mapping, lastSystemEventKind != mapping.key || (now - lastReactionAt) >= 15.0 {
                lastReactionAt = now
                lastSystemEventKind = mapping.key
                let clip = pack.resolveClip(for: mapping.intent)
                begin(intent: mapping.intent, expression: mapping.expr, lifecycle: .performingActivity,
                      priority: .systemReaction, destination: mapping.dest ?? currentTarget,
                      at: now, hold: max(1.2, clip.duration), reason: "system:\(mapping.key)")
                scheduleNextAutonomy(from: now, context: context)
                return currentDecision(hidden: false, ignoresMouseEvents: true, context: context)
            }
        }
        return nil
    }

    private mutating func selectAutonomousBehavior(at now: TimeInterval,
                                                   context: CompanionEnvironmentContext) -> BehaviorDefinition? {
        let eligible = pack.behaviors.filter { behavior in
            guard !history.isOnCooldown(behavior.identifier, cooldown: behavior.cooldown, at: now) else {
                return false
            }
            for cond in behavior.eligibilityConditions {
                switch cond {
                case "hasWindow": if !context.hasEligibleWindows { return false }
                case "mediaMusic": if context.mediaKind != .music { return false }
                case "mediaVideo": if context.mediaKind != .confirmedVideo { return false }
                case "lowBattery": if !context.isLowBattery { return false }
                default: break
                }
            }
            return true
        }
        guard !eligible.isEmpty else { return nil }
        let nonRepeating = eligible.filter { !history.wasMostRecent($0.identifier) }
        let pool = nonRepeating.isEmpty ? eligible : nonRepeating

        var weighted: [(BehaviorDefinition, Double)] = []
        var totalWeight = 0.0
        for item in pool {
            var w = item.weight
            if item.semanticIntent == "sleep" {
                w *= (0.4 + state.tiredness * 1.6)
            } else if item.semanticIntent == "investigate" || item.semanticIntent == "detective" {
                w *= (0.5 + pack.traits.curiosity)
            } else if item.semanticIntent == "play" || item.semanticIntent == "cook" {
                w *= (0.5 + pack.traits.playfulness)
            }
            totalWeight += w
            weighted.append((item, w))
        }
        guard totalWeight > 0 else { return pool.first }
        var pick = nextUnit() * totalWeight
        for (item, w) in weighted {
            pick -= w
            if pick <= 0 { return item }
        }
        return weighted.last?.0
    }

    private mutating func updateInternalState(dt: TimeInterval, context: CompanionEnvironmentContext) {
        guard dt > 0 else { return }
        if state.lifecycle == .sleeping {
            state.tiredness = max(0, state.tiredness - dt * 0.04)
            state.energy = min(1, state.energy + dt * 0.03)
        } else {
            state.tiredness = min(1, state.tiredness + dt * 0.004 * (0.5 + pack.traits.restfulness))
            if context.userIdleSeconds > 60 {
                state.boredom = min(1, state.boredom + dt * 0.01)
            } else {
                state.boredom = max(0, state.boredom - dt * 0.05)
            }
        }
        state.isReducedMotion = context.isReducedMotion
    }

    private mutating func transitionToHidden(lifecycle: CompanionLifecycleState,
                                             priority: CompanionBehaviorPriority,
                                             reason: String,
                                             at now: TimeInterval,
                                             context: CompanionEnvironmentContext) -> CompanionDecision {
        if state.lifecycle != lifecycle {
            activeCompositeSteps.removeAll()
            state.interactionMode = .passive
            begin(intent: .idle, expression: .neutral, lifecycle: lifecycle,
                  priority: priority, destination: nil, at: now, hold: nil, reason: reason)
        }
        return currentDecision(hidden: true, ignoresMouseEvents: true, context: context)
    }

    private mutating func begin(intent: CompanionIntent,
                                expression: CompanionExpression,
                                lifecycle: CompanionLifecycleState,
                                priority: CompanionBehaviorPriority,
                                destination: CompanionDestination?,
                                at now: TimeInterval,
                                hold: TimeInterval?,
                                reason: String?) {
        let clip = pack.resolveClip(for: intent)
        state.currentIntent = intent
        state.currentAnimation = clip.id
        state.expressionState.expression = expression
        state.lifecycle = lifecycle
        state.generation &+= 1
        currentPriority = priority
        currentTarget = destination
        lastInterruptionReason = reason
        actionUntil = hold.map { now + $0 } ?? 0
    }

    private func currentDecision(hidden: Bool,
                                 ignoresMouseEvents: Bool,
                                 context: CompanionEnvironmentContext) -> CompanionDecision {
        let effectiveClip = context.isReducedMotion ? pack.resolveClip(for: .idle).id : state.currentAnimation
        return CompanionDecision(
            intent: state.currentIntent,
            clipID: effectiveClip,
            expression: state.expressionState.expression,
            destination: currentTarget,
            lifecycle: state.lifecycle,
            priority: currentPriority,
            hidden: hidden,
            ignoresMouseEvents: ignoresMouseEvents,
            reducedMotion: context.isReducedMotion,
            interruptionReason: lastInterruptionReason,
            generation: state.generation
        )
    }

    private mutating func scheduleNextAutonomy(from now: TimeInterval, context: CompanionEnvironmentContext) {
        let base = 22.0 + (1.0 - pack.traits.energy) * 32.0 + nextUnit() * 38.0
        nextAutonomyAt = now + base * context.explorationFrequency.intervalScale
    }

    private mutating func nextUnit() -> Double {
        Double(rng.next() >> 11) / 9007199254740992.0
    }

    private func expression(for intent: CompanionIntent) -> CompanionExpression {
        switch intent {
        case .idle, .settle, .walk, .startWalking, .stopWalking, .turn: return .neutral
        case .greet, .celebrate, .charging, .wake, .flower: return .happy
        case .pet, .hug: return .affectionate
        case .investigate, .detective, .notice, .lookAround, .peek: return .curious
        case .code, .focus, .read, .perch: return .focused
        case .grapple, .glide: return .determined
        case .cook, .play, .hop, .jump: return .playful
        case .coffee, .meditate: return .happy
        case .sleep, .yawn, .lowBattery: return .sleepy
        case .yield, .pickUp, .drag, .alert: return .surprised
        case .confused: return .confused
        default: return .neutral
        }
    }
}

private extension CompanionEnvironmentContext {
    var interactionModeAllowsAvoidance: Bool {
        !deliberateGrab
    }
}
