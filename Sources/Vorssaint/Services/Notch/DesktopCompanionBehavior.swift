// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Clock & Seeded Randomness

protocol DesktopCompanionClock {
    var now: TimeInterval { get }
}

struct SystemDesktopCompanionClock: DesktopCompanionClock {
    var now: TimeInterval { Date().timeIntervalSinceReferenceDate }
}

final class TestDesktopCompanionClock: DesktopCompanionClock {
    var now: TimeInterval

    init(now: TimeInterval = 1_000_000) {
        self.now = now
    }

    func advance(by seconds: TimeInterval) {
        now += seconds
    }
}

/// Deterministic PRNG (SplitMix64) for repeatable behavior tests.
struct DesktopCompanionSeededRNG: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Preferences & Personality

enum DesktopCompanionPersonality: String, CaseIterable, Identifiable {
    case quiet, balanced, playful

    var id: String { rawValue }

    var baseTraits: DesktopCompanionTraits {
        switch self {
        case .quiet:
            return DesktopCompanionTraits(
                energy: 0.35, curiosity: 0.42, playfulness: 0.28,
                sociability: 0.40, attention: 0.65, familiarity: 0.50, restlessness: 0.22
            )
        case .balanced:
            return DesktopCompanionTraits(
                energy: 0.62, curiosity: 0.65, playfulness: 0.55,
                sociability: 0.60, attention: 0.65, familiarity: 0.50, restlessness: 0.45
            )
        case .playful:
            return DesktopCompanionTraits(
                energy: 0.85, curiosity: 0.82, playfulness: 0.88,
                sociability: 0.78, attention: 0.58, familiarity: 0.55, restlessness: 0.72
            )
        }
    }
}

enum DesktopCompanionExplorationFrequency: String, CaseIterable, Identifiable {
    case rare, normal, frequent

    var id: String { rawValue }

    /// Multiplier applied to rest intervals between autonomous explorations.
    var intervalScale: Double {
        switch self {
        case .rare: return 1.85
        case .normal: return 1.0
        case .frequent: return 0.55
        }
    }
}

/// Bounded personality state variables (all clamped to `0...1`).
struct DesktopCompanionTraits: Equatable {
    var energy: Double
    var curiosity: Double
    var playfulness: Double
    var sociability: Double
    var attention: Double
    var familiarity: Double
    var restlessness: Double

    init(energy: Double = 0.62, curiosity: Double = 0.65, playfulness: Double = 0.55,
         sociability: Double = 0.60, attention: Double = 0.65, familiarity: Double = 0.50,
         restlessness: Double = 0.45) {
        self.energy = Self.clamp(energy)
        self.curiosity = Self.clamp(curiosity)
        self.playfulness = Self.clamp(playfulness)
        self.sociability = Self.clamp(sociability)
        self.attention = Self.clamp(attention)
        self.familiarity = Self.clamp(familiarity)
        self.restlessness = Self.clamp(restlessness)
    }

    static func clamp(_ value: Double) -> Double {
        max(0, min(1, value))
    }

    mutating func clampAll() {
        energy = Self.clamp(energy)
        curiosity = Self.clamp(curiosity)
        playfulness = Self.clamp(playfulness)
        sociability = Self.clamp(sociability)
        attention = Self.clamp(attention)
        familiarity = Self.clamp(familiarity)
        restlessness = Self.clamp(restlessness)
    }
}

// MARK: - Autonomous Decisions & Tuning

enum DesktopCompanionAutonomousIntent: String, Equatable, CaseIterable {
    case relocate
    case exploreEdge
    case floatToPointOfInterest
    case shortHop
    case lookAround
    case stretch
    case blink
    case rollOrWobble
    case playfulAction
    case rest
    case sleep
    case returnHome
}

struct DesktopCompanionBehaviorTuning: Equatable {
    var restBetweenExplorations: ClosedRange<TimeInterval> = 15...45
    var windowInvestigationDuration: ClosedRange<TimeInterval> = 5...15
    var restlessRelocationThreshold: ClosedRange<TimeInterval> = 45...120
    var spontaneousReactionCooldown: ClosedRange<TimeInterval> = 8...22
    var displaySwitchDwell: ClosedRange<TimeInterval> = 2...5
    var sleepEligibilityUserIdle: TimeInterval = 240
    var followUpChainProbability: Double = 0.28

    static let `default` = DesktopCompanionBehaviorTuning()
}

struct DesktopCompanionBehaviorContext: Equatable {
    let isOnDesktop: Bool
    let isMoving: Bool
    let isPausedByUser: Bool
    let supportsRoll: Bool
    let userIdleDuration: TimeInterval
    let hasEligiblePointOfInterest: Bool
    let hasOtherDisplayToExplore: Bool
    let isMediaPlaying: Bool
    let timeAtCurrentLocation: TimeInterval
}

struct DesktopCompanionBehaviorDecision: Equatable {
    let intent: DesktopCompanionAutonomousIntent
    let chainedFollowUp: DesktopCompanionAutonomousIntent?
    let dwellDuration: TimeInterval
}

// MARK: - Autonomous Behavior Engine

/// Deterministic behavior scheduler and trait simulator. Runs only on discrete
/// decision deadlines rather than per-frame ticks.
struct DesktopCompanionBehaviorEngine {
    private(set) var personality: DesktopCompanionPersonality
    private(set) var frequency: DesktopCompanionExplorationFrequency
    private(set) var traits: DesktopCompanionTraits
    let tuning: DesktopCompanionBehaviorTuning

    private(set) var nextDecisionDeadline: TimeInterval?
    private(set) var lastActionAt: TimeInterval = 0
    private(set) var arrivedAtCurrentLocationAt: TimeInterval = 0
    private(set) var spontaneousCooldownUntil: TimeInterval = 0
    private(set) var recentIntents: [DesktopCompanionAutonomousIntent] = []
    private(set) var recentDestinations: [CGPoint] = []
    private(set) var restlessThreshold: TimeInterval = 75

    init(personality: DesktopCompanionPersonality = .balanced,
         frequency: DesktopCompanionExplorationFrequency = .normal,
         tuning: DesktopCompanionBehaviorTuning = .default,
         now: TimeInterval = 0) {
        self.personality = personality
        self.frequency = frequency
        self.traits = personality.baseTraits
        self.tuning = tuning
        self.lastActionAt = now
        self.arrivedAtCurrentLocationAt = now
        self.restlessThreshold = (tuning.restlessRelocationThreshold.lowerBound
                                  + tuning.restlessRelocationThreshold.upperBound) / 2
    }

    mutating func configure(personality: DesktopCompanionPersonality,
                            frequency: DesktopCompanionExplorationFrequency) {
        if self.personality != personality {
            self.personality = personality
            self.traits = personality.baseTraits
        }
        self.frequency = frequency
    }

    mutating func noteArrivedAtLocation(_ point: CGPoint, at now: TimeInterval) {
        arrivedAtCurrentLocationAt = now
        recentDestinations.append(point)
        if recentDestinations.count > 6 {
            recentDestinations.removeFirst(recentDestinations.count - 6)
        }
    }

    /// Returns true when `point` would merely ping-pong between the last two locations.
    func isPingPongDestination(_ point: CGPoint, minimumSeparation: CGFloat = 56) -> Bool {
        guard recentDestinations.count >= 2 else { return false }
        let prev = recentDestinations[recentDestinations.count - 2]
        return hypot(point.x - prev.x, point.y - prev.y) < minimumSeparation
    }

    /// Schedules a single reschedulable decision deadline from `now`.
    @discardableResult
    mutating func scheduleNextDecision<R: RandomNumberGenerator>(
        from now: TimeInterval,
        context: DesktopCompanionBehaviorContext,
        rng: inout R
    ) -> TimeInterval {
        let baseRange = tuning.restBetweenExplorations
        let raw = Double.random(in: baseRange, using: &rng) * frequency.intervalScale
        let restlessnessBoost = max(0.65, 1.15 - traits.restlessness * 0.45)
        let delay = max(4.0, raw * restlessnessBoost)
        let deadline = now + delay
        nextDecisionDeadline = deadline
        return deadline
    }

    mutating func rescheduleDeadline(to deadline: TimeInterval?) {
        nextDecisionDeadline = deadline
    }

    /// Evolves traits based on elapsed time and context without running per-frame.
    mutating func updateTraits(elapsed: TimeInterval, context: DesktopCompanionBehaviorContext) {
        let dt = max(0, min(300, elapsed))
        guard dt > 0 else { return }
        let minutes = dt / 60.0
        if context.userIdleDuration >= tuning.sleepEligibilityUserIdle {
            traits.energy -= 0.08 * minutes
            traits.attention -= 0.06 * minutes
        } else {
            traits.energy += 0.02 * minutes
        }
        if context.timeAtCurrentLocation > 30 {
            traits.restlessness += 0.14 * minutes
        }
        if context.isMediaPlaying {
            traits.playfulness += 0.05 * minutes
            traits.sociability += 0.04 * minutes
        }
        traits.clampAll()
    }

    /// Evaluates whether a decision is due at `now` and returns the chosen action.
    mutating func evaluateIfDue<R: RandomNumberGenerator>(
        at now: TimeInterval,
        context: DesktopCompanionBehaviorContext,
        rng: inout R
    ) -> DesktopCompanionBehaviorDecision? {
        guard !context.isPausedByUser, !context.isMoving else { return nil }
        if let deadline = nextDecisionDeadline, now < deadline {
            return nil
        }

        let elapsed = max(0, now - lastActionAt)
        updateTraits(elapsed: elapsed, context: context)
        let decision = selectDecision(at: now, context: context, rng: &rng)
        recordIntent(decision.intent, at: now, rng: &rng)
        _ = scheduleNextDecision(from: now, context: context, rng: &rng)
        return decision
    }

    /// Weighted, anti-mechanical action selection.
    mutating func selectDecision<R: RandomNumberGenerator>(
        at now: TimeInterval,
        context: DesktopCompanionBehaviorContext,
        rng: inout R
    ) -> DesktopCompanionBehaviorDecision {
        // Sleep eligibility after prolonged user inactivity.
        if context.isOnDesktop && context.userIdleDuration >= tuning.sleepEligibilityUserIdle && traits.energy < 0.45 {
            let dwell = Double.random(in: 20...45, using: &rng)
            return DesktopCompanionBehaviorDecision(intent: .sleep, chainedFollowUp: nil, dwellDuration: dwell)
        }

        // Restless relocation if stationary for too long.
        if context.isOnDesktop && context.timeAtCurrentLocation >= restlessThreshold {
            let dwell = Double.random(in: tuning.restBetweenExplorations, using: &rng)
            return DesktopCompanionBehaviorDecision(
                intent: context.hasEligiblePointOfInterest ? .floatToPointOfInterest : .relocate,
                chainedFollowUp: Double.random(in: 0...1, using: &rng) < 0.25 ? .lookAround : nil,
                dwellDuration: dwell
            )
        }

        var weights: [(DesktopCompanionAutonomousIntent, Double)] = []
        if !context.isOnDesktop {
            // Currently at Dynamic Island home: decide whether to venture out or peek/rest.
            weights = [
                (.relocate, 2.4 * traits.curiosity + traits.restlessness),
                (.floatToPointOfInterest, context.hasEligiblePointOfInterest ? 2.6 * traits.curiosity : 0),
                (.shortHop, 1.4 * traits.playfulness),
                (.rest, 1.8 * (1 - traits.restlessness)),
            ]
        } else {
            let allowSpontaneous = now >= spontaneousCooldownUntil
            weights = [
                (.relocate, 1.8 * traits.curiosity + 1.4 * traits.restlessness),
                (.exploreEdge, 1.2 * traits.curiosity + 0.6 * traits.energy),
                (.floatToPointOfInterest, context.hasEligiblePointOfInterest ? 2.2 * traits.curiosity : 0),
                (.shortHop, 1.3 * traits.playfulness * traits.energy),
                (.lookAround, allowSpontaneous ? 1.5 * traits.attention : 0.2),
                (.stretch, allowSpontaneous ? 0.9 * (1 - traits.energy * 0.5) : 0.1),
                (.blink, allowSpontaneous ? 0.8 : 0.1),
                (.rollOrWobble, (allowSpontaneous && context.supportsRoll) ? 1.1 * traits.playfulness : 0.35 * traits.playfulness),
                (.playfulAction, allowSpontaneous ? 1.25 * traits.playfulness * traits.energy : 0.15),
                (.rest, 1.6 * (1 - traits.restlessness * 0.6)),
                (.returnHome, max(0.15, (1 - traits.energy) * 0.9 + traits.familiarity * 0.35)),
            ]
        }

        // Anti-mechanical penalty: strongly penalize repeating the immediately previous intent,
        // and mildly penalize intents seen in the last 3 choices.
        let lastIntent = recentIntents.last
        let filtered: [(DesktopCompanionAutonomousIntent, Double)] = weights.compactMap { intent, rawWeight in
            guard rawWeight > 0.01 else { return nil }
            var w = rawWeight
            if intent == lastIntent {
                w *= 0.08
            } else if recentIntents.suffix(3).contains(intent) {
                w *= 0.45
            }
            return (intent, max(0.01, w))
        }

        let chosen = weightedPick(from: filtered, rng: &rng) ?? .rest
        let followUp = chooseChainedFollowUp(for: chosen, context: context, rng: &rng)
        let dwell = Double.random(in: tuning.restBetweenExplorations, using: &rng) * frequency.intervalScale
        return DesktopCompanionBehaviorDecision(intent: chosen, chainedFollowUp: followUp, dwellDuration: dwell)
    }

    private mutating func recordIntent<R: RandomNumberGenerator>(_ intent: DesktopCompanionAutonomousIntent,
                                                               at now: TimeInterval,
                                                               rng: inout R) {
        lastActionAt = now
        recentIntents.append(intent)
        if recentIntents.count > 6 {
            recentIntents.removeFirst(recentIntents.count - 6)
        }
        switch intent {
        case .relocate, .exploreEdge, .floatToPointOfInterest, .returnHome:
            traits.energy -= 0.04
            traits.restlessness = max(0.1, traits.restlessness - 0.35)
            restlessThreshold = Double.random(in: tuning.restlessRelocationThreshold, using: &rng)
        case .shortHop, .playfulAction, .rollOrWobble:
            traits.energy -= 0.03
            traits.playfulness = max(0.15, traits.playfulness - 0.08)
            spontaneousCooldownUntil = now + Double.random(in: tuning.spontaneousReactionCooldown, using: &rng)
        case .lookAround, .stretch, .blink:
            spontaneousCooldownUntil = now + Double.random(in: tuning.spontaneousReactionCooldown, using: &rng)
        case .rest, .sleep:
            traits.energy += 0.12
            traits.restlessness = max(0.05, traits.restlessness - 0.15)
        }
        traits.clampAll()
    }

    private func chooseChainedFollowUp<R: RandomNumberGenerator>(
        for primary: DesktopCompanionAutonomousIntent,
        context: DesktopCompanionBehaviorContext,
        rng: inout R
    ) -> DesktopCompanionAutonomousIntent? {
        guard Double.random(in: 0...1, using: &rng) < tuning.followUpChainProbability else { return nil }
        switch primary {
        case .relocate, .exploreEdge, .floatToPointOfInterest:
            return Bool.random(using: &rng) ? .lookAround : .blink
        case .shortHop:
            return context.supportsRoll ? .rollOrWobble : .lookAround
        case .stretch:
            return .blink
        default:
            return nil
        }
    }

    private func weightedPick<R: RandomNumberGenerator>(
        from items: [(DesktopCompanionAutonomousIntent, Double)],
        rng: inout R
    ) -> DesktopCompanionAutonomousIntent? {
        let total = items.reduce(0.0) { $0 + $1.1 }
        guard total > 0 else { return items.first?.0 }
        var threshold = Double.random(in: 0..<total, using: &rng)
        for (intent, weight) in items {
            if threshold < weight { return intent }
            threshold -= weight
        }
        return items.last?.0
    }
}
