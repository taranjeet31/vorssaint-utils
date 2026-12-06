// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

enum CompanionThoughtKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case reminder
    case quote
    case motivation
    case cheeringUp

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .reminder: return "Reminder"
        case .quote: return "Quote"
        case .motivation: return "Motivation"
        case .cheeringUp: return "Cheering Up"
        }
    }

    var symbolName: String {
        switch self {
        case .reminder: return "checklist"
        case .quote: return "quote.bubble"
        case .motivation: return "flame"
        case .cheeringUp: return "heart"
        }
    }

    var autoDismisses: Bool {
        self != .reminder
    }
}

struct CompanionThoughtItem: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var kind: CompanionThoughtKind
    var text: String
    /// `nil` means available for any character; otherwise matches `CharacterPack.id`.
    var characterID: String?
    var isCustom: Bool
    var isCompleted: Bool
    var createdAt: Date

    init(id: UUID = UUID(),
         kind: CompanionThoughtKind,
         text: String,
         characterID: String? = nil,
         isCustom: Bool = false,
         isCompleted: Bool = false,
         createdAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.text = text
        self.characterID = characterID
        self.isCustom = isCustom
        self.isCompleted = isCompleted
        self.createdAt = createdAt
    }
}

/// Manages built-in companion-specific thoughts (quotes, motivations, cheering-up, default reminders)
/// alongside user-created custom reminders and notes, persisted in `UserDefaults`.
final class CompanionThoughtStore: ObservableObject {
    static let shared = CompanionThoughtStore()

    private static let customItemsDefaultsKey = "notchMascotCustomThoughts"
    private static let completedDefaultIDsKey = "notchMascotCompletedDefaultThoughtIDs"

    @Published private(set) var customItems: [CompanionThoughtItem] = []
    @Published private(set) var completedDefaultIDs: Set<String> = []

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    var allItems: [CompanionThoughtItem] {
        let builtIn = Self.defaultItems.map { item -> CompanionThoughtItem in
            var copy = item
            if item.kind == .reminder && completedDefaultIDs.contains(item.text) {
                copy.isCompleted = true
            }
            return copy
        }
        return customItems + builtIn
    }

    func items(for characterID: String?) -> [CompanionThoughtItem] {
        allItems.filter { item in
            item.characterID == nil || item.characterID == characterID
        }
    }

    func activeThoughts(for characterID: String?) -> [CompanionThoughtItem] {
        items(for: characterID).filter { item in
            !(item.kind == .reminder && item.isCompleted)
        }
    }

    func randomThought(for characterID: String?,
                       preferringCharacterSpecific: Bool = true) -> CompanionThoughtItem? {
        randomThought(
            for: characterID,
            allowedCategories: Set(CompanionThoughtKind.allCases),
            excludingIDs: [],
            lastShownID: nil,
            preferringCharacterSpecific: preferringCharacterSpecific
        )
    }

    func randomThought(for characterID: String?,
                       allowedCategories: Set<CompanionThoughtKind>,
                       excludingIDs: Set<UUID> = [],
                       lastShownID: UUID? = nil,
                       preferringCharacterSpecific: Bool = true) -> CompanionThoughtItem? {
        guard !allowedCategories.isEmpty else { return nil }
        var pool = activeThoughts(for: characterID).filter {
            allowedCategories.contains($0.kind) && !excludingIDs.contains($0.id)
        }
        guard !pool.isEmpty else { return nil }
        if let lastShownID, pool.count > 1 {
            pool.removeAll { $0.id == lastShownID }
        }
        if preferringCharacterSpecific, let characterID {
            let specific = pool.filter { $0.characterID == characterID || $0.isCustom }
            if !specific.isEmpty, Double.random(in: 0...1) < 0.72 {
                return specific.randomElement()
            }
        }
        return pool.randomElement()
    }

    @discardableResult
    func addCustomItem(kind: CompanionThoughtKind,
                       text: String,
                       characterID: String? = nil) -> CompanionThoughtItem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let item = CompanionThoughtItem(
            kind: kind,
            text: trimmed,
            characterID: characterID,
            isCustom: true,
            isCompleted: false
        )
        customItems.insert(item, at: 0)
        save()
        return item
    }

    func toggleReminderCompletion(id: UUID) {
        if let idx = customItems.firstIndex(where: { $0.id == id }) {
            customItems[idx].isCompleted.toggle()
            save()
            return
        }
        if let builtIn = Self.defaultItems.first(where: { $0.id == id }) {
            if completedDefaultIDs.contains(builtIn.text) {
                completedDefaultIDs.remove(builtIn.text)
            } else {
                completedDefaultIDs.insert(builtIn.text)
            }
            save()
        }
    }

    func deleteCustomItem(id: UUID) {
        customItems.removeAll { $0.id == id }
        save()
    }

    func resetCompletedDefaultReminders() {
        completedDefaultIDs.removeAll()
        save()
    }

    // MARK: - Persistence

    private func load() {
        if let data = defaults.data(forKey: Self.customItemsDefaultsKey),
           let decoded = try? JSONDecoder().decode([CompanionThoughtItem].self, from: data) {
            customItems = decoded
        }
        if let completed = defaults.stringArray(forKey: Self.completedDefaultIDsKey) {
            completedDefaultIDs = Set(completed)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(customItems) {
            defaults.set(data, forKey: Self.customItemsDefaultsKey)
        }
        defaults.set(Array(completedDefaultIDs), forKey: Self.completedDefaultIDsKey)
    }

    // MARK: - Built-In Companion-Specific & Shared Defaults

    static let defaultItems: [CompanionThoughtItem] = [
        // Shared default reminders
        CompanionThoughtItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
                             kind: .reminder, text: "Drink a glass of water"),
        CompanionThoughtItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!,
                             kind: .reminder, text: "Rest your eyes for 20 seconds"),
        CompanionThoughtItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!,
                             kind: .reminder, text: "Unclench your jaw & drop your shoulders"),

        // Baymax
        CompanionThoughtItem(id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
                             kind: .cheeringUp, text: "On a scale of 1 to 10, how would you rate your comfort today?", characterID: "baymax"),
        CompanionThoughtItem(id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!,
                             kind: .cheeringUp, text: "I am satisfied with your care. You are doing great.", characterID: "baymax"),
        CompanionThoughtItem(id: UUID(uuidString: "20000000-0000-0000-0000-000000000003")!,
                             kind: .motivation, text: "Slow, steady steps still take you forward.", characterID: "baymax"),
        CompanionThoughtItem(id: UUID(uuidString: "20000000-0000-0000-0000-000000000004")!,
                             kind: .quote, text: "It is alright to pause and recharge your battery.", characterID: "baymax"),

        // Batman
        CompanionThoughtItem(id: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!,
                             kind: .quote, text: "It's not who you are underneath, it's what you ship that defines you.", characterID: "batman"),
        CompanionThoughtItem(id: UUID(uuidString: "30000000-0000-0000-0000-000000000002")!,
                             kind: .motivation, text: "Focus on the next clean step. The rest falls into place.", characterID: "batman"),
        CompanionThoughtItem(id: UUID(uuidString: "30000000-0000-0000-0000-000000000003")!,
                             kind: .cheeringUp, text: "Even the longest night ends with a clean build.", characterID: "batman"),
        CompanionThoughtItem(id: UUID(uuidString: "30000000-0000-0000-0000-000000000004")!,
                             kind: .reminder, text: "Check your posture—stay sharp.", characterID: "batman"),

        // Claude
        CompanionThoughtItem(id: UUID(uuidString: "40000000-0000-0000-0000-000000000001")!,
                             kind: .quote, text: "One clean abstraction at a time.", characterID: "claude"),
        CompanionThoughtItem(id: UUID(uuidString: "40000000-0000-0000-0000-000000000002")!,
                             kind: .motivation, text: "Curious minds build things that last.", characterID: "claude"),
        CompanionThoughtItem(id: UUID(uuidString: "40000000-0000-0000-0000-000000000003")!,
                             kind: .cheeringUp, text: "Take a breath—every tricky bug has a simple root cause.", characterID: "claude"),

        // Vorssaint Mascot
        CompanionThoughtItem(id: UUID(uuidString: "50000000-0000-0000-0000-000000000001")!,
                             kind: .motivation, text: "Little steps still move mountains.", characterID: "vorssaint-mascot"),
        CompanionThoughtItem(id: UUID(uuidString: "50000000-0000-0000-0000-000000000002")!,
                             kind: .cheeringUp, text: "You've got this—keep the momentum going!", characterID: "vorssaint-mascot"),
        CompanionThoughtItem(id: UUID(uuidString: "50000000-0000-0000-0000-000000000003")!,
                             kind: .quote, text: "Great tools feel effortless when they stay out of your way.", characterID: "vorssaint-mascot"),
    ]
}

// MARK: - Scheduling & Content Preferences (Phase 4)

enum CompanionThoughtIntervalPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case veryFrequent
    case frequent
    case normal
    case occasional
    case rare
    case veryRare
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .veryFrequent: return "Very frequent (1m)"
        case .frequent: return "Frequent (5m)"
        case .normal: return "Normal (15m)"
        case .occasional: return "Occasional (30m)"
        case .rare: return "Rare (60m)"
        case .veryRare: return "Very rare (2h)"
        case .custom: return "Custom"
        }
    }

    var defaultSeconds: TimeInterval {
        switch self {
        case .veryFrequent: return 60
        case .frequent: return 300
        case .normal: return 900
        case .occasional: return 1800
        case .rare: return 3600
        case .veryRare: return 7200
        case .custom: return 900
        }
    }
}

enum CompanionThoughtScheduleMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case natural
    case fixed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .natural: return "Natural"
        case .fixed: return "Fixed"
        }
    }
}

struct CompanionThoughtPreferences: Codable, Equatable, Sendable {
    static let minCustomIntervalSeconds: TimeInterval = 30
    static let maxCustomIntervalSeconds: TimeInterval = 86_400

    var intervalPreset: CompanionThoughtIntervalPreset = .normal
    var customIntervalSeconds: TimeInterval = 900
    var scheduleMode: CompanionThoughtScheduleMode = .natural
    var remindersOnly: Bool = false
    var allowedCategories: Set<CompanionThoughtKind> = Set(CompanionThoughtKind.allCases)

    var effectiveAllowedCategories: Set<CompanionThoughtKind> {
        remindersOnly ? [.reminder] : allowedCategories
    }

    var baseIntervalSeconds: TimeInterval {
        if intervalPreset == .custom {
            return Self.sanitizedCustomInterval(customIntervalSeconds)
        }
        return intervalPreset.defaultSeconds
    }

    static func sanitizedCustomInterval(_ raw: TimeInterval) -> TimeInterval {
        guard raw.isFinite, raw > 0 else { return 900 }
        return max(minCustomIntervalSeconds, min(maxCustomIntervalSeconds, raw))
    }

    func nextDelaySeconds(randomUnit: () -> Double = { Double.random(in: 0...1) }) -> TimeInterval {
        let base = baseIntervalSeconds
        switch scheduleMode {
        case .fixed:
            return base
        case .natural:
            let u = max(0.0, min(1.0, randomUnit()))
            let low = max(Self.minCustomIntervalSeconds, base * 0.75)
            let high = max(low, base * 1.25)
            return low + (high - low) * u
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> CompanionThoughtPreferences {
        let preset = CompanionThoughtIntervalPreset(
            rawValue: defaults.string(forKey: DefaultsKey.notchMascotThoughtIntervalPreset) ?? ""
        ) ?? .normal
        let rawCustom = defaults.object(forKey: DefaultsKey.notchMascotThoughtCustomIntervalSeconds) as? Double ?? 900
        let custom = sanitizedCustomInterval(rawCustom)
        let mode = CompanionThoughtScheduleMode(
            rawValue: defaults.string(forKey: DefaultsKey.notchMascotThoughtScheduleMode) ?? ""
        ) ?? .natural
        let remindersOnly = defaults.bool(forKey: DefaultsKey.notchMascotThoughtRemindersOnly)
        var categories = Set(CompanionThoughtKind.allCases)
        if let rawList = defaults.stringArray(forKey: DefaultsKey.notchMascotThoughtAllowedCategories) {
            categories = Set(rawList.compactMap { CompanionThoughtKind(rawValue: $0) })
        }
        return CompanionThoughtPreferences(
            intervalPreset: preset,
            customIntervalSeconds: custom,
            scheduleMode: mode,
            remindersOnly: remindersOnly,
            allowedCategories: categories
        )
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(intervalPreset.rawValue, forKey: DefaultsKey.notchMascotThoughtIntervalPreset)
        defaults.set(Self.sanitizedCustomInterval(customIntervalSeconds), forKey: DefaultsKey.notchMascotThoughtCustomIntervalSeconds)
        defaults.set(scheduleMode.rawValue, forKey: DefaultsKey.notchMascotThoughtScheduleMode)
        defaults.set(remindersOnly, forKey: DefaultsKey.notchMascotThoughtRemindersOnly)
        defaults.set(allowedCategories.map(\.rawValue).sorted(), forKey: DefaultsKey.notchMascotThoughtAllowedCategories)
    }
}

/// Deterministic, injectable scheduler for autonomous thinking clouds.
struct CompanionThoughtScheduler: Equatable, Sendable {
    private(set) var nextThoughtAt: TimeInterval? = nil
    var lastShownThoughtID: UUID? = nil

    mutating func clearOnSuspension() {
        nextThoughtAt = nil
    }

    mutating func reschedule(at now: TimeInterval,
                             preferences: CompanionThoughtPreferences,
                             randomUnit: () -> Double = { Double.random(in: 0...1) }) {
        guard !preferences.effectiveAllowedCategories.isEmpty else {
            nextThoughtAt = nil
            return
        }
        nextThoughtAt = now + preferences.nextDelaySeconds(randomUnit: randomUnit)
    }

    mutating func evaluate(at now: TimeInterval,
                           thoughtsEnabled: Bool,
                           isQuiet: Bool,
                           isReduceWhileWorking: Bool,
                           isSuspended: Bool,
                           isPausedForGuardian: Bool,
                           isThoughtVisible: Bool,
                           preferences: CompanionThoughtPreferences,
                           randomUnit: () -> Double = { Double.random(in: 0...1) }) -> Bool {
        guard thoughtsEnabled,
              !isQuiet,
              !isReduceWhileWorking,
              !isSuspended,
              !isPausedForGuardian,
              !preferences.effectiveAllowedCategories.isEmpty else {
            return false
        }
        if isThoughtVisible {
            return false
        }
        if let deadline = nextThoughtAt {
            guard now >= deadline else { return false }
            nextThoughtAt = now + preferences.nextDelaySeconds(randomUnit: randomUnit)
            return true
        } else {
            nextThoughtAt = now + preferences.nextDelaySeconds(randomUnit: randomUnit)
            return false
        }
    }
}

// MARK: - Pinned Reminder Persistence (Phase 5)

struct PinnedCompanionThought: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let thoughtID: UUID
    var displayIdentifier: String
    var normalizedX: Double
    var normalizedY: Double
    let createdAt: Date

    init(id: UUID = UUID(),
         thoughtID: UUID,
         displayIdentifier: String,
         normalizedPosition: CGPoint,
         createdAt: Date = Date()) {
        self.id = id
        self.thoughtID = thoughtID
        self.displayIdentifier = displayIdentifier
        self.normalizedX = Self.clampNormalized(normalizedPosition.x)
        self.normalizedY = Self.clampNormalized(normalizedPosition.y)
        self.createdAt = createdAt
    }

    var normalizedPosition: CGPoint {
        get { CGPoint(x: normalizedX, y: normalizedY) }
        set {
            normalizedX = Self.clampNormalized(newValue.x)
            normalizedY = Self.clampNormalized(newValue.y)
        }
    }

    static func clampNormalized(_ value: Double) -> Double {
        guard value.isFinite else { return 0.5 }
        return max(0.05, min(0.95, value))
    }
}

final class CompanionPinnedReminderStore: ObservableObject {
    static let shared = CompanionPinnedReminderStore()

    @Published private(set) var pinnedReminders: [PinnedCompanionThought] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    @discardableResult
    func pin(item: CompanionThoughtItem,
             displayIdentifier: String,
             normalizedPosition: CGPoint) -> PinnedCompanionThought? {
        guard item.kind == .reminder, !item.isCompleted else { return nil }
        if let existing = pinnedReminders.first(where: { $0.thoughtID == item.id }) {
            return existing
        }
        let adjusted = collisionAwarePosition(
            desired: normalizedPosition,
            displayIdentifier: displayIdentifier
        )
        let record = PinnedCompanionThought(
            thoughtID: item.id,
            displayIdentifier: displayIdentifier,
            normalizedPosition: adjusted
        )
        pinnedReminders.append(record)
        save()
        return record
    }

    func updatePosition(pinID: UUID, displayIdentifier: String, normalizedPosition: CGPoint) {
        guard let idx = pinnedReminders.firstIndex(where: { $0.id == pinID }) else { return }
        pinnedReminders[idx].displayIdentifier = displayIdentifier
        pinnedReminders[idx].normalizedPosition = normalizedPosition
        save()
    }

    func unpin(pinID: UUID) {
        let before = pinnedReminders.count
        pinnedReminders.removeAll { $0.id == pinID }
        if pinnedReminders.count != before { save() }
    }

    func unpin(thoughtID: UUID) {
        let before = pinnedReminders.count
        pinnedReminders.removeAll { $0.thoughtID == thoughtID }
        if pinnedReminders.count != before { save() }
    }

    func unpinAll() {
        guard !pinnedReminders.isEmpty else { return }
        pinnedReminders.removeAll()
        save()
    }

    func isPinned(thoughtID: UUID) -> Bool {
        pinnedReminders.contains { $0.thoughtID == thoughtID }
    }

    /// Removes pins whose underlying reminder was completed or deleted.
    func reconcileWithThoughtStore(_ store: CompanionThoughtStore = .shared) {
        let allByID = Dictionary(uniqueKeysWithValues: store.allItems.map { ($0.id, $0) })
        let before = pinnedReminders.count
        pinnedReminders.removeAll { pin in
            guard let item = allByID[pin.thoughtID] else { return true }
            return item.kind != .reminder || item.isCompleted
        }
        if pinnedReminders.count != before { save() }
    }

    func eligiblePinnedReminders(for characterID: String?,
                                 in store: CompanionThoughtStore = .shared) -> [(pin: PinnedCompanionThought, item: CompanionThoughtItem)] {
        let allByID = Dictionary(uniqueKeysWithValues: store.allItems.map { ($0.id, $0) })
        return pinnedReminders.compactMap { pin in
            guard let item = allByID[pin.thoughtID],
                  item.kind == .reminder,
                  !item.isCompleted,
                  (item.characterID == nil || item.characterID == characterID) else {
                return nil
            }
            return (pin, item)
        }
    }

    private func collisionAwarePosition(desired: CGPoint, displayIdentifier: String) -> CGPoint {
        var candidate = CGPoint(
            x: PinnedCompanionThought.clampNormalized(desired.x),
            y: PinnedCompanionThought.clampNormalized(desired.y)
        )
        let existingOnDisplay = pinnedReminders.filter { $0.displayIdentifier == displayIdentifier }
        for _ in 0..<8 {
            let collides = existingOnDisplay.contains {
                abs($0.normalizedX - candidate.x) < 0.08 && abs($0.normalizedY - candidate.y) < 0.08
            }
            if !collides { break }
            candidate.y = PinnedCompanionThought.clampNormalized(candidate.y - 0.12)
            if candidate.y <= 0.12 {
                candidate.y = 0.80
                candidate.x = PinnedCompanionThought.clampNormalized(candidate.x + 0.14)
            }
        }
        return candidate
    }

    private func load() {
        if let data = defaults.data(forKey: DefaultsKey.notchMascotPinnedReminders),
           let decoded = try? JSONDecoder().decode([PinnedCompanionThought].self, from: data) {
            pinnedReminders = decoded
        }
    }

    private func save() {
        if pinnedReminders.isEmpty {
            defaults.removeObject(forKey: DefaultsKey.notchMascotPinnedReminders)
        } else if let data = try? JSONEncoder().encode(pinnedReminders) {
            defaults.set(data, forKey: DefaultsKey.notchMascotPinnedReminders)
        }
    }
}
