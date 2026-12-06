// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation

/// Pure, deterministic state machine for audio wearable equip/remove transitions,
/// route coalescing, mid-transition reversals, and per-character palette updates.
final class AudioWearableController {
    private(set) var preferences: AudioAccessoryPreferences
    private(set) var characterID: String
    private(set) var characterSupportsAccessories: Bool
    private(set) var reduceMotion: Bool
    private(set) var snapshot: AudioRouteSnapshot = .empty

    private(set) var desiredKind: AudioWearableKind = .none
    private(set) var queuedKind: AudioWearableKind? = nil
    private(set) var renderState: AudioWearableRenderState
    private(set) var isSwitchEligible: Bool = true
    private(set) var pendingDeferredSwitch: Bool = false
    private(set) var randomizedChoice: AudioWearableKind? = nil

    var coalesceDelay: TimeInterval = 0.30
    var connectFrameDurations: [TimeInterval] = [0.090, 0.085, 0.085, 0.090, 0.150]
    var disconnectFrameDurations: [TimeInterval] = [0.100, 0.090, 0.085, 0.085, 0.090]

    var onRenderStateChanged: ((AudioWearableRenderState) -> Void)?

    private var transitionGeneration: UInt64 = 0
    private var coalesceGeneration: UInt64 = 0
    private var switchGeneration: UInt64 = 0
    private var hasInitialized = false
    private let scheduleWork: (TimeInterval, @escaping () -> Void) -> Void
    private let nextRandomUnit: () -> Double

    init(characterID: String = "claude",
         characterSupportsAccessories: Bool = true,
         preferences: AudioAccessoryPreferences = AudioAccessoryPreferences(),
         reduceMotion: Bool = false,
         nextRandomUnit: @escaping () -> Double = { Double.random(in: 0...1) },
         scheduleWork: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, block in
             DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: block)
         }) {
        self.characterID = characterID
        self.characterSupportsAccessories = characterSupportsAccessories
        self.preferences = preferences
        self.reduceMotion = reduceMotion
        self.nextRandomUnit = nextRandomUnit
        self.scheduleWork = scheduleWork
        let palette = AudioAccessoryPaletteResolver.resolvePalette(
            for: characterID,
            style: preferences.style(for: characterID)
        )
        self.renderState = AudioWearableRenderState(
            kind: .none,
            phase: .none,
            frameIndex: 0,
            palette: palette,
            isVisuallySuppressed: false
        )
    }

    /// Reconciles the initial route snapshot directly into the stable wearing state
    /// (without playing a put-on animation for already-connected devices).
    func initialize(snapshot: AudioRouteSnapshot) {
        self.snapshot = snapshot
        hasInitialized = true
        coalesceGeneration &+= 1
        transitionGeneration &+= 1
        queuedKind = nil

        let resolved = AudioWearableResolver.resolveDesiredKind(
            snapshot: snapshot,
            preferences: preferences,
            characterSupportsAccessories: characterSupportsAccessories,
            randomizedChoice: randomizedChoice
        )
        desiredKind = resolved
        if resolved == .none {
            randomizedChoice = nil
            pendingDeferredSwitch = false
            switchGeneration &+= 1
            updateRenderState(kind: .none, phase: .none, frameIndex: 0)
        } else {
            if preferences.appearance == .randomized && randomizedChoice == nil {
                randomizedChoice = resolved
            }
            updateRenderState(kind: resolved, phase: .wearing, frameIndex: max(0, connectFrameDurations.count - 1))
            scheduleNextRandomSwitchIfNeeded()
        }
    }

    func receiveRouteSnapshot(_ newSnapshot: AudioRouteSnapshot) {
        guard hasInitialized else {
            initialize(snapshot: newSnapshot)
            return
        }
        guard newSnapshot != snapshot else { return }
        snapshot = newSnapshot
        scheduleCoalescedReconcile()
    }

    func updatePreferences(_ newPreferences: AudioAccessoryPreferences) {
        let oldPreferences = preferences
        preferences = newPreferences

        // Update palette immediately without touching transition phase/frameIndex.
        let newPalette = AudioAccessoryPaletteResolver.resolvePalette(
            for: characterID,
            style: newPreferences.style(for: characterID)
        )
        if renderState.palette != newPalette {
            renderState.palette = newPalette
            onRenderStateChanged?(renderState)
        }

        if !newPreferences.enabled {
            coalesceGeneration &+= 1
            transitionGeneration &+= 1
            switchGeneration &+= 1
            pendingDeferredSwitch = false
            randomizedChoice = nil
            queuedKind = nil
            desiredKind = .none
            if renderState.phase != .none {
                updateRenderState(kind: .none, phase: .none, frameIndex: 0)
            }
            return
        }

        let routingChanged = oldPreferences.enabled != newPreferences.enabled
            || oldPreferences.appearance != newPreferences.appearance
            || oldPreferences.source != newPreferences.source
        let frequencyChanged = oldPreferences.switchFrequency != newPreferences.switchFrequency
            || oldPreferences.customSwitchMinSeconds != newPreferences.customSwitchMinSeconds
            || oldPreferences.customSwitchMaxSeconds != newPreferences.customSwitchMaxSeconds

        if newPreferences.appearance != .randomized {
            switchGeneration &+= 1
            pendingDeferredSwitch = false
            randomizedChoice = nil
        }

        if routingChanged {
            reconcileImmediately()
            if newPreferences.appearance == .randomized {
                scheduleNextRandomSwitchIfNeeded()
            }
        } else if frequencyChanged && newPreferences.appearance == .randomized {
            scheduleNextRandomSwitchIfNeeded()
        }
    }

    func updateCharacter(id: String, supportsAccessories: Bool) {
        let changed = (id != characterID) || (supportsAccessories != characterSupportsAccessories)
        characterID = id
        characterSupportsAccessories = supportsAccessories
        guard changed else { return }

        let newPalette = AudioAccessoryPaletteResolver.resolvePalette(
            for: id,
            style: preferences.style(for: id)
        )
        renderState.palette = newPalette
        if !supportsAccessories {
            transitionGeneration &+= 1
            queuedKind = nil
            desiredKind = .none
            updateRenderState(kind: .none, phase: .none, frameIndex: 0)
        } else {
            let resolved = AudioWearableResolver.resolveDesiredKind(
                snapshot: snapshot,
                preferences: preferences,
                characterSupportsAccessories: supportsAccessories
            )
            desiredKind = resolved
            if resolved == .none {
                updateRenderState(kind: .none, phase: .none, frameIndex: 0)
            } else {
                // Keep equipped state across character switches without replaying put-on.
                transitionGeneration &+= 1
                queuedKind = nil
                updateRenderState(kind: resolved, phase: .wearing, frameIndex: max(0, connectFrameDurations.count - 1))
            }
        }
    }

    func updateReduceMotion(_ reduced: Bool) {
        reduceMotion = reduced
        if reduced && renderState.isTransitioning {
            transitionGeneration &+= 1
            let target = queuedKind ?? desiredKind
            queuedKind = nil
            if target == .none {
                updateRenderState(kind: .none, phase: .none, frameIndex: 0)
            } else {
                updateRenderState(kind: target, phase: .wearing, frameIndex: max(0, connectFrameDurations.count - 1))
            }
        }
    }

    func setVisuallySuppressed(_ suppressed: Bool) {
        guard renderState.isVisuallySuppressed != suppressed else { return }
        renderState.isVisuallySuppressed = suppressed
        onRenderStateChanged?(renderState)
    }

    func setSwitchEligible(_ eligible: Bool) {
        guard isSwitchEligible != eligible else { return }
        isSwitchEligible = eligible
        if eligible && pendingDeferredSwitch {
            pendingDeferredSwitch = false
            performRandomSwitchIfEligible()
        }
    }

    /// Triggers an immediate reconciliation without waiting for the coalesce window
    /// (used for wake, unlock, preference toggles, or manual refresh).
    func reconcileImmediately() {
        coalesceGeneration &+= 1
        let resolved = AudioWearableResolver.resolveDesiredKind(
            snapshot: snapshot,
            preferences: preferences,
            characterSupportsAccessories: characterSupportsAccessories,
            randomizedChoice: randomizedChoice
        )
        if resolved == .none {
            switchGeneration &+= 1
            pendingDeferredSwitch = false
            randomizedChoice = nil
        } else if preferences.appearance == .randomized && randomizedChoice == nil {
            randomizedChoice = resolved
        }
        applyTargetKind(resolved)
        if resolved != .none && preferences.appearance == .randomized {
            scheduleNextRandomSwitchIfNeeded()
        }
    }

    private func scheduleNextRandomSwitchIfNeeded() {
        guard preferences.enabled,
              preferences.appearance == .randomized,
              characterSupportsAccessories else {
            switchGeneration &+= 1
            return
        }
        let physicalCheck = AudioWearableResolver.resolveDesiredKind(
            snapshot: snapshot,
            preferences: preferences,
            characterSupportsAccessories: characterSupportsAccessories,
            randomizedChoice: randomizedChoice
        )
        guard physicalCheck != .none else {
            switchGeneration &+= 1
            return
        }
        switchGeneration &+= 1
        let token = switchGeneration
        let range = preferences.switchFrequency.intervalRangeSeconds(
            customMin: preferences.customSwitchMinSeconds,
            customMax: preferences.customSwitchMaxSeconds
        )
        let u = max(0.0, min(1.0, nextRandomUnit()))
        let delay = range.lowerBound + (range.upperBound - range.lowerBound) * u
        scheduleWork(delay) { [weak self] in
            guard let self, self.switchGeneration == token else { return }
            self.performRandomSwitchIfEligible()
        }
    }

    private func performRandomSwitchIfEligible() {
        guard preferences.enabled,
              preferences.appearance == .randomized,
              characterSupportsAccessories else {
            return
        }
        let physicalCheck = AudioWearableResolver.resolveDesiredKind(
            snapshot: snapshot,
            preferences: preferences,
            characterSupportsAccessories: characterSupportsAccessories,
            randomizedChoice: randomizedChoice
        )
        guard physicalCheck != .none else { return }

        guard isSwitchEligible else {
            pendingDeferredSwitch = true
            return
        }

        let current = randomizedChoice ?? renderState.kind
        let next: AudioWearableKind = (current == .headphones) ? .wiredEarphones : .headphones
        randomizedChoice = next
        applyTargetKind(next)
        scheduleNextRandomSwitchIfNeeded()
    }

    // MARK: - Private Transition Engine

    private func scheduleCoalescedReconcile() {
        coalesceGeneration &+= 1
        let token = coalesceGeneration
        if coalesceDelay <= 0 {
            reconcileImmediately()
            return
        }
        scheduleWork(coalesceDelay) { [weak self] in
            guard let self, self.coalesceGeneration == token else { return }
            self.reconcileImmediately()
        }
    }

    private func applyTargetKind(_ target: AudioWearableKind) {
        desiredKind = target

        // Deduplicate: already wearing or connecting to the exact same kind.
        if renderState.kind == target {
            if target == .none && renderState.phase == .none { return }
            if target != .none && (renderState.phase == .wearing || renderState.phase == .connecting) {
                queuedKind = nil
                return
            }
        }

        if reduceMotion {
            transitionGeneration &+= 1
            queuedKind = nil
            if target == .none {
                updateRenderState(kind: .none, phase: .none, frameIndex: 0)
            } else {
                updateRenderState(kind: target, phase: .wearing, frameIndex: max(0, connectFrameDurations.count - 1))
            }
            return
        }

        switch (renderState.phase, target) {
        case (.none, .none):
            return

        case (.none, let newKind):
            startConnect(kind: newKind, startingFrame: 0)

        case (.wearing, .none):
            startDisconnect(kind: renderState.kind, startingFrame: 0, nextKind: nil)

        case (.wearing, let newKind) where newKind != renderState.kind:
            // Controlled replacement: disconnect current, then connect new.
            startDisconnect(kind: renderState.kind, startingFrame: 0, nextKind: newKind)

        case (.wearing, _):
            return

        case (.connecting, .none):
            // Reverse from current connect progress into disconnect.
            let total = max(1, disconnectFrameDurations.count)
            let reversedFrame = max(0, min(total - 1, (total - 1) - renderState.frameIndex))
            startDisconnect(kind: renderState.kind, startingFrame: reversedFrame, nextKind: nil)

        case (.connecting, let newKind) where newKind != renderState.kind:
            let total = max(1, disconnectFrameDurations.count)
            let reversedFrame = max(0, min(total - 1, (total - 1) - renderState.frameIndex))
            startDisconnect(kind: renderState.kind, startingFrame: reversedFrame, nextKind: newKind)

        case (.connecting, _):
            return

        case (.disconnecting, .none):
            queuedKind = nil

        case (.disconnecting, let newKind) where newKind == renderState.kind:
            // Reverse from current disconnect progress back into connecting.
            let total = max(1, connectFrameDurations.count)
            let reversedFrame = max(0, min(total - 1, (total - 1) - renderState.frameIndex))
            queuedKind = nil
            startConnect(kind: newKind, startingFrame: reversedFrame)

        case (.disconnecting, let newKind):
            // Finish disconnecting the old kind, then connect the new kind.
            queuedKind = newKind
        }
    }

    private func startConnect(kind: AudioWearableKind, startingFrame: Int) {
        guard kind != .none else { return }
        transitionGeneration &+= 1
        let token = transitionGeneration
        queuedKind = nil
        let clampedStart = max(0, min(connectFrameDurations.count - 1, startingFrame))
        advanceConnect(kind: kind, frameIndex: clampedStart, token: token)
    }

    private func advanceConnect(kind: AudioWearableKind, frameIndex: Int, token: UInt64) {
        guard transitionGeneration == token else { return }
        if frameIndex >= connectFrameDurations.count {
            updateRenderState(kind: kind, phase: .wearing, frameIndex: max(0, connectFrameDurations.count - 1))
            return
        }
        updateRenderState(kind: kind, phase: .connecting, frameIndex: frameIndex)
        let duration = connectFrameDurations[frameIndex]
        scheduleWork(duration) { [weak self] in
            self?.advanceConnect(kind: kind, frameIndex: frameIndex + 1, token: token)
        }
    }

    private func startDisconnect(kind: AudioWearableKind, startingFrame: Int, nextKind: AudioWearableKind?) {
        guard kind != .none else {
            if let nextKind, nextKind != .none {
                startConnect(kind: nextKind, startingFrame: 0)
            } else {
                updateRenderState(kind: .none, phase: .none, frameIndex: 0)
            }
            return
        }
        transitionGeneration &+= 1
        let token = transitionGeneration
        queuedKind = nextKind
        let clampedStart = max(0, min(disconnectFrameDurations.count - 1, startingFrame))
        advanceDisconnect(kind: kind, frameIndex: clampedStart, token: token)
    }

    private func advanceDisconnect(kind: AudioWearableKind, frameIndex: Int, token: UInt64) {
        guard transitionGeneration == token else { return }
        if frameIndex >= disconnectFrameDurations.count {
            let next = queuedKind
            queuedKind = nil
            if let next, next != .none {
                startConnect(kind: next, startingFrame: 0)
            } else {
                updateRenderState(kind: .none, phase: .none, frameIndex: 0)
            }
            return
        }
        updateRenderState(kind: kind, phase: .disconnecting, frameIndex: frameIndex)
        let duration = disconnectFrameDurations[frameIndex]
        scheduleWork(duration) { [weak self] in
            self?.advanceDisconnect(kind: kind, frameIndex: frameIndex + 1, token: token)
        }
    }

    private func updateRenderState(kind: AudioWearableKind, phase: AudioWearablePhase, frameIndex: Int) {
        let next = AudioWearableRenderState(
            kind: kind,
            phase: phase,
            frameIndex: frameIndex,
            palette: renderState.palette,
            isVisuallySuppressed: renderState.isVisuallySuppressed
        )
        if next != renderState {
            renderState = next
            onRenderStateChanged?(next)
        }
    }
}

// MARK: - Shared App Service

/// Shared observable service owning the single `CoreAudioRouteObserver` and
/// `AudioWearableController` across Dynamic Island, Desktop Companion, and Settings.
final class AudioWearableService: ObservableObject {
    static let shared = AudioWearableService()

    @Published private(set) var renderState: AudioWearableRenderState = .empty
    @Published private(set) var preferences: AudioAccessoryPreferences
    @Published private(set) var activeSnapshot: AudioRouteSnapshot = .empty

    private let observer: AudioRouteObserving
    private let controller: AudioWearableController
    private var isStarted = false

    init(observer: AudioRouteObserving = CoreAudioRouteObserver(),
         defaults: UserDefaults = .standard) {
        let prefs = AudioAccessoryPreferences.load(from: defaults)
        let charID = defaults.string(forKey: DefaultsKey.notchMascotCharacterID)
            ?? CharacterRegistry.shared.defaultCharacterID
        let supportsAccessories = CharacterRegistry.shared.pack(id: charID)?.capabilities.supportsAccessories ?? true

        self.observer = observer
        self.preferences = prefs
        self.controller = AudioWearableController(
            characterID: charID,
            characterSupportsAccessories: supportsAccessories,
            preferences: prefs,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
        let catalog = AudioWearableAssetCatalog.shared
        self.controller.connectFrameDurations = catalog.connectFrameDurationsSeconds
        self.controller.disconnectFrameDurations = catalog.disconnectFrameDurationsSeconds
        self.renderState = controller.renderState

        self.controller.onRenderStateChanged = { [weak self] state in
            self?.renderState = state
        }
    }

    func startIfNeeded() {
        guard !isStarted else { return }
        isStarted = true
        observer.start { [weak self] snapshot in
            guard let self else { return }
            self.activeSnapshot = snapshot
            self.controller.receiveRouteSnapshot(snapshot)
        }
        activeSnapshot = observer.currentSnapshot
        controller.initialize(snapshot: observer.currentSnapshot)
        renderState = controller.renderState
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        observer.stop()
    }

    func reconcileAfterWakeOrUnlock() {
        guard isStarted else { return }
        controller.updateReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        observer.refreshNow()
        controller.reconcileImmediately()
    }

    func syncFromPreferences(defaults: UserDefaults = .standard) {
        let prefs = AudioAccessoryPreferences.load(from: defaults)
        preferences = prefs
        let charID = defaults.string(forKey: DefaultsKey.notchMascotCharacterID)
            ?? CharacterRegistry.shared.defaultCharacterID
        let supports = CharacterRegistry.shared.pack(id: charID)?.capabilities.supportsAccessories ?? true
        controller.updateReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        controller.updateCharacter(id: charID, supportsAccessories: supports)
        controller.updatePreferences(prefs)
    }

    func updatePreferences(_ newPreferences: AudioAccessoryPreferences, defaults: UserDefaults = .standard) {
        newPreferences.save(to: defaults)
        preferences = newPreferences
        controller.updatePreferences(newPreferences)
    }

    func setStyle(_ style: AudioAccessoryStyle, for characterID: String, defaults: UserDefaults = .standard) {
        var next = preferences
        next.setStyle(style, for: characterID)
        updatePreferences(next, defaults: defaults)
    }

    func resetStyle(for characterID: String, defaults: UserDefaults = .standard) {
        var next = preferences
        next.resetStyle(for: characterID)
        updatePreferences(next, defaults: defaults)
    }

    func setSwitchEligible(_ eligible: Bool) {
        controller.setSwitchEligible(eligible)
    }
}
