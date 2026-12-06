// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import CoreGraphics
import Foundation

/// Shared logical companion controller. Coordinates four cooperating systems:
/// 1. Behaviour decision engine (`DesktopCompanionBehaviorEngine`)
/// 2. Desktop environment awareness (`DesktopCompanionWorldModel`, `DesktopCompanionWindowTracker`)
/// 3. Motion and animation orchestration (`DesktopCompanionMachine`, `DesktopCompanionPanelHost`, `DesktopCompanionActionPlanner`)
/// 4. Contextual event and accessory presentation (`DesktopCompanionMediaClassifier`, `DesktopCompanionPointerAvoidance`, `DesktopCompanionEffectsLayer`)
final class DesktopCompanionService: ObservableObject {
    static let shared = DesktopCompanionService()

    @Published private(set) var state: DesktopCompanionState = .disabled
    @Published private(set) var presentationOwner: DesktopCompanionPresentationOwner = .none
    @Published private(set) var look: NotchMascotLook = .standard
    @Published private(set) var mood: NotchMascotMood = .idle
    @Published private(set) var sizePreference: DesktopCompanionSize = .medium
    @Published private(set) var speedPreference: DesktopCompanionSpeed = .normal
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var isRoamingPaused: Bool = false
    @Published private(set) var explicitInteractionMode: Bool = false
    @Published private(set) var mediaState: DesktopCompanionMediaState = .empty

    // Preferences
    private var autonomousRoaming: Bool = true
    private var personality: DesktopCompanionPersonality = .balanced
    private var explorationFrequency: DesktopCompanionExplorationFrequency = .normal
    private var displayMode: DesktopCompanionDisplayMode = .followActive
    private var pinnedDisplayID: CGDirectDisplayID = 0
    private var investigateWindows: Bool = true
    private var restOnWindowEdges: Bool = true
    private var avoidPointer: Bool = true
    private var reactToMusic: Bool = true
    private var reactToVideos: Bool = true
    private var showAccessories: Bool = true

    // Cooperating subsystems
    private var machine = DesktopCompanionMachine()
    private var behaviorEngine = DesktopCompanionBehaviorEngine()
    private var world = DesktopCompanionWorldModel()
    private var pointerAvoidance = DesktopCompanionPointerAvoidance()
    private var mediaClassifier = DesktopCompanionMediaClassifier()
    private var actionPlanner = DesktopCompanionActionPlanner()
    private let windowTracker = DesktopCompanionWindowTracker()
    private var rng = SystemRandomNumberGenerator()
    private let clock: DesktopCompanionClock = SystemDesktopCompanionClock()

    private var panelHost: DesktopCompanionPanelHost?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var mediaCancellables: Set<AnyCancellable> = []
    private var activeSuspensionReasons: Set<DesktopCompanionSuspensionReason> = []

    // Single reschedulable decision deadline (no per-frame simulation loop)
    private var decisionWorkItem: DispatchWorkItem?
    // Bounded low-frequency pointer sampling timer only while visible on desktop
    private var pointerTimer: Timer?
    private var musicReactionCooldownUntil: TimeInterval = 0

    /// True whenever the desktop host owns or is handing off the main character,
    /// so the Dynamic Island suppresses its own resting companion to avoid duplicates.
    var suppressesIslandMascot: Bool {
        switch presentationOwner {
        case .handoffToDesktop, .desktop, .handoffToIsland:
            return true
        case .none, .island:
            return false
        }
    }

    var canExploreDesktop: Bool {
        guard isEnabled, activeSuspensionReasons.isEmpty else { return false }
        switch state {
        case .atHome, .restingOnDesktop: return true
        case .disabled, .leavingHome, .moving, .returningHome, .suspended: return false
        }
    }

    var canReturnHome: Bool {
        isEnabled && state.isOnDesktopOrInFlight
    }

    private init() {
        let bridge = DesktopCompanionBridge.shared
        bridge.suppressesIslandMascot = { [weak self] in
            self?.suppressesIslandMascot ?? false
        }
        bridge.wantsMediaMonitoring = { [weak self] in
            guard let self else { return false }
            return self.isEnabled && (self.reactToMusic || self.reactToVideos) && self.activeSuspensionReasons.isEmpty
        }
        bridge.onSyncPreferences = { [weak self] in
            self?.syncWithPreferences()
        }
        bridge.onStop = { [weak self] in
            self?.stop()
        }
        bridge.onSuspendedChange = { [weak self] suspended, reason in
            self?.setSuspended(suspended, reason: reason)
        }
        bridge.onMoodChange = { [weak self] mood in
            self?.updateMood(mood)
        }
        configureWindowTrackerCallbacks()
    }

    // MARK: - Lifecycle & Preferences

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let enabled = Self.isDesktopCompanionEnabled(in: defaults)
        look = NotchMascotSupport.look()
        sizePreference = Self.desktopSize(in: defaults)
        speedPreference = Self.desktopSpeed(in: defaults)
        mood = NotchService.shared.mascotRestingMood

        autonomousRoaming = defaults.object(forKey: DefaultsKey.notchMascotDesktopAutonomousRoaming) as? Bool ?? true
        personality = DesktopCompanionPersonality(
            rawValue: defaults.string(forKey: DefaultsKey.notchMascotDesktopPersonality) ?? "") ?? .balanced
        explorationFrequency = DesktopCompanionExplorationFrequency(
            rawValue: defaults.string(forKey: DefaultsKey.notchMascotDesktopExplorationFrequency) ?? "") ?? .normal
        displayMode = DesktopCompanionDisplayMode(
            rawValue: defaults.string(forKey: DefaultsKey.notchMascotDesktopDisplayMode) ?? "") ?? .followActive
        pinnedDisplayID = CGDirectDisplayID(defaults.integer(forKey: DefaultsKey.notchMascotDesktopPinnedDisplayID))
        investigateWindows = defaults.object(forKey: DefaultsKey.notchMascotDesktopInvestigateWindows) as? Bool ?? true
        restOnWindowEdges = defaults.object(forKey: DefaultsKey.notchMascotDesktopRestOnWindowEdges) as? Bool ?? true
        avoidPointer = defaults.object(forKey: DefaultsKey.notchMascotDesktopAvoidPointer) as? Bool ?? true
        reactToMusic = defaults.object(forKey: DefaultsKey.notchMascotDesktopReactToMusic) as? Bool ?? true
        reactToVideos = defaults.object(forKey: DefaultsKey.notchMascotDesktopReactToVideos) as? Bool ?? true
        showAccessories = defaults.object(forKey: DefaultsKey.notchMascotDesktopShowAccessories) as? Bool ?? true
        isRoamingPaused = defaults.bool(forKey: DefaultsKey.notchMascotDesktopRoamingPaused)

        behaviorEngine.configure(personality: personality, frequency: explorationFrequency)
        world.updateDisplays(currentDisplays())

        if enabled != isEnabled {
            isEnabled = enabled
            if enabled {
                installObservers()
                startSubsystemsIfActive()
            } else {
                tearDownSubsystems()
                removeObservers()
                activeSuspensionReasons.removeAll()
            }
        } else if enabled {
            if activeSuspensionReasons.isEmpty {
                startSubsystemsIfActive()
            }
            syncPointerSamplingState()
            scheduleNextBehaviorEvaluation()
        }

        let result = machine.setEnabled(enabled)
        applyCommandResult(result)
        if !enabled {
            destroyPanelHost()
        } else {
            refreshSuspensionFromSystem()
            updatePanelAppearanceIfVisible()
        }
        publishState()
    }

    func stop() {
        tearDownSubsystems()
        removeObservers()
        activeSuspensionReasons.removeAll()
        isEnabled = false
        let result = machine.setEnabled(false)
        applyCommandResult(result)
        destroyPanelHost()
        publishState()
    }

    // MARK: - User Actions

    func exploreDesktop() {
        syncWithPreferences()
        guard isEnabled, activeSuspensionReasons.isEmpty else { return }
        if isRoamingPaused {
            UserDefaults.standard.set(false, forKey: DefaultsKey.notchMascotDesktopRoamingPaused)
            isRoamingPaused = false
        }
        let displays = currentDisplays()
        world.updateDisplays(displays)
        let homeInfo = resolveHomeInfo(in: displays)
        let targetDisplay = homeInfo?.display ?? DesktopCompanionEnvironment.resolveDisplay(
            preferredID: machine.activeDisplayID, in: displays)
        guard let targetDisplay else { return }

        let now = clock.now
        let action = DesktopCompanionPlannedAction(
            priority: .userCommand, channel: .locomotion, locomotion: .float,
            targetDisplayID: targetDisplay.id, expiresAt: now + 10
        )
        _ = actionPlanner.submit(action, at: now)

        world.detachWindow()
        windowTracker.setAttachedWindowID(nil)

        let result = machine.requestExplore(
            homeAnchor: homeInfo?.anchor,
            display: targetDisplay,
            characterSize: sizePreference.points,
            speed: speedPreference,
            reduceMotion: reduceMotionEnabled
        )
        applyCommandResult(result)
        publishState()
    }

    func returnHome() {
        guard isEnabled else { return }
        let now = clock.now
        let action = DesktopCompanionPlannedAction(
            priority: .userCommand, channel: .locomotion, locomotion: .returnHome,
            expiresAt: now + 10
        )
        _ = actionPlanner.submit(action, at: now)

        world.detachWindow()
        windowTracker.setAttachedWindowID(nil)
        panelHost?.clearEffects()

        let displays = currentDisplays()
        let homeInfo = resolveHomeInfo(in: displays)
        let result = machine.requestReturnHome(
            visiblePosition: panelHost?.currentVisibleCenter ?? machine.currentPosition,
            homeAnchor: homeInfo?.anchor,
            targetDisplayID: homeInfo?.display.id ?? machine.activeDisplayID,
            characterSize: sizePreference.points,
            speed: speedPreference,
            reduceMotion: reduceMotionEnabled
        )
        applyCommandResult(result)
        publishState()
    }

    func stayHere() {
        UserDefaults.standard.set(true, forKey: DefaultsKey.notchMascotDesktopRoamingPaused)
        isRoamingPaused = true
        decisionWorkItem?.cancel()
        decisionWorkItem = nil
    }

    func pauseRoaming() {
        stayHere()
    }

    func resumeRoaming() {
        UserDefaults.standard.set(false, forKey: DefaultsKey.notchMascotDesktopRoamingPaused)
        isRoamingPaused = false
        scheduleNextBehaviorEvaluation()
    }

    func setExplicitInteractionMode(_ enabled: Bool) {
        explicitInteractionMode = enabled
        panelHost?.setExplicitInteractionMode(enabled)
    }

    func playAction(_ action: DesktopCompanionPlayableAction) {
        syncWithPreferences()
        guard isEnabled, activeSuspensionReasons.isEmpty else { return }
        let displays = currentDisplays()
        let homeInfo = resolveHomeInfo(in: displays)
        let targetDisplay = DesktopCompanionEnvironment.resolveDisplay(
            preferredID: machine.activeDisplayID ?? homeInfo?.display.id, in: displays)
        let result = machine.requestAction(
            action,
            visiblePosition: panelHost?.currentVisibleCenter ?? machine.currentPosition,
            homeAnchor: homeInfo?.anchor,
            display: targetDisplay,
            characterSize: sizePreference.points,
            speed: speedPreference,
            reduceMotion: reduceMotionEnabled
        )
        applyCommandResult(result)
        publishState()
    }

    func previewReaction(_ gesture: DesktopCompanionGesture) {
        syncWithPreferences()
        guard isEnabled, activeSuspensionReasons.isEmpty else { return }
        if state == .atHome {
            exploreDesktop()
        }
        panelHost?.playGesture(gesture, reduceMotion: reduceMotionEnabled)
    }

    func previewEffect(_ effect: DesktopCompanionEffectKind) {
        syncWithPreferences()
        guard isEnabled, activeSuspensionReasons.isEmpty else { return }
        if state == .atHome {
            exploreDesktop()
        }
        panelHost?.playEffect(effect, palette: look.palette, reduceMotion: reduceMotionEnabled)
    }

    // MARK: - System & Island Suspension Signals

    func setSuspended(_ suspended: Bool, reason: DesktopCompanionSuspensionReason) {
        guard isEnabled else { return }
        if suspended {
            activeSuspensionReasons.insert(reason)
            decisionWorkItem?.cancel()
            decisionWorkItem = nil
            stopPointerSampling()
            windowTracker.stop()
            actionPlanner.reset()
            let result = machine.suspend(
                reason: reason,
                visiblePosition: panelHost?.currentVisibleCenter ?? machine.currentPosition
            )
            applyCommandResult(result)
            publishState()
        } else {
            activeSuspensionReasons.remove(reason)
            guard activeSuspensionReasons.isEmpty else { return }
            let result = machine.resume(displays: currentDisplays(), characterSize: sizePreference.points)
            applyCommandResult(result)
            startSubsystemsIfActive()
            publishState()
        }
    }

    func handleScreenParametersChanged() {
        guard isEnabled else { return }
        let displays = currentDisplays()
        world.updateDisplays(displays)
        let result = machine.displayConfigurationChanged(
            displays: displays, characterSize: sizePreference.points)
        applyCommandResult(result)
        publishState()
    }

    func updateMood(_ newMood: NotchMascotMood) {
        guard mood != newMood else { return }
        mood = newMood
        updatePanelAppearanceIfVisible()
    }

    // MARK: - Subsystems Lifecycle

    private func startSubsystemsIfActive() {
        guard isEnabled, activeSuspensionReasons.isEmpty else { return }
        windowTracker.start()
        subscribeToMediaIfNeeded()
        syncPointerSamplingState()
        scheduleNextBehaviorEvaluation()
    }

    private func tearDownSubsystems() {
        decisionWorkItem?.cancel()
        decisionWorkItem = nil
        stopPointerSampling()
        windowTracker.stop()
        unsubscribeFromMedia()
        pointerAvoidance.reset()
        actionPlanner.reset()
        mediaClassifier.reset()
        world.detachWindow()
        mediaState = .empty
    }

    // MARK: - Autonomous Behavior Scheduler (Stage 2A)

    private func scheduleNextBehaviorEvaluation() {
        decisionWorkItem?.cancel()
        decisionWorkItem = nil
        guard isEnabled, autonomousRoaming, !isRoamingPaused, activeSuspensionReasons.isEmpty else { return }

        let now = clock.now
        let context = currentBehaviorContext(at: now)
        let deadline = behaviorEngine.scheduleNextDecision(from: now, context: context, rng: &rng)
        let delay = max(1.0, deadline - now)
        let work = DispatchWorkItem { [weak self] in
            self?.runBehaviorEvaluation()
        }
        decisionWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func runBehaviorEvaluation() {
        guard isEnabled, autonomousRoaming, !isRoamingPaused, activeSuspensionReasons.isEmpty else { return }
        let now = clock.now
        let displays = currentDisplays()
        world.updateDisplays(displays)
        world.updateUserIdleDuration(currentSystemIdleSeconds())

        // Check multi-display migration first (Stage 2C).
        if let targetDisplay = world.evaluateDisplayMigration(
            mode: displayMode,
            pinnedDisplayID: pinnedDisplayID,
            dwellSeconds: 3.0,
            at: now
        ), state.isOnDesktopOrInFlight {
            migrateToDisplay(targetDisplay)
            scheduleNextBehaviorEvaluation()
            return
        }

        let context = currentBehaviorContext(at: now)
        guard let decision = behaviorEngine.evaluateIfDue(at: now, context: context, rng: &rng) else {
            scheduleNextBehaviorEvaluation()
            return
        }

        executeAutonomousDecision(decision, at: now)
        scheduleNextBehaviorEvaluation()
    }

    private func currentBehaviorContext(at now: TimeInterval) -> DesktopCompanionBehaviorContext {
        let isMoving: Bool
        switch state {
        case .leavingHome, .moving, .returningHome: isMoving = true
        default: isMoving = false
        }
        let isOnDesktop: Bool
        if case .restingOnDesktop = state { isOnDesktop = true } else { isOnDesktop = false }

        let timeAtLocation = max(0, now - behaviorEngine.arrivedAtCurrentLocationAt)
        let supportsRoll = look.shape == .ball || look.shape == .egg
        let hasPOI = investigateWindows && world.eligibleWindows.contains {
            !world.hasRecentlyVisitedWindow($0.windowID, at: now)
        }

        return DesktopCompanionBehaviorContext(
            isOnDesktop: isOnDesktop,
            isMoving: isMoving,
            isPausedByUser: isRoamingPaused,
            supportsRoll: supportsRoll,
            userIdleDuration: world.userIdleDuration,
            hasEligiblePointOfInterest: hasPOI,
            hasOtherDisplayToExplore: world.displays.count > 1 && displayMode == .exploreAll,
            isMediaPlaying: mediaState.hasActivePlayback,
            timeAtCurrentLocation: timeAtLocation
        )
    }

    private func executeAutonomousDecision(_ decision: DesktopCompanionBehaviorDecision, at now: TimeInterval) {
        let displays = world.displays.isEmpty ? currentDisplays() : world.displays
        let homeInfo = resolveHomeInfo(in: displays)
        guard let activeDisplay = DesktopCompanionEnvironment.resolveDisplay(
            preferredID: machine.activeDisplayID ?? homeInfo?.display.id, in: displays) else {
            return
        }

        switch decision.intent {
        case .relocate:
            let dest = pickNonPingPongDestination(on: activeDisplay, homeAnchor: homeInfo?.anchor)
            moveCompanion(to: dest, action: .float, on: activeDisplay, priority: .autonomousExploration)

        case .exploreEdge:
            let bounds = activeDisplay.safeCenterBounds(characterSize: sizePreference.points)
            let edgeX = Bool.random(using: &rng) ? bounds.minX + 12 : bounds.maxX - 12
            let edgeY = CGFloat.random(in: bounds.minY...bounds.maxY, using: &rng)
            moveCompanion(to: CGPoint(x: edgeX, y: edgeY), action: .glide, on: activeDisplay, priority: .autonomousExploration)

        case .floatToPointOfInterest:
            if let win = world.eligibleWindows.first(where: { !world.hasRecentlyVisitedWindow($0.windowID, at: now) }),
               let landing = DesktopCompanionWorldModel.landingPoint(
                   on: win, in: displays, characterSize: sizePreference.points,
                   randomRatio: Double.random(in: 0.36...0.82, using: &rng)) {
                world.markWindowVisited(win.windowID, at: now)
                if restOnWindowEdges {
                    world.attach(to: landing.attachment)
                    windowTracker.setAttachedWindowID(win.windowID)
                }
                moveCompanion(to: landing.point, action: .float, on: landing.display, priority: .autonomousExploration)
            } else {
                let dest = pickNonPingPongDestination(on: activeDisplay, homeAnchor: homeInfo?.anchor)
                moveCompanion(to: dest, action: .float, on: activeDisplay, priority: .autonomousExploration)
            }

        case .shortHop:
            let current = panelHost?.currentVisibleCenter ?? machine.currentPosition ?? CGPoint(x: activeDisplay.visibleFrame.midX, y: activeDisplay.visibleFrame.midY)
            let dx = CGFloat.random(in: -90...90, using: &rng)
            let dy = CGFloat.random(in: -50...50, using: &rng)
            let dest = activeDisplay.clampCenter(CGPoint(x: current.x + dx, y: current.y + dy), characterSize: sizePreference.points)
            moveCompanion(to: dest, action: .hop, on: activeDisplay, priority: .autonomousExploration)

        case .rollOrWobble:
            if look.shape == .ball || look.shape == .egg {
                let current = panelHost?.currentVisibleCenter ?? machine.currentPosition ?? CGPoint(x: activeDisplay.visibleFrame.midX, y: activeDisplay.visibleFrame.midY)
                let dx = CGFloat.random(in: -80...80, using: &rng)
                let dest = activeDisplay.clampCenter(CGPoint(x: current.x + dx, y: current.y), characterSize: sizePreference.points)
                moveCompanion(to: dest, action: .roll, on: activeDisplay, priority: .autonomousExploration)
            } else {
                panelHost?.playGesture(.wobble, reduceMotion: reduceMotionEnabled)
            }

        case .lookAround:
            panelHost?.playGesture(.curiousTilt, reduceMotion: reduceMotionEnabled)

        case .stretch:
            panelHost?.playGesture(.sleepyStretch, reduceMotion: reduceMotionEnabled)

        case .blink:
            panelHost?.playGesture(.peek, reduceMotion: reduceMotionEnabled)

        case .playfulAction:
            panelHost?.playGesture(.happyBounce, reduceMotion: reduceMotionEnabled)
            if showAccessories {
                panelHost?.playEffect(.stars, palette: look.palette, reduceMotion: reduceMotionEnabled)
            }

        case .rest:
            break

        case .sleep:
            updateMood(.sleepy)
            if showAccessories {
                panelHost?.playEffect(.sleepZ, palette: look.palette, reduceMotion: reduceMotionEnabled)
            }

        case .returnHome:
            returnHome()
        }

        if let followUp = decision.chainedFollowUp {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                guard let self, self.isEnabled, self.activeSuspensionReasons.isEmpty else { return }
                if followUp == .lookAround {
                    self.panelHost?.playGesture(.curiousTilt, reduceMotion: self.reduceMotionEnabled)
                } else if followUp == .rollOrWobble {
                    self.panelHost?.playGesture(.wobble, reduceMotion: self.reduceMotionEnabled)
                }
            }
        }
    }

    private func pickNonPingPongDestination(on display: DesktopCompanionDisplay,
                                            homeAnchor: CGPoint?) -> CGPoint {
        for _ in 0..<4 {
            let candidate = DesktopCompanionEnvironment.safeDestination(
                on: display,
                from: panelHost?.currentVisibleCenter ?? machine.currentPosition,
                avoiding: homeAnchor,
                characterSize: sizePreference.points,
                randomX: Double.random(in: 0...1, using: &rng),
                randomY: Double.random(in: 0...1, using: &rng)
            )
            if !behaviorEngine.isPingPongDestination(candidate) {
                return candidate
            }
        }
        return DesktopCompanionEnvironment.safeDestination(
            on: display,
            from: panelHost?.currentVisibleCenter ?? machine.currentPosition,
            avoiding: homeAnchor,
            characterSize: sizePreference.points
        )
    }

    private func moveCompanion(to destination: CGPoint,
                               action: DesktopCompanionAction,
                               on display: DesktopCompanionDisplay,
                               priority: DesktopCompanionActionPriority,
                               allowInterrupt: Bool = false) {
        let now = clock.now
        let planned = DesktopCompanionPlannedAction(
            priority: priority,
            channel: .locomotion,
            locomotion: action == .hop ? .hop : (action == .sidestep ? .sidestep : .float),
            destination: destination,
            targetDisplayID: display.id,
            expiresAt: now + 8
        )
        let outcome = actionPlanner.submit(planned, at: now)
        switch outcome {
        case .rejectedLowerPriority, .rejectedExpired:
            return
        case .acceptedImmediate, .queued, .coalesced:
            break
        }

        let homeInfo = resolveHomeInfo(in: world.displays.isEmpty ? currentDisplays() : world.displays)
        let result = machine.requestMoveTo(
            destination,
            action: action,
            on: display,
            visiblePosition: panelHost?.currentVisibleCenter ?? machine.currentPosition,
            homeAnchor: homeInfo?.anchor,
            characterSize: sizePreference.points,
            speed: speedPreference,
            reduceMotion: reduceMotionEnabled,
            allowInterrupt: allowInterrupt
        )
        applyCommandResult(result)
        publishState()
    }

    // MARK: - Window Discovery & Attachment (Stage 2B)

    private func configureWindowTrackerCallbacks() {
        windowTracker.onActiveAppChanged = { [weak self] pid, bundle in
            self?.world.updateActiveApp(pid: pid, bundleID: bundle)
        }
        windowTracker.onWindowsUpdated = { [weak self] windows in
            guard let self else { return }
            self.world.updateWindows(
                windows,
                ownPID: ProcessInfo.processInfo.processIdentifier,
                ownBundleID: Bundle.main.bundleIdentifier
            )
        }
        windowTracker.onNewWindowDiscovered = { [weak self] window in
            self?.handleNewWindowDiscovered(window)
        }
        windowTracker.onAttachedWindowChanged = { [weak self] updated in
            self?.handleAttachedWindowChanged(updated)
        }
    }

    private func handleNewWindowDiscovered(_ window: DesktopCompanionWindowInfo) {
        guard isEnabled, investigateWindows, !isRoamingPaused, activeSuspensionReasons.isEmpty else { return }
        let now = clock.now
        let displays = currentDisplays()
        world.updateDisplays(displays)
        guard DesktopCompanionWorldModel.isEligibleWindow(
            window,
            ownPID: ProcessInfo.processInfo.processIdentifier,
            ownBundleID: Bundle.main.bundleIdentifier,
            in: displays
        ) else { return }
        guard !world.hasRecentlyVisitedWindow(window.windowID, at: now) else { return }
        guard let landing = DesktopCompanionWorldModel.landingPoint(
            on: window, in: displays, characterSize: sizePreference.points) else { return }

        world.markWindowVisited(window.windowID, at: now)
        if restOnWindowEdges {
            world.attach(to: landing.attachment)
            windowTracker.setAttachedWindowID(window.windowID)
        }

        panelHost?.playGesture(.curiousTilt, reduceMotion: reduceMotionEnabled)
        if showAccessories {
            panelHost?.playEffect(.questionMark, palette: look.palette, reduceMotion: reduceMotionEnabled)
        }
        moveCompanion(to: landing.point, action: .float, on: landing.display, priority: .contextualReaction)
    }

    private func handleAttachedWindowChanged(_ updated: DesktopCompanionWindowInfo?) {
        guard isEnabled, activeSuspensionReasons.isEmpty else { return }
        if let reconciled = world.reconcileAttachment(with: updated, characterSize: sizePreference.points) {
            if case .restingOnDesktop = state {
                moveCompanion(to: reconciled.center, action: .glide, on: reconciled.display,
                              priority: .contextualReaction, allowInterrupt: false)
            }
        } else {
            windowTracker.setAttachedWindowID(nil)
        }
    }

    // MARK: - Multi-Display Migration (Stage 2C)

    private func migrateToDisplay(_ targetDisplay: DesktopCompanionDisplay) {
        let displays = world.displays.isEmpty ? currentDisplays() : world.displays
        guard let currentID = machine.activeDisplayID,
              let sourceDisplay = displays.first(where: { $0.id == currentID }),
              let start = panelHost?.currentVisibleCenter ?? machine.currentPosition else {
            return
        }
        let dest = DesktopCompanionEnvironment.safeDestination(
            on: targetDisplay, from: nil, avoiding: nil, characterSize: sizePreference.points)
        let route = DesktopCompanionWorldModel.planCrossDisplayRoute(
            from: start, source: sourceDisplay, to: dest, target: targetDisplay,
            characterSize: sizePreference.points)

        world.detachWindow()
        windowTracker.setAttachedWindowID(nil)

        switch route {
        case .sameDisplay(_, let destination):
            moveCompanion(to: destination, action: .float, on: targetDisplay, priority: .autonomousExploration)
        case .continuous(_, let destination):
            moveCompanion(to: destination, action: .float, on: targetDisplay, priority: .autonomousExploration)
        case .portalTransition(_, let entryPoint, _, _, let destination):
            // Gracefully step onto target display's entry edge, then float to destination.
            let host = ensurePanelHost()
            host.showSettled(
                at: entryPoint, look: look, mood: mood,
                characterSize: sizePreference.points, panelExtent: sizePreference.panelExtent,
                backingScale: targetDisplay.backingScale, reduceMotion: reduceMotionEnabled
            )
            world.updateCompanionPosition(entryPoint, displayID: targetDisplay.id)
            moveCompanion(to: destination, action: .float, on: targetDisplay, priority: .autonomousExploration, allowInterrupt: true)
        }
    }

    // MARK: - Predictive Pointer Avoidance (Stage 2D)

    private func syncPointerSamplingState() {
        let shouldSample = isEnabled && avoidPointer && activeSuspensionReasons.isEmpty
            && state.isOnDesktopOrInFlight && !explicitInteractionMode
        if shouldSample {
            startPointerSampling()
        } else {
            stopPointerSampling()
        }
    }

    private func startPointerSampling() {
        guard pointerTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in
            self?.samplePointer()
        }
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer
    }

    private func stopPointerSampling() {
        pointerTimer?.invalidate()
        pointerTimer = nil
    }

    private func samplePointer() {
        guard isEnabled, avoidPointer, activeSuspensionReasons.isEmpty,
              state.isOnDesktopOrInFlight,
              let center = panelHost?.currentVisibleCenter ?? machine.currentPosition else {
            return
        }
        let pointer = NSEvent.mouseLocation
        world.updatePointerPosition(pointer)
        let displays = world.displays.isEmpty ? currentDisplays() : world.displays
        guard let display = DesktopCompanionEnvironment.resolveDisplay(
            preferredID: machine.activeDisplayID, in: displays) else {
            return
        }
        let config = DesktopCompanionPointerAvoidanceConfig(characterSize: sizePreference.points)
        let decision = pointerAvoidance.evaluate(
            pointer: pointer,
            companionCenter: center,
            characterSize: sizePreference.points,
            display: display,
            avoidingWindows: world.eligibleWindows.map(\.frame),
            config: config,
            explicitInteractionMode: explicitInteractionMode,
            at: clock.now
        )

        switch decision {
        case .none:
            panelHost?.setTemporaryFade(false, reduceMotion: reduceMotionEnabled)
        case .retreat(let destination, let useHop):
            world.detachWindow()
            windowTracker.setAttachedWindowID(nil)
            panelHost?.setTemporaryFade(false, reduceMotion: reduceMotionEnabled)
            panelHost?.playGesture(.surprisedGlance, reduceMotion: reduceMotionEnabled)
            if showAccessories {
                panelHost?.playEffect(.exclamationMark, palette: look.palette, reduceMotion: reduceMotionEnabled)
            }
            moveCompanion(to: destination, action: useHop ? .hop : .sidestep, on: display,
                          priority: .pointerAvoidance, allowInterrupt: true)
        case .temporaryFadeOut:
            panelHost?.setTemporaryFade(true, reduceMotion: reduceMotionEnabled)
        }
    }

    // MARK: - Media Reactions (Stage 2E)

    private func subscribeToMediaIfNeeded() {
        guard mediaCancellables.isEmpty else { return }
        let music = NotchMusicService.shared
        if !music.isMonitoring {
            music.start()
        }

        music.$playback
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playback in
                self?.handleMediaUpdate(playback: playback, sources: NotchMusicService.shared.sources)
            }
            .store(in: &mediaCancellables)

        music.trackChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.handleMediaUpdate(playback: NotchMusicService.shared.playback,
                                        sources: NotchMusicService.shared.sources)
            }
            .store(in: &mediaCancellables)

        music.trackEnds
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.handleMediaUpdate(playback: nil, sources: NotchMusicService.shared.sources)
            }
            .store(in: &mediaCancellables)
    }

    private func unsubscribeFromMedia() {
        mediaCancellables.removeAll()
        NotchService.shared.syncMusicMonitoringFromCompanion()
    }

    private func handleMediaUpdate(playback: NotchPlayback?, sources: [NotchPlaybackSource]) {
        guard isEnabled else { return }
        let now = clock.now
        let previous = mediaState
        let input: DesktopCompanionMediaInput?
        if let playback {
            let source = sources.first(where: { $0.pid == playback.track.appPID })
            input = DesktopCompanionMediaInput(
                sourcePID: playback.track.appPID,
                bundleIdentifier: source?.bundleIdentifier ?? playback.track.appBundleIdentifier,
                sourceName: source?.displayName,
                isMusicApp: source?.isMusicApp ?? false,
                isPlaying: playback.isPlaying,
                title: playback.track.title,
                artist: playback.track.artist,
                album: playback.track.album,
                duration: playback.duration,
                sampledAt: playback.sampledAt.timeIntervalSinceReferenceDate
            )
        } else {
            input = nil
        }

        let updated = mediaClassifier.update(from: input, at: now)
        mediaState = updated

        guard activeSuspensionReasons.isEmpty, state.isOnDesktopOrInFlight else { return }
        if !updated.hasActivePlayback {
            if previous.hasActivePlayback {
                panelHost?.clearEffects()
                updateMood(.idle)
            }
            return
        }

        let trackChanged = updated.trackRevision != previous.trackRevision || updated.kind != previous.kind
        guard trackChanged || now >= musicReactionCooldownUntil else { return }
        musicReactionCooldownUntil = now + 8.0

        switch updated.kind {
        case .music:
            guard reactToMusic else { return }
            panelHost?.playGesture(.gentleDance, reduceMotion: reduceMotionEnabled)
            if showAccessories {
                panelHost?.playEffect(.musicalNotes, palette: look.palette, reduceMotion: reduceMotionEnabled)
            }
        case .confirmedVideo:
            guard reactToVideos else { return }
            panelHost?.playGesture(.watchingPose, reduceMotion: reduceMotionEnabled)
            if showAccessories {
                panelHost?.playEffect(.playSymbol, palette: look.palette, reduceMotion: reduceMotionEnabled)
            }
        case .podcastOrAudiobook, .unknownMedia:
            guard reactToMusic else { return }
            panelHost?.playGesture(.listeningPose, reduceMotion: reduceMotionEnabled)
        case .none, .paused:
            panelHost?.clearEffects()
        }
    }

    // MARK: - Command Execution

    private func applyCommandResult(_ result: DesktopCompanionCommandResult) {
        switch result {
        case .ignored:
            break

        case .startMotion(let spec, let displayID, let generation):
            let displays = currentDisplays()
            let scale = displays.first(where: { $0.id == displayID })?.backingScale
                ?? NSScreen.main?.backingScaleFactor ?? 2
            let host = ensurePanelHost()
            host.startMotion(
                spec,
                generation: generation,
                look: look,
                mood: mood,
                characterSize: sizePreference.points,
                panelExtent: sizePreference.panelExtent,
                backingScale: scale,
                reduceMotion: reduceMotionEnabled
            ) { [weak self] completedGen, finalPos in
                guard let self else { return }
                let completionResult = self.machine.completeAnimation(
                    generation: completedGen, finalPosition: finalPos)
                self.applyCommandResult(completionResult)
                _ = self.actionPlanner.completeLocomotion(at: self.clock.now)
                self.behaviorEngine.noteArrivedAtLocation(finalPos, at: self.clock.now)
                self.world.updateCompanionPosition(finalPos, displayID: self.machine.activeDisplayID)
                self.publishState()
            }

        case .settleAt(let position, let displayID):
            let displays = currentDisplays()
            let scale = displays.first(where: { $0.id == displayID })?.backingScale
                ?? NSScreen.main?.backingScaleFactor ?? 2
            let host = ensurePanelHost()
            host.showSettled(
                at: position,
                look: look,
                mood: mood,
                characterSize: sizePreference.points,
                panelExtent: sizePreference.panelExtent,
                backingScale: scale,
                reduceMotion: reduceMotionEnabled
            )
            world.updateCompanionPosition(position, displayID: displayID)

        case .returnImmediateToHome, .hideDesktopHost:
            panelHost?.hide()
            stopPointerSampling()
            world.updateCompanionPosition(nil, displayID: nil)
        }
        syncPointerSamplingState()
    }

    private func publishState() {
        let newOwner = machine.state.presentationOwner
        let ownerChanged = presentationOwner != newOwner
        state = machine.state
        presentationOwner = newOwner
        if ownerChanged {
            NotchService.shared.desktopCompanionPresentationDidChange()
        }
    }

    private func ensurePanelHost() -> DesktopCompanionPanelHost {
        if let panelHost { return panelHost }
        let host = DesktopCompanionPanelHost()
        host.setExplicitInteractionMode(explicitInteractionMode)
        panelHost = host
        return host
    }

    private func destroyPanelHost() {
        panelHost?.destroy()
        panelHost = nil
    }

    private func updatePanelAppearanceIfVisible() {
        guard let host = panelHost, host.isVisible else { return }
        let displays = currentDisplays()
        let scale = machine.activeDisplayID.flatMap { id in
            displays.first(where: { $0.id == id })?.backingScale
        } ?? NSScreen.main?.backingScaleFactor ?? 2
        host.configure(
            look: look,
            mood: mood,
            characterSize: sizePreference.points,
            panelExtent: sizePreference.panelExtent,
            backingScale: scale,
            reduceMotion: reduceMotionEnabled,
            idles: !state.isOnDesktopOrInFlight || presentationOwner == .desktop,
            animated: true
        )
    }

    // MARK: - Environment Resolution

    private var reduceMotionEnabled: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func currentSystemIdleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .null)
    }

    private func currentDisplays() -> [DesktopCompanionDisplay] {
        let primaryID = NSScreen.screens.first?.displayID
        return NSScreen.screens.map { screen in
            let id = screen.displayID
            return DesktopCompanionDisplay(
                id: id,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                backingScale: screen.backingScaleFactor,
                isPrimary: id == primaryID
            )
        }
    }

    private func resolveHomeInfo(in displays: [DesktopCompanionDisplay]) -> (display: DesktopCompanionDisplay, anchor: CGPoint)? {
        guard let geometry = NotchService.shared.companionHomeGeometry else { return nil }
        let restingSize = geometry.restingSize(showsContent: true)
        let anchor = DesktopCompanionEnvironment.islandHomeAnchor(
            geometry: geometry,
            side: NotchService.shared.mascotSide,
            restingSize: restingSize
        )
        let display = displays.first(where: { $0.frame.contains(anchor) })
            ?? DesktopCompanionEnvironment.resolveDisplay(preferredID: nil, in: displays)
        guard let display else { return nil }
        return (display, anchor)
    }

    private func refreshSuspensionFromSystem() {
        let notch = NotchService.shared
        if notch.isSessionLocked { activeSuspensionReasons.insert(.screenLocked) }
        if notch.isSessionSleeping { activeSuspensionReasons.insert(.systemSleeping) }
        if notch.isMissionControlActive { activeSuspensionReasons.insert(.missionControl) }
        if notch.isFullscreenActive { activeSuspensionReasons.insert(.fullscreenApp) }
        if notch.isCaptureControlsActive { activeSuspensionReasons.insert(.screenCapture) }
        if let first = activeSuspensionReasons.first {
            let result = machine.suspend(
                reason: first,
                visiblePosition: panelHost?.currentVisibleCenter ?? machine.currentPosition
            )
            applyCommandResult(result)
        }
    }

    // MARK: - Observers

    private func installObservers() {
        guard observers.isEmpty else { return }
        let def = NotificationCenter.default
        let ws = NSWorkspace.shared.notificationCenter
        let dist = DistributedNotificationCenter.default()

        func add(_ center: NotificationCenter, _ name: Notification.Name, _ block: @escaping () -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                block()
            }
            observers.append((center, token))
        }

        add(def, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.handleScreenParametersChanged()
        }
        add(def, NSApplication.willTerminateNotification) { [weak self] in
            self?.setSuspended(true, reason: .appQuitting)
            self?.destroyPanelHost()
        }
        add(def, UserDefaults.didChangeNotification) { [weak self] in
            self?.syncWithPreferences()
        }
        add(ws, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { [weak self] in
            self?.updatePanelAppearanceIfVisible()
        }
        add(ws, NSWorkspace.willSleepNotification) { [weak self] in
            self?.setSuspended(true, reason: .systemSleeping)
        }
        add(ws, NSWorkspace.didWakeNotification) { [weak self] in
            self?.setSuspended(false, reason: .systemSleeping)
        }
        add(ws, NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.setSuspended(true, reason: .displaysSleeping)
        }
        add(ws, NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.setSuspended(false, reason: .displaysSleeping)
        }
        add(ws, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in
            self?.setSuspended(true, reason: .sessionInactive)
        }
        add(ws, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in
            self?.setSuspended(false, reason: .sessionInactive)
        }
        add(dist, Notification.Name("com.apple.screenIsLocked")) { [weak self] in
            self?.setSuspended(true, reason: .screenLocked)
        }
        add(dist, Notification.Name("com.apple.screenIsUnlocked")) { [weak self] in
            self?.setSuspended(false, reason: .screenLocked)
        }
    }

    private func removeObservers() {
        for entry in observers {
            entry.center.removeObserver(entry.token)
        }
        observers.removeAll()
    }

    // MARK: - Preference Helpers

    static func isDesktopCompanionEnabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchMascotSupport.isEnabled(in: defaults)
            && defaults.bool(forKey: DefaultsKey.notchMascotDesktopEnabled)
    }

    static func desktopSize(in defaults: UserDefaults = .standard) -> DesktopCompanionSize {
        DesktopCompanionSize(rawValue: defaults.string(forKey: DefaultsKey.notchMascotDesktopSize) ?? "") ?? .medium
    }

    static func desktopSpeed(in defaults: UserDefaults = .standard) -> DesktopCompanionSpeed {
        DesktopCompanionSpeed(rawValue: defaults.string(forKey: DefaultsKey.notchMascotDesktopSpeed) ?? "") ?? .normal
    }
}
