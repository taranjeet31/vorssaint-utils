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
    @Published private(set) var presentationState: CompanionPresentationState = .face
    @Published private(set) var look: NotchMascotLook = .standard
    @Published private(set) var mood: NotchMascotMood = .idle
    @Published private(set) var sizePreference: DesktopCompanionSize = .medium
    @Published private(set) var customSizePoints: CGFloat = DesktopCompanionSize.medium.points

    var effectiveCharacterSize: CGFloat {
        max(20, min(120, customSizePoints))
    }

    var effectivePanelExtent: CGFloat {
        (effectiveCharacterSize * 2.2).rounded(.up)
    }
    @Published private(set) var speedPreference: DesktopCompanionSpeed = .normal
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var isRoamingPaused: Bool = false
    @Published private(set) var explicitInteractionMode: Bool = false
    @Published private(set) var mediaState: DesktopCompanionMediaState = .empty
    @Published private(set) var characterID: String = CharacterRegistry.shared.defaultCharacterID
    @Published private(set) var paletteID: String = "classic"
    @Published private(set) var activePack: CharacterPack = CharacterRegistry.shared.pack(
        id: CharacterRegistry.shared.defaultCharacterID
    ) ?? CharacterRegistry.builtInMascotPack()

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
    private var quietMode: Bool = false
    private var hideInFullscreen: Bool = true
    private var reduceWhileWorking: Bool = false
    private var keepAtHome: Bool = false
    private var reactToSystem: Bool = true
    private var independentActivities: Bool = true
    private var cursorInteractions: Bool = true
    private var compactDesktopEnabled: Bool = false
    private var thoughtsEnabled: Bool = true
    private var pinnedRemindersEnabled: Bool = true
    private var reminderGuardianEnabled: Bool = true
    private var pauseThoughtsInGuardianMode: Bool = true
    private var thoughtPreferences: CompanionThoughtPreferences = .load()

    // Cooperating subsystems
    private var machine = DesktopCompanionMachine()
    private var behaviorEngine = DesktopCompanionBehaviorEngine()
    private var companionEngine = CompanionBehaviorEngine(
        pack: CharacterRegistry.shared.pack(id: CharacterRegistry.shared.defaultCharacterID)
            ?? CharacterRegistry.builtInMascotPack()
    )
    private var presentationController = CompanionPresentationController(
        pack: CharacterRegistry.shared.pack(id: CharacterRegistry.shared.defaultCharacterID)
            ?? CharacterRegistry.builtInMascotPack()
    )
    private var presentationTimer: Timer?
    private var presentationCompletion: ((CompanionPresentationTransitionOutcome) -> Void)?
    private var thinkingCloudPanel: DesktopCompanionThinkingCloudPanel?
    private var pinnedCloudPanels: [UUID: DesktopCompanionThinkingCloudPanel] = [:]
    private var thoughtScheduler = CompanionThoughtScheduler()
    private var guardianActiveAnchorID: String?
    private var guardianVisitedAnchorIDs: [String] = []
    private var guardianDragDebounceWork: DispatchWorkItem?
    private var lastLowBatteryReactionAt: TimeInterval = -.infinity
    private var isLowBatteryActive: Bool = false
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
        bridge.onSystemReaction = { [weak self] reaction in
            self?.triggerSystemReaction(reaction)
        }
        configureWindowTrackerCallbacks()
    }

    // MARK: - Lifecycle & Preferences

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let enabled = Self.isDesktopCompanionEnabled(in: defaults)
        look = NotchMascotSupport.look()
        sizePreference = Self.desktopSize(in: defaults)
        if let rawCustom = defaults.object(forKey: DefaultsKey.notchMascotDesktopCustomSize) as? Double, rawCustom > 0 {
            customSizePoints = max(20, min(120, CGFloat(rawCustom)))
        } else {
            customSizePoints = sizePreference.points
        }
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
        quietMode = defaults.bool(forKey: DefaultsKey.notchMascotDesktopQuietMode)
        hideInFullscreen = defaults.object(forKey: DefaultsKey.notchMascotDesktopHideInFullscreen) as? Bool ?? true
        reduceWhileWorking = defaults.bool(forKey: DefaultsKey.notchMascotDesktopReduceWhileWorking)
        keepAtHome = defaults.bool(forKey: DefaultsKey.notchMascotDesktopKeepAtHome)
        reactToSystem = defaults.object(forKey: DefaultsKey.notchMascotDesktopReactToSystem) as? Bool ?? true
        independentActivities = defaults.object(forKey: DefaultsKey.notchMascotDesktopIndependentActivities) as? Bool ?? true
        cursorInteractions = defaults.object(forKey: DefaultsKey.notchMascotDesktopCursorInteractions) as? Bool ?? true
        compactDesktopEnabled = defaults.bool(forKey: DefaultsKey.notchMascotDesktopCompactEnabled)
        thoughtsEnabled = defaults.object(forKey: DefaultsKey.notchMascotDesktopThoughtsEnabled) as? Bool ?? true
        pinnedRemindersEnabled = defaults.object(forKey: DefaultsKey.notchMascotPinnedRemindersEnabled) as? Bool ?? true
        reminderGuardianEnabled = defaults.object(forKey: DefaultsKey.notchMascotReminderGuardianEnabled) as? Bool ?? true
        pauseThoughtsInGuardianMode = defaults.object(forKey: DefaultsKey.notchMascotPauseThoughtsInGuardianMode) as? Bool ?? true
        let nextThoughtPrefs = CompanionThoughtPreferences.load(from: defaults)
        if nextThoughtPrefs != thoughtPreferences {
            thoughtPreferences = nextThoughtPrefs
            thoughtScheduler.reschedule(at: clock.now, preferences: nextThoughtPrefs)
        }
        if !thoughtsEnabled {
            thinkingCloudPanel?.hide(animated: false)
            hideAllPinnedReminderPanels()
        }

        let requestedCharacterID = defaults.string(forKey: DefaultsKey.notchMascotCharacterID)
            ?? CharacterRegistry.shared.defaultCharacterID
        let resolvedPack = CharacterRegistry.shared.pack(id: requestedCharacterID)
            ?? CharacterRegistry.shared.pack(id: CharacterRegistry.shared.defaultCharacterID)
            ?? CharacterRegistry.builtInMascotPack()
        if resolvedPack.id != activePack.id {
            cancelPresentationTransition()
            actionPlanner.reset()
            panelHost?.clearEffects()
            panelHost?.setGrappleWorldAnchor(nil)
            thinkingCloudPanel?.hide(animated: false)
            setExplicitInteractionMode(false)
            activePack = resolvedPack
            characterID = resolvedPack.id
            companionEngine.setPack(resolvedPack, at: clock.now)
            presentationController.setPack(resolvedPack, at: clock.now)
            presentationState = presentationController.state
        }
        paletteID = defaults.string(forKey: DefaultsKey.notchMascotPaletteID) ?? "classic"
        AudioWearableService.shared.syncFromPreferences(defaults: defaults)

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
            hideAllPinnedReminderPanels()
        } else {
            refreshSuspensionFromSystem()
            updatePanelAppearanceIfVisible()
            syncPinnedReminderPanels()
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

        if state == .atHome && activePack.supportsMultiModePresentation,
           let anchor = homeInfo?.anchor {
            // Departure handoff: settle at safe staging point outside Island in face mode,
            // expand to full body, then begin exploring.
            let staging = CGPoint(x: anchor.x, y: anchor.y - max(28, effectiveCharacterSize * 0.85))
            let settleResult = machine.requestExplore(
                homeAnchor: staging,
                display: targetDisplay,
                characterSize: effectiveCharacterSize,
                speed: speedPreference,
                reduceMotion: true
            )
            applyCommandResult(settleResult)
            panelHost?.setPresentationState(.face, clipID: "idle", frameIndex: 0)
            requestPresentationMode(.body, pendingIntent: .explore, explicit: true) { [weak self] _ in
                guard let self, self.isEnabled, self.activeSuspensionReasons.isEmpty else { return }
                let dest: CGPoint
                if self.isGuardianModeActive, let guardian = self.pickGuardianDestination(displays: [targetDisplay]) {
                    dest = guardian.point
                } else {
                    dest = self.pickNonPingPongDestination(on: targetDisplay, homeAnchor: homeInfo?.anchor)
                }
                self.moveCompanion(to: dest, action: .float, on: targetDisplay, priority: .userCommand)
            }
            publishState()
            return
        }

        let result = machine.requestExplore(
            homeAnchor: homeInfo?.anchor,
            display: targetDisplay,
            characterSize: effectiveCharacterSize,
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
        panelHost?.setGrappleWorldAnchor(nil)
        thinkingCloudPanel?.hide(animated: !reduceMotionEnabled)

        let displays = currentDisplays()
        let homeInfo = resolveHomeInfo(in: displays)

        if activePack.supportsMultiModePresentation && presentationController.state != .face {
            let targetDisplay = homeInfo?.display ?? DesktopCompanionEnvironment.resolveDisplay(
                preferredID: machine.activeDisplayID, in: displays)
            let staging = homeInfo.map {
                CGPoint(x: $0.anchor.x, y: $0.anchor.y - max(28, effectiveCharacterSize * 0.85))
            }
            let collapseAndDock = { [weak self] in
                guard let self else { return }
                self.requestPresentationMode(.face, explicit: true) { [weak self] _ in
                    guard let self else { return }
                    let result = self.machine.requestReturnHome(
                        visiblePosition: self.panelHost?.currentVisibleCenter ?? self.machine.currentPosition,
                        homeAnchor: homeInfo?.anchor,
                        targetDisplayID: homeInfo?.display.id ?? self.machine.activeDisplayID,
                        characterSize: self.effectiveCharacterSize,
                        speed: self.speedPreference,
                        reduceMotion: self.reduceMotionEnabled
                    )
                    self.applyCommandResult(result)
                    self.publishState()
                }
            }
            if let staging, let targetDisplay,
               let current = panelHost?.currentVisibleCenter ?? machine.currentPosition,
               hypot(current.x - staging.x, current.y - staging.y) > 12 {
                moveCompanion(to: staging, action: .returnHome, on: targetDisplay, priority: .userCommand)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    collapseAndDock()
                }
            } else {
                collapseAndDock()
            }
            return
        }

        let result = machine.requestReturnHome(
            visiblePosition: panelHost?.currentVisibleCenter ?? machine.currentPosition,
            homeAnchor: homeInfo?.anchor,
            targetDisplayID: homeInfo?.display.id ?? machine.activeDisplayID,
            characterSize: effectiveCharacterSize,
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
        syncPointerSamplingState()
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
            characterSize: effectiveCharacterSize,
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
            cancelPresentationTransition()
            thinkingCloudPanel?.hide(animated: false)
            presentationController.preemptForSafety(
                resetToFace: reason == .screenLocked || reason == .systemSleeping,
                at: clock.now
            )
            presentationState = presentationController.state
            setExplicitInteractionMode(false)
            let result = machine.suspend(
                reason: reason,
                visiblePosition: panelHost?.currentVisibleCenter ?? machine.currentPosition
            )
            applyCommandResult(result)
            publishState()
        } else {
            activeSuspensionReasons.remove(reason)
            guard activeSuspensionReasons.isEmpty else { return }
            let result = machine.resume(displays: currentDisplays(), characterSize: effectiveCharacterSize)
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
            displays: displays, characterSize: effectiveCharacterSize)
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
        AudioWearableService.shared.startIfNeeded()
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
        thoughtScheduler.clearOnSuspension()
        hideAllPinnedReminderPanels()
        if !NotchMascotSupport.isEnabled() {
            AudioWearableService.shared.stop()
        }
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

        // Compact desktop presentation check (off by default)
        if case .restingOnDesktop = state, activePack.supportsMultiModePresentation {
            let isIncompatible = explicitInteractionMode || mediaState.hasActivePlayback
            presentationController.updateQuietRestTracking(
                at: now,
                isStationaryAtSafeAnchor: true,
                isIncompatibleActivity: isIncompatible
            )
            if presentationController.isEligibleForCompactDesktopCollapse(
                at: now,
                compactDesktopEnabled: compactDesktopEnabled,
                isStationaryAtSafeAnchor: true,
                isIncompatibleActivity: isIncompatible
            ) {
                requestPresentationMode(.face, explicit: false)
                scheduleNextBehaviorEvaluation()
                return
            }
            if !isIncompatible && !presentationController.state.isTransitioning {
                if presentationController.state == .body,
                   presentationController.canCollapseAutonomously(at: now, explicit: false),
                   Double.random(in: 0...1, using: &rng) < 0.22 {
                    requestPresentationMode(.face, explicit: false)
                    scheduleNextBehaviorEvaluation()
                    return
                } else if presentationController.state == .face,
                          Double.random(in: 0...1, using: &rng) < 0.35 {
                    requestPresentationMode(.body, explicit: false)
                    scheduleNextBehaviorEvaluation()
                    return
                }
            }
        }

        // Evaluate autonomous thinking cloud schedule (independent of multi-mode).
        let isRestingNow: Bool
        if case .restingOnDesktop = state { isRestingNow = true } else { isRestingNow = false }
        let isIncompatibleNow = explicitInteractionMode || presentationController.state.isTransitioning || !isRestingNow
        AudioWearableService.shared.setSwitchEligible(!isIncompatibleNow)

        if case .restingOnDesktop = state,
           thoughtScheduler.evaluate(
               at: now,
               thoughtsEnabled: thoughtsEnabled,
               isQuiet: quietMode,
               isReduceWhileWorking: reduceWhileWorking,
               isSuspended: !activeSuspensionReasons.isEmpty,
               isPausedForGuardian: isGuardianModeActive && pauseThoughtsInGuardianMode,
               isThoughtVisible: thinkingCloudPanel?.isVisible ?? false,
               preferences: thoughtPreferences
           ) {
            showRandomThoughtNow()
        }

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
            if isGuardianModeActive,
               let guardian = pickGuardianDestination(displays: displays) {
                moveCompanion(to: guardian.point, action: .float, on: guardian.display, priority: .autonomousExploration)
            } else {
                let dest = pickNonPingPongDestination(on: activeDisplay, homeAnchor: homeInfo?.anchor)
                moveCompanion(to: dest, action: .float, on: activeDisplay, priority: .autonomousExploration)
            }

        case .exploreEdge:
            if isGuardianModeActive,
               let guardian = pickGuardianDestination(displays: displays) {
                moveCompanion(to: guardian.point, action: .float, on: guardian.display, priority: .autonomousExploration)
            } else {
                let bounds = activeDisplay.safeCenterBounds(characterSize: effectiveCharacterSize)
                let edgeX = Bool.random(using: &rng) ? bounds.minX + 12 : bounds.maxX - 12
                let edgeY = CGFloat.random(in: bounds.minY...bounds.maxY, using: &rng)
                moveCompanion(to: CGPoint(x: edgeX, y: edgeY), action: .glide, on: activeDisplay, priority: .autonomousExploration)
            }

        case .floatToPointOfInterest:
            if isGuardianModeActive,
               let guardian = pickGuardianDestination(displays: displays) {
                moveCompanion(to: guardian.point, action: .float, on: guardian.display, priority: .autonomousExploration)
            } else if let win = world.eligibleWindows.first(where: { !world.hasRecentlyVisitedWindow($0.windowID, at: now) }),
               let landing = DesktopCompanionWorldModel.landingPoint(
                   on: win, in: displays, characterSize: effectiveCharacterSize,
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
            if isGuardianModeActive,
               let guardian = pickGuardianDestination(displays: displays) {
                moveCompanion(to: guardian.point, action: .hop, on: guardian.display, priority: .autonomousExploration)
            } else {
                let current = panelHost?.currentVisibleCenter ?? machine.currentPosition ?? CGPoint(x: activeDisplay.visibleFrame.midX, y: activeDisplay.visibleFrame.midY)
                let dx = CGFloat.random(in: -90...90, using: &rng)
                let dy = CGFloat.random(in: -50...50, using: &rng)
                let dest = activeDisplay.clampCenter(CGPoint(x: current.x + dx, y: current.y + dy), characterSize: effectiveCharacterSize)
                moveCompanion(to: dest, action: .hop, on: activeDisplay, priority: .autonomousExploration)
            }

        case .rollOrWobble:
            if look.shape == .ball || look.shape == .egg {
                let current = panelHost?.currentVisibleCenter ?? machine.currentPosition ?? CGPoint(x: activeDisplay.visibleFrame.midX, y: activeDisplay.visibleFrame.midY)
                let dx = CGFloat.random(in: -80...80, using: &rng)
                let dest = activeDisplay.clampCenter(CGPoint(x: current.x + dx, y: current.y), characterSize: effectiveCharacterSize)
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
                characterSize: effectiveCharacterSize,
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
            characterSize: effectiveCharacterSize
        )
    }

    private func moveCompanion(to destination: CGPoint,
                               action: DesktopCompanionAction,
                               on display: DesktopCompanionDisplay,
                               priority: DesktopCompanionActionPriority,
                               allowInterrupt: Bool = false) {
        if action != .returnHome && activePack.supportsMultiModePresentation
            && presentationController.state == .face && state.isOnDesktopOrInFlight {
            requestPresentationMode(.body, pendingIntent: .walk, explicit: false) { [weak self] outcome in
                guard let self, outcome.completed, self.isEnabled, self.activeSuspensionReasons.isEmpty else { return }
                self.moveCompanion(to: destination, action: action, on: display, priority: priority, allowInterrupt: allowInterrupt)
            }
            return
        }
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
            characterSize: effectiveCharacterSize,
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
            on: window, in: displays, characterSize: effectiveCharacterSize) else { return }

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
        if let reconciled = world.reconcileAttachment(with: updated, characterSize: effectiveCharacterSize) {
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
            on: targetDisplay, from: nil, avoiding: nil, characterSize: effectiveCharacterSize)
        let route = DesktopCompanionWorldModel.planCrossDisplayRoute(
            from: start, source: sourceDisplay, to: dest, target: targetDisplay,
            characterSize: effectiveCharacterSize)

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
                at: entryPoint,
                pack: activePack,
                paletteID: paletteID,
                look: look,
                mood: mood,
                characterSize: effectiveCharacterSize,
                panelExtent: effectivePanelExtent,
                backingScale: targetDisplay.backingScale,
                facing: entryPoint.x <= destination.x ? .right : .left,
                reduceMotion: reduceMotionEnabled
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
        if cursorInteractions {
            let dx = max(-1, min(1, (pointer.x - center.x) / 140.0))
            let dy = max(-1, min(1, (center.y - pointer.y) / 140.0))
            panelHost?.setNormalizedGaze(CGPoint(x: dx, y: dy))
        }
        let config = DesktopCompanionPointerAvoidanceConfig(characterSize: effectiveCharacterSize)
        let decision = pointerAvoidance.evaluate(
            pointer: pointer,
            companionCenter: center,
            characterSize: effectiveCharacterSize,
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
                pack: activePack,
                paletteID: paletteID,
                look: look,
                mood: mood,
                characterSize: effectiveCharacterSize,
                panelExtent: effectivePanelExtent,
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
            let facing: CompanionFacingDirection = (position.x < (world.displays.first(where: { $0.id == displayID })?.visibleFrame.midX ?? position.x)) ? .right : .left
            host.showSettled(
                at: position,
                pack: activePack,
                paletteID: paletteID,
                look: look,
                mood: mood,
                characterSize: effectiveCharacterSize,
                panelExtent: effectivePanelExtent,
                backingScale: scale,
                facing: facing,
                reduceMotion: reduceMotionEnabled
            )
            world.updateCompanionPosition(position, displayID: displayID)

        case .returnImmediateToHome, .hideDesktopHost:
            panelHost?.hide()
            thinkingCloudPanel?.hide(animated: false)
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
        host.onDragBegan = { [weak self] _ in
            guard let self else { return }
            self.handleCompanionEvent(.grabStarted)
        }
        host.onDragMoved = { [weak self] center in
            guard let self else { return }
            self.world.updateCompanionPosition(center, displayID: self.machine.activeDisplayID)
            if let display = DesktopCompanionEnvironment.resolveDisplay(
                preferredID: self.machine.activeDisplayID, in: self.world.displays) {
                self.thinkingCloudPanel?.updateAnchor(
                    companionCenter: center,
                    characterSize: self.effectiveCharacterSize,
                    displayBounds: display.visibleFrame
                )
            }
        }
        host.onDragEnded = { [weak self] finalCenter in
            guard let self else { return }
            self.world.detachWindow()
            self.windowTracker.setAttachedWindowID(nil)
            let displayID = self.machine.activeDisplayID ?? self.currentDisplays().first?.id ?? CGMainDisplayID()
            self.world.updateCompanionPosition(finalCenter, displayID: displayID)
            self.handleCompanionEvent(.grabEnded)
        }
        host.onClicked = { [weak self] in
            guard let self, self.explicitInteractionMode else { return }
            if self.activePack.supportsMultiModePresentation {
                let nextMode: CompanionPresentationMode = self.presentationController.state == .face ? .body : .face
                self.requestPresentationMode(nextMode, explicit: true)
            } else {
                self.playCharacterIntent(.greet, expression: .happy)
            }
        }
        host.onPositionChanged = { [weak self] center in
            guard let self, let cloud = self.thinkingCloudPanel, cloud.isVisible else { return }
            if let display = DesktopCompanionEnvironment.resolveDisplay(
                preferredID: self.machine.activeDisplayID, in: self.world.displays) {
                cloud.updateAnchor(
                    companionCenter: center,
                    characterSize: self.effectiveCharacterSize,
                    displayBounds: display.visibleFrame
                )
            }
        }
        panelHost = host
        return host
    }

    private func destroyPanelHost() {
        thinkingCloudPanel?.hide(animated: false)
        thinkingCloudPanel = nil
        panelHost?.destroy()
        panelHost = nil
    }

    func showRandomThoughtNow(item overrideItem: CompanionThoughtItem? = nil) {
        syncWithPreferences()
        guard isEnabled, activeSuspensionReasons.isEmpty else { return }
        if state == .atHome {
            exploreDesktop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in
                guard let self, self.state.isOnDesktopOrInFlight else { return }
                self.showRandomThoughtNow(item: overrideItem)
            }
            return
        }
        let pinnedThoughtIDs = Set(CompanionPinnedReminderStore.shared.pinnedReminders.map(\.thoughtID))
        let resolvedItem: CompanionThoughtItem?
        if let overrideItem {
            resolvedItem = overrideItem
        } else {
            resolvedItem = CompanionThoughtStore.shared.randomThought(
                for: characterID,
                allowedCategories: thoughtPreferences.effectiveAllowedCategories,
                excludingIDs: pinnedThoughtIDs,
                lastShownID: thoughtScheduler.lastShownThoughtID
            )
        }
        guard let item = resolvedItem else { return }
        thoughtScheduler.lastShownThoughtID = item.id

        let displays = world.displays.isEmpty ? currentDisplays() : world.displays
        guard let activeDisplay = DesktopCompanionEnvironment.resolveDisplay(
            preferredID: machine.activeDisplayID, in: displays),
              let center = panelHost?.currentVisibleCenter ?? machine.currentPosition else { return }
        let cloud = thinkingCloudPanel ?? {
            let panel = DesktopCompanionThinkingCloudPanel()
            thinkingCloudPanel = panel
            return panel
        }()
        cloud.show(
            item: item,
            companionCenter: center,
            characterSize: effectiveCharacterSize,
            displayBounds: activeDisplay.visibleFrame,
            reduceMotion: reduceMotionEnabled,
            onToggleReminder: { toggled in
                CompanionThoughtStore.shared.toggleReminderCompletion(id: toggled.id)
                self.syncPinnedReminderPanels()
            },
            onPinToggle: { [weak self] pinnedItem, frame in
                guard let self else { return }
                cloud.hide(animated: !self.reduceMotionEnabled)
                self.pinReminder(
                    pinnedItem,
                    initialCenter: CGPoint(x: frame.midX, y: frame.midY),
                    displayID: activeDisplay.id
                )
            }
        )
    }

    // MARK: - Pinned Reminders & Guardian Mode

    var isGuardianModeActive: Bool {
        isEnabled
            && thoughtsEnabled
            && pinnedRemindersEnabled
            && reminderGuardianEnabled
            && activeSuspensionReasons.isEmpty
            && !activeGuardianAnchors().isEmpty
    }

    func activeGuardianAnchors(displays overrideDisplays: [DesktopCompanionDisplay]? = nil) -> [CompanionEnvironmentAnchor] {
        let displays = overrideDisplays ?? (world.displays.isEmpty ? currentDisplays() : world.displays)
        guard !displays.isEmpty else { return [] }
        let eligible = CompanionPinnedReminderStore.shared.eligiblePinnedReminders(for: characterID)
        return eligible.compactMap { entry in
            guard let resolved = CompanionGuardianCoordinator.resolvedPinnedScreenFrame(
                for: entry.pin,
                displays: displays
            ) else { return nil }
            return CompanionEnvironmentAnchor(
                id: entry.pin.id.uuidString,
                kind: .pinnedReminderCloud,
                displayID: resolved.display.id,
                frame: resolved.frame
            )
        }
    }

    func pinReminder(_ item: CompanionThoughtItem,
                     initialCenter: CGPoint? = nil,
                     displayID: CGDirectDisplayID? = nil) {
        guard item.kind == .reminder, !item.isCompleted, pinnedRemindersEnabled else { return }
        let displays = world.displays.isEmpty ? currentDisplays() : world.displays
        guard let targetDisplay = DesktopCompanionEnvironment.resolveDisplay(
            preferredID: displayID ?? machine.activeDisplayID,
            in: displays
        ) ?? displays.first else { return }

        let fallbackCenter = CGPoint(
            x: targetDisplay.visibleFrame.maxX - 160,
            y: targetDisplay.visibleFrame.maxY - 120
        )
        let norm = CompanionGuardianCoordinator.normalizedPosition(
            for: initialCenter ?? fallbackCenter,
            in: targetDisplay
        )
        guard let pin = CompanionPinnedReminderStore.shared.pin(
            item: item,
            displayIdentifier: CompanionGuardianCoordinator.displayIdentifier(for: targetDisplay),
            normalizedPosition: norm
        ) else { return }

        syncPinnedReminderPanels()
        if reminderGuardianEnabled && isEnabled && activeSuspensionReasons.isEmpty {
            navigateToPinnedReminder(pinID: pin.id, displays: displays)
        }
    }

    func unpinReminder(pinID: UUID) {
        CompanionPinnedReminderStore.shared.unpin(pinID: pinID)
        syncPinnedReminderPanels()
    }

    func unpinAllReminders() {
        CompanionPinnedReminderStore.shared.unpinAll()
        syncPinnedReminderPanels()
    }

    func locatePinnedReminder(pinID: UUID) {
        let displays = world.displays.isEmpty ? currentDisplays() : world.displays
        syncPinnedReminderPanels()
        navigateToPinnedReminder(pinID: pinID, displays: displays)
    }

    func syncPinnedReminderPanels() {
        CompanionPinnedReminderStore.shared.reconcileWithThoughtStore(.shared)

        guard isEnabled, thoughtsEnabled, pinnedRemindersEnabled, activeSuspensionReasons.isEmpty else {
            hideAllPinnedReminderPanels()
            return
        }

        let displays = world.displays.isEmpty ? currentDisplays() : world.displays
        let eligible = CompanionPinnedReminderStore.shared.eligiblePinnedReminders(for: characterID)
        let eligibleIDs = Set(eligible.map { $0.pin.id })

        for (existingID, panel) in pinnedCloudPanels where !eligibleIDs.contains(existingID) {
            panel.hide(animated: !reduceMotionEnabled)
            pinnedCloudPanels.removeValue(forKey: existingID)
        }

        for (pin, item) in eligible {
            guard let resolved = CompanionGuardianCoordinator.resolvedPinnedScreenFrame(
                for: pin,
                displays: displays
            ) else { continue }
            let panel = pinnedCloudPanels[pin.id] ?? {
                let p = DesktopCompanionThinkingCloudPanel()
                pinnedCloudPanels[pin.id] = p
                return p
            }()
            panel.showPinned(
                pinID: pin.id,
                item: item,
                center: resolved.center,
                displayBounds: resolved.display.visibleFrame,
                reduceMotion: reduceMotionEnabled,
                onToggleReminder: { [weak self] toggled in
                    CompanionThoughtStore.shared.toggleReminderCompletion(id: toggled.id)
                    self?.handlePinnedReminderCompleted()
                },
                onUnpin: { [weak self] _ in
                    self?.unpinReminder(pinID: pin.id)
                },
                onDismiss: { [weak self] _ in
                    self?.unpinReminder(pinID: pin.id)
                },
                onMoved: { _ in },
                onEnded: { [weak self] finalCenter in
                    guard let self else { return }
                    let latestDisplays = self.currentDisplays()
                    let dropDisplay = latestDisplays.first(where: { $0.visibleFrame.contains(finalCenter) })
                        ?? resolved.display
                    let normalized = CompanionGuardianCoordinator.normalizedPosition(
                        for: finalCenter,
                        in: dropDisplay
                    )
                    CompanionPinnedReminderStore.shared.updatePosition(
                        pinID: pin.id,
                        displayIdentifier: CompanionGuardianCoordinator.displayIdentifier(for: dropDisplay),
                        normalizedPosition: normalized
                    )
                    self.scheduleGuardianFollowAfterDrag(pinID: pin.id)
                }
            )
        }
    }

    private func hideAllPinnedReminderPanels() {
        for (_, panel) in pinnedCloudPanels {
            panel.hide(animated: false)
        }
        pinnedCloudPanels.removeAll()
    }

    private func handlePinnedReminderCompleted() {
        syncPinnedReminderPanels()
        // Play a brief character-specific positive reaction when a pinned reminder is completed.
        panelHost?.playIntent(.celebrate)
        panelHost?.playEffect(.stars, palette: look.palette, reduceMotion: reduceMotionEnabled)

        if isGuardianModeActive {
            let displays = world.displays.isEmpty ? currentDisplays() : world.displays
            if let next = pickGuardianDestination(displays: displays) {
                moveCompanion(to: next.point, action: .float, on: next.display, priority: .autonomousExploration)
            }
        }
    }

    private func scheduleGuardianFollowAfterDrag(pinID: UUID) {
        guardianDragDebounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isGuardianModeActive else { return }
            let displays = self.currentDisplays()
            self.navigateToPinnedReminder(pinID: pinID, displays: displays)
        }
        guardianDragDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.40, execute: work)
    }

    private func navigateToPinnedReminder(pinID: UUID, displays: [DesktopCompanionDisplay]) {
        guard isEnabled, activeSuspensionReasons.isEmpty else { return }
        let anchors = activeGuardianAnchors(displays: displays)
        let targetID = pinID.uuidString
        guard let anchor = anchors.first(where: { $0.id == targetID }),
              let display = displays.first(where: { $0.id == anchor.displayID }) ?? displays.first else {
            return
        }
        let spots = CompanionGuardianCoordinator.surroundingRestingPoints(
            around: anchor.frame,
            characterSize: effectiveCharacterSize,
            displayBounds: display.visibleFrame
        )
        let dest = spots.first?.point ?? display.clampCenter(
            CGPoint(x: anchor.frame.midX, y: anchor.frame.minY - max(24, effectiveCharacterSize)),
            characterSize: effectiveCharacterSize
        )
        guardianActiveAnchorID = anchor.id
        if !guardianVisitedAnchorIDs.contains(anchor.id) {
            guardianVisitedAnchorIDs.append(anchor.id)
        }

        if state == .atHome {
            exploreDesktop()
            return
        }
        if activePack.supportsMultiModePresentation && presentationController.state != .body {
            requestPresentationMode(.body, pendingIntent: .explore, explicit: false) { [weak self] _ in
                self?.moveCompanion(to: dest, action: .float, on: display, priority: .autonomousExploration)
            }
            return
        }
        moveCompanion(to: dest, action: .float, on: display, priority: .autonomousExploration)
    }

    private func pickGuardianDestination(displays: [DesktopCompanionDisplay]) -> (point: CGPoint, display: DesktopCompanionDisplay)? {
        let anchors = activeGuardianAnchors(displays: displays)
        guard let picked = CompanionGuardianCoordinator.pickNextDestination(
            anchors: anchors,
            currentAnchorID: guardianActiveAnchorID,
            visitedAnchorIDs: guardianVisitedAnchorIDs,
            characterSize: effectiveCharacterSize,
            displays: displays,
            allowMultiDisplay: displayMode == .exploreAll || displayMode == .followActive,
            currentDisplayID: machine.activeDisplayID
        ) else {
            return nil
        }
        guardianActiveAnchorID = picked.anchor.id
        if !guardianVisitedAnchorIDs.contains(picked.anchor.id) {
            guardianVisitedAnchorIDs.append(picked.anchor.id)
            if guardianVisitedAnchorIDs.count > anchors.count {
                guardianVisitedAnchorIDs.removeFirst()
            }
        }
        return (picked.point, picked.display)
    }

    private func updatePanelAppearanceIfVisible() {
        guard let host = panelHost, host.isVisible else { return }
        let displays = currentDisplays()
        let scale = machine.activeDisplayID.flatMap { id in
            displays.first(where: { $0.id == id })?.backingScale
        } ?? NSScreen.main?.backingScaleFactor ?? 2
        host.configure(
            pack: activePack,
            paletteID: paletteID,
            look: look,
            mood: mood,
            characterSize: effectiveCharacterSize,
            panelExtent: effectivePanelExtent,
            backingScale: scale,
            reduceMotion: reduceMotionEnabled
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
            AudioWearableService.shared.reconcileAfterWakeOrUnlock()
        }
        add(ws, NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.setSuspended(true, reason: .displaysSleeping)
        }
        add(ws, NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.setSuspended(false, reason: .displaysSleeping)
            AudioWearableService.shared.reconcileAfterWakeOrUnlock()
        }
        add(ws, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in
            self?.setSuspended(true, reason: .sessionInactive)
        }
        add(ws, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in
            self?.setSuspended(false, reason: .sessionInactive)
            AudioWearableService.shared.reconcileAfterWakeOrUnlock()
        }
        add(dist, Notification.Name("com.apple.screenIsLocked")) { [weak self] in
            self?.setSuspended(true, reason: .screenLocked)
        }
        add(dist, Notification.Name("com.apple.screenIsUnlocked")) { [weak self] in
            self?.setSuspended(false, reason: .screenLocked)
            AudioWearableService.shared.reconcileAfterWakeOrUnlock()
        }
    }

    private func removeObservers() {
        for entry in observers {
            entry.center.removeObserver(entry.token)
        }
        observers.removeAll()
    }

    // MARK: - Character Engine Event & Preview Integration

    func triggerSystemReaction(_ reaction: NotchMascotReaction) {
        let event: CompanionEvent
        switch reaction {
        case .celebrate: event = .agentCompleted
        case .love: event = .chargingStarted
        case .surprised: event = .timerCompleted
        case .flash: event = .screenshotTaken
        case .confused: event = .downloadFailed
        case .wakeUp: event = .screenUnlocked
        case .yawn: event = .lowBattery
        case .perk: event = .keepAwakeEnabled
        case .bounce: event = .calendarEventStarting
        case .hush: event = .micMuted
        case .ready: event = .timerStarted
        case .groove: event = .mediaChanged(.music)
        }
        handleCompanionEvent(event)
    }

    func handleCompanionEvent(_ event: CompanionEvent) {
        let now = clock.now
        if case .lowBattery = event {
            guard !isLowBatteryActive, now - lastLowBatteryReactionAt >= 120 else { return }
            isLowBatteryActive = true
            lastLowBatteryReactionAt = now
        } else if case .chargingStarted = event {
            isLowBatteryActive = false
        } else if case .batteryRecovered = event {
            isLowBatteryActive = false
        }

        let ctx = buildCompanionContext()
        let decision = companionEngine.update(at: now, context: ctx, events: [event])
        guard !decision.hidden else { return }

        if state == .atHome || presentationController.state == .face {
            // In compact face mode, minor events express via face without forcing full-body expansion
            panelHost?.setExpression(decision.expression)
            return
        }
        guard state.isOnDesktopOrInFlight else { return }
        executeCharacterClip(decision.clipID, intent: decision.intent, expression: decision.expression)
    }

    func playCharacterIntent(_ intent: CompanionIntent, expression: CompanionExpression? = nil) {
        let clipID = activePack.resolveIntentName(for: intent)
        executeCharacterClip(clipID, intent: intent, expression: expression)
    }

    func playCharacterClip(_ clipID: String, expression: CompanionExpression? = nil) {
        executeCharacterClip(clipID, intent: nil, expression: expression)
    }

    private func executeCharacterClip(_ clipID: String, intent: CompanionIntent?, expression: CompanionExpression?) {
        if let intent, activePack.supportsMultiModePresentation,
           presentationController.requiresBodyMode(for: intent),
           presentationController.state == .face,
           state.isOnDesktopOrInFlight {
            requestPresentationMode(.body, pendingIntent: intent, pendingClipID: clipID, explicit: false) { [weak self] outcome in
                guard let self, outcome.completed else { return }
                self.performDesktopClip(clipID, intent: intent, expression: expression)
            }
            return
        }
        performDesktopClip(clipID, intent: intent, expression: expression)
    }

    private func performDesktopClip(_ clipID: String, intent: CompanionIntent?, expression: CompanionExpression?) {
        if intent == .grapple {
            let displays = currentDisplays()
            if let win = world.eligibleWindows.first,
               let landing = DesktopCompanionWorldModel.landingPoint(
                   on: win, in: displays, characterSize: effectiveCharacterSize, randomRatio: 0.75) {
                panelHost?.setGrappleWorldAnchor(landing.point)
                panelHost?.playClip(clipID, expression: expression ?? .determined)
                moveCompanion(to: landing.point, action: .glide, on: landing.display, priority: .autonomousExploration)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
                    self?.panelHost?.setGrappleWorldAnchor(nil)
                }
                return
            }
            // Fallback if no valid grapple anchor exists
            panelHost?.playIntent(.walk, expression: expression)
            return
        }

        if intent == .perch, let win = world.eligibleWindows.first {
            let displays = currentDisplays()
            if let landing = DesktopCompanionWorldModel.landingPoint(
                on: win, in: displays, characterSize: effectiveCharacterSize, randomRatio: 0.85) {
                world.attach(to: landing.attachment)
                windowTracker.setAttachedWindowID(win.windowID)
                moveCompanion(to: landing.point, action: .glide, on: landing.display, priority: .autonomousExploration)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.panelHost?.playClip(clipID, expression: expression ?? .focused)
                }
                return
            }
        }

        panelHost?.playClip(clipID, expression: expression)
    }

    func requestPresentationMode(_ target: CompanionPresentationMode,
                                 pendingIntent: CompanionIntent? = nil,
                                 pendingClipID: String? = nil,
                                 explicit: Bool = false,
                                 completion: ((CompanionPresentationTransitionOutcome) -> Void)? = nil) {
        let outcome = presentationController.requestMode(
            target,
            at: clock.now,
            reducedMotion: reduceMotionEnabled,
            pendingIntent: pendingIntent,
            pendingClipID: pendingClipID,
            explicit: explicit
        )
        presentationState = presentationController.state
        panelHost?.setPresentationState(
            presentationController.state,
            clipID: presentationController.currentClipID,
            frameIndex: presentationController.currentFrameIndex
        )
        if outcome.completed {
            completion?(outcome)
            return
        }
        presentationCompletion = completion
        startPresentationTimer()
    }

    private func startPresentationTimer() {
        guard presentationTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.stepPresentationTransition()
        }
        RunLoop.main.add(timer, forMode: .common)
        presentationTimer = timer
    }

    private func stepPresentationTransition() {
        guard presentationController.state.isTransitioning else {
            cancelPresentationTransition()
            return
        }
        if let outcome = presentationController.advance(dtSeconds: 1.0 / 60.0, at: clock.now), outcome.completed {
            presentationTimer?.invalidate()
            presentationTimer = nil
            presentationState = presentationController.state
            panelHost?.setPresentationState(presentationController.state, clipID: nil, frameIndex: nil)
            let cb = presentationCompletion
            presentationCompletion = nil
            cb?(outcome)
        } else {
            presentationState = presentationController.state
            panelHost?.setPresentationState(
                presentationController.state,
                clipID: presentationController.currentClipID,
                frameIndex: presentationController.currentFrameIndex
            )
        }
    }

    private func cancelPresentationTransition() {
        presentationTimer?.invalidate()
        presentationTimer = nil
        presentationCompletion = nil
    }

    private func buildCompanionContext() -> CompanionEnvironmentContext {
        CompanionEnvironmentContext(
            isEnabled: isEnabled,
            isSuspended: !activeSuspensionReasons.isEmpty,
            isScreenLocked: activeSuspensionReasons.contains(.screenLocked),
            isSystemAsleep: activeSuspensionReasons.contains(.systemSleeping),
            isFullscreenActive: hideInFullscreen && activeSuspensionReasons.contains(.fullscreenApp),
            isQuietMode: quietMode,
            isFocusMode: reduceWhileWorking,
            keepAtHome: keepAtHome,
            isPaused: isRoamingPaused,
            isReducedMotion: reduceMotionEnabled,
            pointerThreat: false,
            deliberateGrab: explicitInteractionMode,
            isHovering: false,
            cursorPosition: world.pointerPosition,
            companionPosition: panelHost?.currentVisibleCenter ?? machine.currentPosition ?? .zero,
            activeDisplayID: machine.activeDisplayID,
            hasEligibleWindows: !world.eligibleWindows.isEmpty,
            mediaKind: mediaState.kind,
            isLowBattery: false,
            isKeepAwakeActive: false,
            allowAutonomousActivities: autonomousRoaming && independentActivities,
            allowWindowExploration: investigateWindows,
            allowMediaReactions: reactToMusic || reactToVideos,
            allowSystemReactions: reactToSystem,
            allowCursorInteractions: cursorInteractions,
            explorationFrequency: explorationFrequency,
            userIdleSeconds: currentSystemIdleSeconds()
        )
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
