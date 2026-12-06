// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation

/// Shared logical companion controller. Owns the companion's state machine,
/// desktop presentation host, suspension lifecycle, and island handoff.
final class DesktopCompanionService: ObservableObject {
    static let shared = DesktopCompanionService()

    @Published private(set) var state: DesktopCompanionState = .disabled
    @Published private(set) var presentationOwner: DesktopCompanionPresentationOwner = .none
    @Published private(set) var look: NotchMascotLook = .standard
    @Published private(set) var mood: NotchMascotMood = .idle
    @Published private(set) var sizePreference: DesktopCompanionSize = .medium
    @Published private(set) var speedPreference: DesktopCompanionSpeed = .normal
    @Published private(set) var isEnabled: Bool = false

    private var machine = DesktopCompanionMachine()
    private var panelHost: DesktopCompanionPanelHost?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var activeSuspensionReasons: Set<DesktopCompanionSuspensionReason> = []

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
    }

    // MARK: - Lifecycle & Preferences

    func syncWithPreferences() {
        let enabled = Self.isDesktopCompanionEnabled()
        look = NotchMascotSupport.look()
        sizePreference = Self.desktopSize()
        speedPreference = Self.desktopSpeed()
        mood = NotchService.shared.mascotRestingMood

        if enabled != isEnabled {
            isEnabled = enabled
            if enabled {
                installObservers()
            } else {
                removeObservers()
                activeSuspensionReasons.removeAll()
            }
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
        let displays = currentDisplays()
        let homeInfo = resolveHomeInfo(in: displays)
        let targetDisplay = homeInfo?.display ?? DesktopCompanionEnvironment.resolveDisplay(
            preferredID: machine.activeDisplayID, in: displays)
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

    // MARK: - System & Island Suspension Signals

    func setSuspended(_ suspended: Bool, reason: DesktopCompanionSuspensionReason) {
        guard isEnabled else { return }
        if suspended {
            activeSuspensionReasons.insert(reason)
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
            publishState()
        }
    }

    func handleScreenParametersChanged() {
        guard isEnabled else { return }
        let result = machine.displayConfigurationChanged(
            displays: currentDisplays(), characterSize: sizePreference.points)
        applyCommandResult(result)
        publishState()
    }

    func updateMood(_ newMood: NotchMascotMood) {
        guard mood != newMood else { return }
        mood = newMood
        updatePanelAppearanceIfVisible()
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

        case .returnImmediateToHome, .hideDesktopHost:
            panelHost?.hide()
        }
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
