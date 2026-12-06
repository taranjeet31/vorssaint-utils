// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Semantic Intents & Expressions

/// Shared semantic vocabulary decoupled from any specific character's anatomy or clip names.
/// The engine decides *what* the companion intends; the character pack decides *how* it looks.
enum CompanionIntent: String, Codable, CaseIterable, Sendable {
    // Basic motion & idle
    case idle
    case blink
    case doubleBlink
    case lookAround
    case walk
    case startWalking
    case stopWalking
    case turn
    case hop
    case jump
    case land
    case slide
    case peek
    case settle
    case stretch
    case yawn
    case sleep
    case wake

    // User & safety interactions
    case greet
    case pet
    case pickUp
    case drag
    case drop
    case yield
    case celebrate
    case investigate
    case notice
    case focus
    case emerge
    case returnHome
    case explore

    // Independent activities
    case code
    case coffee
    case cook
    case detective
    case read
    case music
    case watch
    case play
    case exercise
    case meditate
    case hug
    case flower
    case grapple
    case glide
    case perch

    // System & contextual reactions
    case lowBattery
    case charging
    case alert
    case hush
    case confused
}

/// Recognizable expression states supported across character packs.
enum CompanionExpression: String, Codable, CaseIterable, Sendable {
    case neutral
    case happy
    case excited
    case curious
    case surprised
    case confused
    case focused
    case determined
    case playful
    case affectionate
    case bored
    case tired
    case sleepy
    case blinking
    case winking
    case lookingLeft
    case lookingRight
    case lookingUp
    case lookingDown

    var allowsAutomaticBlink: Bool {
        switch self {
        case .neutral, .curious, .focused, .determined, .lookingLeft, .lookingRight, .lookingUp, .lookingDown:
            return true
        case .happy, .excited, .surprised, .confused, .playful, .affectionate, .bored, .tired, .sleepy,
             .blinking, .winking:
            return false
        }
    }
}

/// Runtime expression + gaze state layered over body animation.
struct CompanionExpressionState: Equatable, Sendable {
    var expression: CompanionExpression = .neutral
    /// Normalized gaze direction in `-1...1` (clamped by character's gaze limits).
    var gaze: CGPoint = .zero
    var isBlinking: Bool = false
}

// MARK: - Multi-Axis Companion State

enum CompanionFacingDirection: String, Codable, Equatable, Sendable {
    case left
    case right
}

/// Physical form / presentation mode of a companion character.
enum CompanionPresentationMode: String, Codable, CaseIterable, Equatable, Sendable {
    case face
    case body
}

/// Runtime presentation state including active transitions between physical forms.
/// Kept strictly orthogonal to lifecycle, activity, mood, animation, position, and surface.
enum CompanionPresentationState: String, Codable, Equatable, Sendable {
    case face
    case expanding
    case body
    case collapsing

    var isTransitioning: Bool {
        self == .expanding || self == .collapsing
    }

    var settledMode: CompanionPresentationMode? {
        switch self {
        case .face: return .face
        case .body: return .body
        case .expanding, .collapsing: return nil
        }
    }
}

enum CompanionLifecycleState: String, Equatable, Sendable {
    case disabled
    case atHome
    case emerging
    case exploring
    case travelling
    case resting
    case performingActivity
    case interacting
    case repositioning
    case returningHome
    case sleeping
    case suspended
}

enum CompanionInteractionMode: String, Equatable, Sendable {
    case passive
    case hovering
    case petting
    case deliberateGrab
    case dragging
}

enum CompanionAttentionTarget: Equatable, Sendable {
    case none
    case cursor(CGPoint)
    case window(CGWindowID)
    case display(CGDirectDisplayID)
    case home
    case point(CGPoint)
}

enum CompanionSurfaceKind: Equatable, Sendable {
    case dynamicIsland
    case screenFloor(CGDirectDisplayID)
    case windowTopEdge(CGWindowID)
    case windowCorner(CGWindowID)
    case floating
}

/// Coordinated, multi-axis companion state.
/// Independent concerns (activity, animation, mood, energy, position, surface, interaction)
/// are modeled separately so e.g. the companion can be sleepy while looking at the cursor
/// and sitting on a window edge.
struct CompanionEntityState: Equatable, Sendable {
    var characterID: String
    var presentationState: CompanionPresentationState = .face
    var lifecycle: CompanionLifecycleState = .disabled
    var currentActivity: String?
    var currentIntent: CompanionIntent = .idle
    var currentAnimation: String = "idle"
    var expressionState: CompanionExpressionState = CompanionExpressionState()
    var mood: NotchMascotMood = .idle
    var energy: Double = 0.75
    var curiosity: Double = 0.65
    var tiredness: Double = 0.1
    var boredom: Double = 0.0
    var attentionTarget: CompanionAttentionTarget = .none
    var position: CGPoint = .zero
    var destination: CGPoint?
    var facing: CompanionFacingDirection = .right
    var displayID: CGDirectDisplayID?
    var restingSurface: CompanionSurfaceKind = .dynamicIsland
    var activeAccessories: [String] = []
    var interactionMode: CompanionInteractionMode = .passive
    var isReducedMotion: Bool = false
    var generation: UInt64 = 0
}

// MARK: - Events & Priorities

/// Strict behavior priority hierarchy (higher rawValue wins).
enum CompanionBehaviorPriority: Int, Comparable, Equatable, Sendable {
    case idle = 1
    case autonomousActivity = 2
    case windowExploration = 3
    case mediaReaction = 4
    case systemReaction = 5
    case quietPolicy = 6
    case userInteraction = 7
    case invalidSurface = 8
    case inputSafety = 9
    case lifecycleSafety = 10

    static func < (lhs: CompanionBehaviorPriority, rhs: CompanionBehaviorPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum CompanionEvent: Equatable, Sendable {
    // Lifecycle & system
    case appStarted
    case screenLocked
    case screenUnlocked
    case systemSleep
    case systemWake
    case displayChanged(CGDirectDisplayID)

    // Environment
    case newWindow(CGWindowID, bundleID: String?)
    case windowMoved(CGWindowID)
    case windowGone(CGWindowID)
    case activeAppChanged(String?)
    case mediaChanged(DesktopCompanionMediaKind)

    // User interaction
    case cursorMoved(CGPoint)
    case hoverStarted
    case hoverEnded
    case petted
    case clicked
    case grabStarted
    case grabEnded
    case grabCancelled
    case pointerThreat(CGPoint)

    // System reactions
    case timerStarted
    case timerCompleted
    case calendarEventStarting
    case agentWorking
    case agentCompleted
    case downloadCompleted
    case downloadFailed
    case screenshotTaken
    case micMuted
    case micEnabled
    case keepAwakeEnabled
    case keepAwakeDisabled
    case chargingStarted
    case lowBattery
    case batteryRecovered

    // Internal completion
    case animationCompleted(String)
    case activityCompleted(String)
}

/// Snapshot of environmental conditions passed to the behavior scheduler.
struct CompanionEnvironmentContext: Equatable, Sendable {
    var isEnabled: Bool = true
    var isSuspended: Bool = false
    var isScreenLocked: Bool = false
    var isSystemAsleep: Bool = false
    var isFullscreenActive: Bool = false
    var isQuietMode: Bool = false
    var isFocusMode: Bool = false
    var keepAtHome: Bool = false
    var isPaused: Bool = false
    var isReducedMotion: Bool = false
    var pointerThreat: Bool = false
    var deliberateGrab: Bool = false
    var isHovering: Bool = false
    var cursorPosition: CGPoint?
    var companionPosition: CGPoint = .zero
    var activeDisplayID: CGDirectDisplayID?
    var hasEligibleWindows: Bool = false
    var mediaKind: DesktopCompanionMediaKind = .none
    var isLowBattery: Bool = false
    var isKeepAwakeActive: Bool = false
    var allowAutonomousActivities: Bool = true
    var allowWindowExploration: Bool = true
    var allowMediaReactions: Bool = true
    var allowSystemReactions: Bool = true
    var allowCursorInteractions: Bool = true
    var explorationFrequency: DesktopCompanionExplorationFrequency = .normal
    var userIdleSeconds: TimeInterval = 0
}
