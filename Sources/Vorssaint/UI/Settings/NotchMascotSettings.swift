// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The companion's own page. It lives at the top in a slice of the island,
/// bigger than life, and acts out what it does on request; below are how it
/// looks, how it behaves and whether the Command Bar comes out with it.
struct NotchMascotSettings: View {
    /// Shown as a tab of the Dynamic Island page, which keeps its own margins.
    var embedded = false
    @ObservedObject private var l10n = L10n.shared
    /// Redraws when the island or the Command Bar is installed or removed.
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var desktopCompanion = DesktopCompanionService.shared
    @ObservedObject private var thoughtStore = CompanionThoughtStore.shared
    @ObservedObject private var pinnedStore = CompanionPinnedReminderStore.shared
    @ObservedObject private var audioWearables = AudioWearableService.shared
    @AppStorage(DefaultsKey.notchEnabled) private var islandEnabled = false
    @AppStorage(DefaultsKey.notchSilhouette) private var silhouette = NotchSilhouette.capsule.rawValue
    @AppStorage(DefaultsKey.notchMascotEnabled) private var enabled = false
    @AppStorage(DefaultsKey.notchMascotVisits) private var visits = true
    @AppStorage(DefaultsKey.notchMascotReactions) private var reactions = true
    @AppStorage(DefaultsKey.notchMascotHidesWhenIdle) private var hidesWhenIdle = true
    @AppStorage(DefaultsKey.notchMascotStyle) private var style = NotchMascotStyle.minimal.rawValue
    @AppStorage(DefaultsKey.notchMascotShape) private var shape = NotchMascotShape.ball.rawValue
    @AppStorage(DefaultsKey.notchMascotPalette) private var palette = NotchMascotPalette.pearl.rawValue
    @AppStorage(DefaultsKey.notchMascotSide) private var side = NotchMascotSide.left.rawValue
    @AppStorage(DefaultsKey.notchMascotVisitFrequency) private var frequency = NotchMascotVisitFrequency.normal.rawValue
    @AppStorage(DefaultsKey.notchCommandBar) private var commandBar = true
    @AppStorage(DefaultsKey.notchCommandBarStyle) private var commandBarStyle = NotchCommandBarStyle.droplet.rawValue
    @AppStorage(DefaultsKey.notchMascotDesktopEnabled) private var desktopEnabled = false
    @AppStorage(DefaultsKey.notchMascotDesktopSize) private var desktopSize = DesktopCompanionSize.medium.rawValue
    @AppStorage(DefaultsKey.notchMascotDesktopCustomSize) private var desktopCustomSize: Double = 36.0
    @AppStorage(DefaultsKey.notchMascotDesktopSpeed) private var desktopSpeed = DesktopCompanionSpeed.normal.rawValue
    @AppStorage(DefaultsKey.notchMascotDesktopAutonomousRoaming) private var desktopAutonomous = true
    @AppStorage(DefaultsKey.notchMascotDesktopPersonality) private var desktopPersonality = DesktopCompanionPersonality.balanced.rawValue
    @AppStorage(DefaultsKey.notchMascotDesktopExplorationFrequency) private var desktopFrequency = DesktopCompanionExplorationFrequency.normal.rawValue
    @AppStorage(DefaultsKey.notchMascotDesktopDisplayMode) private var desktopDisplayMode = DesktopCompanionDisplayMode.followActive.rawValue
    @AppStorage(DefaultsKey.notchMascotDesktopInvestigateWindows) private var desktopInvestigateWindows = true
    @AppStorage(DefaultsKey.notchMascotDesktopRestOnWindowEdges) private var desktopRestOnWindowEdges = true
    @AppStorage(DefaultsKey.notchMascotDesktopAvoidPointer) private var desktopAvoidPointer = true
    @AppStorage(DefaultsKey.notchMascotDesktopReactToMusic) private var desktopReactToMusic = true
    @AppStorage(DefaultsKey.notchMascotDesktopReactToVideos) private var desktopReactToVideos = true
    @AppStorage(DefaultsKey.notchMascotDesktopShowAccessories) private var desktopShowAccessories = true
    @AppStorage(DefaultsKey.notchMascotCharacterID) private var characterID = "claude"
    @AppStorage(DefaultsKey.notchMascotPaletteID) private var characterPaletteID = "classic"
    @AppStorage(DefaultsKey.notchMascotDesktopQuietMode) private var desktopQuietMode = false
    @AppStorage(DefaultsKey.notchMascotDesktopHideInFullscreen) private var desktopHideInFullscreen = true
    @AppStorage(DefaultsKey.notchMascotDesktopReduceWhileWorking) private var desktopReduceWhileWorking = false
    @AppStorage(DefaultsKey.notchMascotDesktopKeepAtHome) private var desktopKeepAtHome = false
    @AppStorage(DefaultsKey.notchMascotDesktopCompactEnabled) private var desktopCompactEnabled = false
    @AppStorage(DefaultsKey.notchMascotDesktopThoughtsEnabled) private var desktopThoughtsEnabled = true
    @AppStorage(DefaultsKey.notchMascotThoughtIntervalPreset) private var thoughtIntervalPresetRaw = CompanionThoughtIntervalPreset.normal.rawValue
    @AppStorage(DefaultsKey.notchMascotThoughtCustomIntervalSeconds) private var thoughtCustomSeconds: Double = 900
    @AppStorage(DefaultsKey.notchMascotThoughtScheduleMode) private var thoughtScheduleModeRaw = CompanionThoughtScheduleMode.natural.rawValue
    @AppStorage(DefaultsKey.notchMascotThoughtRemindersOnly) private var thoughtRemindersOnly = false
    @AppStorage(DefaultsKey.notchMascotPinnedRemindersEnabled) private var pinnedRemindersEnabled = true
    @AppStorage(DefaultsKey.notchMascotReminderGuardianEnabled) private var reminderGuardianEnabled = true
    @AppStorage(DefaultsKey.notchMascotPauseThoughtsInGuardianMode) private var pauseThoughtsInGuardianMode = true
    @State private var homeRestingScale: Double = NotchMascotSupport.homeRestingScale()
    @State private var allowedThoughtCategories: Set<CompanionThoughtKind> = CompanionThoughtPreferences.load().allowedCategories
    @AppStorage(DefaultsKey.notchMascotDesktopReactToSystem) private var desktopReactToSystem = true
    @AppStorage(DefaultsKey.notchMascotDesktopIndependentActivities) private var desktopIndependentActivities = true
    @AppStorage(DefaultsKey.notchMascotDesktopCursorInteractions) private var desktopCursorInteractions = true
    @State private var selectedPlayAction = DesktopCompanionPlayableAction.hop
    @State private var selectedPreviewEffect = DesktopCompanionEffectKind.musicalNotes
    @State private var previewClipID = "idle"
    @State private var previewExpression = CompanionExpression.neutral
    @State private var previewFacing = CompanionFacingDirection.right
    @State private var previewDarkBackground = true
    @State private var previewStatusNote = ""
    @State private var previewPresentationState = CompanionPresentationState.body
    @State private var previewOverrideFrameIndex: Int?
    @State private var previewSize: CGFloat = 64
    @State private var previewController: CompanionPresentationController?
    @State private var previewTimer: Timer?
    @State private var previewWearableMode: PreviewWearableMode = .headphones
    @State private var previewWearablePhase: AudioWearablePhase = .wearing
    @State private var previewWearableFrame: Int = 4
    @State private var previewWearableTimer: Timer?
    @State private var previewCustomHexDraft: String = ""
    @State private var newThoughtText = ""
    @State private var newThoughtKind = CompanionThoughtKind.reminder
    @State private var newThoughtCharacterScope = "all"
    @State private var thoughtFilterKind: CompanionThoughtKind? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var text: NotchMascotStrings { FeatureStrings.notchMascot(l10n.language) }
    private var desktopText: DesktopCompanionStrings { FeatureStrings.desktopCompanion(l10n.language) }
    private var editor: NotchEditorStrings { FeatureStrings.notchEditor(l10n.language) }

    private var look: NotchMascotLook {
        NotchMascotLook(style: NotchMascotStyle(rawValue: style) ?? .minimal,
                        shape: NotchMascotShape(rawValue: shape) ?? .ball,
                        palette: NotchMascotPalette(rawValue: palette) ?? .pearl)
    }

    private var restingSide: NotchMascotSide { NotchMascotSide(rawValue: side) ?? .left }

    /// The island it lives in is installed and on.
    private var islandOn: Bool { features.isAvailable(.notch) && islandEnabled }

    /// It rests beside a camera, real or drawn, so the side it takes matters.
    /// A capsule holds it in the middle.
    private var restsBesideCamera: Bool {
        NotchSupport.hasNotchedDisplay || NotchSilhouette(rawValue: silhouette) == .notch
    }

    private var animation: Animation? { reduceMotion ? nil : .smooth(duration: 0.25) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if !islandOn { islandNote }
                NotchMascotStageCard(look: look, side: restingSide, awake: enabled, canGreet: enabled && islandOn,
                                     visits: visits, reactions: reactions, hides: hidesWhenIdle, text: text,
                                     language: l10n.language)
                appearance
                audioAccessoriesCard
                companionInteractivePreviewCard
                behavior
                desktopCompanionCard
                thoughtsAndRemindersCard
                commandBarCard
            }
            .padding(embedded ? [.bottom] : .all, 22)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text(text.title).font(.title2.bold())
                Text(text.hint).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle(text.title, isOn: $enabled).labelsHidden().toggleStyle(.switch)
                .accessibilityLabel(text.title)
        }
    }

    /// With the island off or uninstalled the companion has nowhere to live,
    /// so the page says so and offers the way to bring the island back.
    private var islandNote: some View {
        let installed = features.isAvailable(.notch)
        let notch = FeatureStrings.notch(l10n.language)
        return HStack(spacing: 12) {
            Image(systemName: AppFeature.notch.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(text.livesInIsland)
                if !installed {
                    Text(AppFeature.notch.enableReason(l10n)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            if installed {
                Button(notch.enable) {
                    islandEnabled = true
                    NotchService.shared.syncWithPreferences()
                }
            } else {
                Button(editor.openFeatures) { AppFeature.notch.showInFeatures() }
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Appearance

    private var selectedPack: CharacterPack {
        CharacterRegistry.shared.pack(id: characterID)
            ?? CharacterRegistry.shared.pack(id: CharacterRegistry.shared.defaultCharacterID)
            ?? CharacterRegistry.builtInMascotPack()
    }

    private var appearance: some View {
        SettingsCard(title: text.appearance) {
            SettingsRow(symbol: "person.crop.circle", title: "Character") {
                Picker("Character", selection: $characterID) {
                    ForEach(CharacterRegistry.shared.productionCharacters) { pack in
                        Text(pack.name).tag(pack.id)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                .onChange(of: characterID) { _, newID in
                    previewClipID = "idle"
                    previewExpression = .neutral
                    homeRestingScale = NotchMascotSupport.homeRestingScale(for: newID)
                    DesktopCompanionService.shared.syncWithPreferences()
                    NotchService.shared.syncWithPreferences()
                }
            }
            SettingsRow(symbol: "arrow.up.left.and.arrow.down.right",
                        title: "Dynamic Island resting size",
                        caption: "Adjust the size of your companion while it rests inside the Dynamic Island.") {
                HStack(spacing: 8) {
                    Slider(value: Binding(
                        get: { homeRestingScale },
                        set: { newVal in
                            let clamped = NotchMascotSupport.sanitizedHomeRestingScale(newVal)
                            homeRestingScale = clamped
                            NotchMascotSupport.setHomeRestingScale(clamped, for: characterID)
                            NotchService.shared.syncWithPreferences()
                        }
                    ), in: NotchMascotSupport.minHomeRestingScale...NotchMascotSupport.maxHomeRestingScale, step: 0.05)
                    .frame(width: 110)

                    Text("\(Int((homeRestingScale * 100).rounded()))%")
                        .font(.system(.callout, design: .monospaced))
                        .frame(width: 44, alignment: .trailing)

                    if abs(homeRestingScale - NotchMascotSupport.defaultHomeRestingScale) > 0.01 {
                        Button("Reset") {
                            homeRestingScale = NotchMascotSupport.defaultHomeRestingScale
                            NotchMascotSupport.resetHomeRestingScale(for: characterID)
                            NotchService.shared.syncWithPreferences()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            HStack(spacing: 10) {
                let islandSide = NotchMascotSupport.size(stripHeight: 34, floats: true, restingScale: homeRestingScale)
                ZStack {
                    Capsule()
                        .fill(Color.black)
                        .frame(width: 120, height: 32)
                    CompanionCharacterRepresentable(
                        pack: selectedPack,
                        size: selectedPack.usesBuiltInVectorRig == true ? islandSide : (selectedPack.isFrameBased ? islandSide * 1.35 : islandSide * 1.15),
                        paletteID: characterPaletteID,
                        clipID: "idle",
                        presentationState: .face,
                        expression: .neutral,
                        facing: .right,
                        reduceMotion: reduceMotion,
                        vectorLook: look,
                        vectorMood: .idle,
                        wearableStateOverride: effectivePreviewWearableState,
                        animateLoop: false
                    )
                    .frame(width: islandSide * 1.4, height: islandSide * 1.4)
                }
                Text("Live Dynamic Island resting preview (\(Int(islandSide)) pt)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, settingsRowTextInset)
            if let palettes = selectedPack.palettes, !palettes.isEmpty {
                SettingsRow(symbol: "swatchpalette", title: "Palette") {
                    Picker("Palette", selection: $characterPaletteID) {
                        ForEach(palettes) { variant in
                            Text(variant.name).tag(variant.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                    .onChange(of: characterPaletteID) { _, _ in
                        DesktopCompanionService.shared.syncWithPreferences()
                        NotchService.shared.syncWithPreferences()
                    }
                }
            }
            if selectedPack.usesBuiltInVectorRig == true {
                SettingsRow(symbol: "paintpalette", title: text.style) { EmptyView() }
                HStack(spacing: 10) {
                    ForEach(NotchMascotStyle.allCases) { item in
                        NotchMascotChoiceTile(title: text.style(item), selected: look.style == item) {
                            style = item.rawValue
                        } preview: {
                            NotchMascotView(look: NotchMascotLook(style: item, shape: look.shape, palette: look.palette),
                                            size: 30, idles: false)
                                .frame(width: 30, height: 30)
                                .frame(width: 64, height: 42)
                                .background(Color.black, in: Capsule())
                        }
                    }
                }
                .padding(.leading, settingsRowTextInset)
                if look.style == .minimal {
                    SettingsRow(symbol: "circle.square", title: text.shape) {
                        Text(text.shape(look.shape)).foregroundStyle(.secondary)
                    }
                    .transition(.opacity)
                    shapes
                        .transition(.opacity)
                }
                SettingsRow(symbol: "swatchpalette", title: text.color) {
                    Text(text.palette(look.palette)).foregroundStyle(.secondary)
                }
                swatches
            }
        }
        .animation(animation, value: look.style)
    }

    private var companionInteractivePreviewCard: some View {
        SettingsCard(title: "Interactive Character Preview") {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(previewDarkBackground ? Color(white: 0.10) : Color(white: 0.94))
                        .frame(height: 112)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                    CompanionCharacterRepresentable(
                        pack: selectedPack,
                        size: previewSize,
                        paletteID: characterPaletteID,
                        clipID: previewClipID,
                        presentationState: previewPresentationState,
                        overrideFrameIndex: previewOverrideFrameIndex,
                        expression: previewExpression,
                        facing: previewFacing,
                        reduceMotion: reduceMotion,
                        vectorLook: look,
                        vectorMood: .idle,
                        wearableStateOverride: effectivePreviewWearableState,
                        animateLoop: true
                    )
                    .frame(width: 110, height: 96)
                }

                HStack(spacing: 10) {
                    Toggle("Dark Background", isOn: $previewDarkBackground)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    Picker("Size", selection: $previewSize) {
                        Text("32 px").tag(CGFloat(32))
                        Text("48 px").tag(CGFloat(48))
                        Text("64 px").tag(CGFloat(64))
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 180)
                    Spacer()
                    Button(previewFacing == .right ? "Facing: Right" : "Facing: Left") {
                        previewFacing = previewFacing == .right ? .left : .right
                    }
                }

                if selectedPack.supportsMultiModePresentation {
                    HStack(spacing: 8) {
                        Button("Face") {
                            stopPreviewTransition()
                            previewPresentationState = .face
                            previewOverrideFrameIndex = nil
                            previewStatusNote = "Face-only presentation"
                        }
                        Button("Body") {
                            stopPreviewTransition()
                            previewPresentationState = .body
                            previewOverrideFrameIndex = nil
                            previewStatusNote = "Full-body presentation"
                        }
                        Button("Expand") {
                            runPreviewTransition(to: .body)
                        }
                        Button("Collapse") {
                            runPreviewTransition(to: .face)
                        }
                        Button("Reverse Mid") {
                            reversePreviewTransition()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 10) {
                    Picker("Clip", selection: $previewClipID) {
                        ForEach(selectedPack.allClipIDs, id: \.self) { clipID in
                            Text(clipID).tag(clipID)
                        }
                    }
                    .frame(maxWidth: 180)
                    Picker("Expression", selection: $previewExpression) {
                        ForEach(CompanionExpression.allCases, id: \.self) { expr in
                            Text(expr.rawValue).tag(expr)
                        }
                    }
                    .frame(maxWidth: 180)
                }

                HStack(spacing: 8) {
                    Button("Pet") {
                        previewClipID = selectedPack.resolveClip(for: .pet).id
                        previewExpression = .affectionate
                        previewStatusNote = "Simulated petting"
                    }
                    Button("Greet") {
                        previewClipID = selectedPack.resolveClip(for: .greet).id
                        previewExpression = .happy
                        previewStatusNote = "Simulated greeting"
                    }
                    Button("Music") {
                        previewClipID = selectedPack.resolveClip(for: .music).id
                        previewExpression = .happy
                        previewStatusNote = "Simulated music playback"
                    }
                    Button("Video") {
                        previewClipID = selectedPack.resolveClip(for: .watch).id
                        previewExpression = .curious
                        previewStatusNote = "Simulated video playback"
                    }
                    Button("Low Battery") {
                        previewClipID = selectedPack.resolveClip(for: .lowBattery).id
                        previewExpression = .tired
                        previewStatusNote = "Simulated low battery"
                    }
                    Button("Cursor Avoid") {
                        previewClipID = selectedPack.resolveClip(for: .yield).id
                        previewExpression = .surprised
                        previewStatusNote = "Simulated cursor avoidance (yield)"
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                HStack(spacing: 8) {
                    Picker("Wearable Preview", selection: $previewWearableMode) {
                        ForEach(PreviewWearableMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 280)
                    .onChange(of: previewWearableMode) { _, mode in
                        previewWearableTimer?.invalidate()
                        previewWearableTimer = nil
                        switch mode {
                        case .live:
                            break
                        case .none:
                            previewWearablePhase = .none
                            previewWearableFrame = 0
                        case .headphones, .wiredEarphones:
                            previewWearablePhase = .wearing
                            previewWearableFrame = 4
                        }
                    }
                    Button("Equip") {
                        let target: AudioWearableKind = previewWearableMode == .wiredEarphones ? .wiredEarphones : .headphones
                        if previewWearableMode == .none || previewWearableMode == .live {
                            previewWearableMode = .headphones
                        }
                        runPreviewWearableTransition(connect: true, kind: target)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("Remove") {
                        let target: AudioWearableKind = previewWearableMode == .wiredEarphones ? .wiredEarphones : .headphones
                        if previewWearableMode == .none || previewWearableMode == .live {
                            previewWearableMode = .headphones
                        }
                        runPreviewWearableTransition(connect: false, kind: target)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if !previewStatusNote.isEmpty {
                    Text(previewStatusNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private enum PreviewWearableMode: String, CaseIterable, Identifiable {
        case live
        case none
        case headphones
        case wiredEarphones

        var id: String { rawValue }
        var title: String {
            switch self {
            case .live: return "Live"
            case .none: return "None"
            case .headphones: return "Headphones"
            case .wiredEarphones: return "Earphones"
            }
        }
    }

    private var activeCharacterStyle: AudioAccessoryStyle {
        audioWearables.preferences.style(for: characterID)
    }

    private var activeCharacterPalette: AudioAccessoryPalette {
        AudioAccessoryPaletteResolver.resolvePalette(for: characterID, style: activeCharacterStyle)
    }

    private var effectivePreviewWearableState: AudioWearableRenderState? {
        guard previewWearableMode != .live else { return nil }
        let kind: AudioWearableKind
        switch previewWearableMode {
        case .live, .none: kind = .none
        case .headphones: kind = .headphones
        case .wiredEarphones: kind = .wiredEarphones
        }
        return AudioWearableRenderState(
            kind: kind,
            phase: kind == .none ? .none : previewWearablePhase,
            frameIndex: previewWearableFrame,
            palette: activeCharacterPalette,
            isVisuallySuppressed: false
        )
    }

    private func runPreviewWearableTransition(connect: Bool, kind: AudioWearableKind) {
        previewWearableTimer?.invalidate()
        previewWearableTimer = nil
        if reduceMotion {
            previewWearableMode = connect ? (kind == .wiredEarphones ? .wiredEarphones : .headphones) : .none
            previewWearablePhase = connect ? .wearing : .none
            previewWearableFrame = connect ? 4 : 0
            previewStatusNote = connect ? "Simulated \(kind.rawValue) equipped (Reduced Motion)" : "Simulated wearable removed"
            return
        }

        let catalog = AudioWearableAssetCatalog.shared
        let durations = connect ? catalog.connectFrameDurationsSeconds : catalog.disconnectFrameDurationsSeconds
        var step = 0
        previewWearablePhase = connect ? .connecting : .disconnecting
        previewWearableFrame = 0
        previewStatusNote = connect ? "Simulating \(kind.rawValue) equip…" : "Simulating \(kind.rawValue) removal…"

        func scheduleStep() {
            guard step < durations.count else {
                previewWearableTimer = nil
                if connect {
                    previewWearablePhase = .wearing
                    previewWearableFrame = max(0, durations.count - 1)
                    previewStatusNote = "Simulated \(kind.rawValue) equipped"
                } else {
                    previewWearableMode = .none
                    previewWearablePhase = .none
                    previewWearableFrame = 0
                    previewStatusNote = "Simulated wearable removed"
                }
                return
            }
            previewWearableFrame = step
            let delay = durations[step]
            step += 1
            previewWearableTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in
                scheduleStep()
            }
        }
        scheduleStep()
    }

    private var audioAccessoriesCard: some View {
        let prefs = audioWearables.preferences
        let style = activeCharacterStyle
        let palette = activeCharacterPalette
        let defaultHex = AudioAccessoryPaletteResolver.defaultPrimaryHex(for: characterID)

        return SettingsCard(title: "Audio accessories") {
            SettingsRow(symbol: "headphones", title: "Mirror audio accessories",
                        caption: "Automatically show headphones or earphones when an audio wearable is active.") {
                Toggle("Mirror audio accessories", isOn: Binding(
                    get: { prefs.enabled },
                    set: { enabled in
                        var next = prefs
                        next.enabled = enabled
                        audioWearables.updatePreferences(next)
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            if prefs.enabled {
                SettingsRow(symbol: "sparkles", title: "Appearance") {
                    Picker("Appearance", selection: Binding(
                        get: { prefs.appearance },
                        set: { appearance in
                            var next = prefs
                            next.appearance = appearance
                            audioWearables.updatePreferences(next)
                        }
                    )) {
                        Text("Automatic").tag(AudioAccessoryAppearance.automatic)
                        Text("Headphones").tag(AudioAccessoryAppearance.headphones)
                        Text("Wired earphones").tag(AudioAccessoryAppearance.wiredEarphones)
                        Text("Randomized").tag(AudioAccessoryAppearance.randomized)
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                if prefs.appearance == .randomized {
                    SettingsRow(symbol: "shuffle", title: "Accessory switching frequency",
                                caption: "Visual variety only — never changes your macOS audio output.") {
                        Picker("Accessory switching frequency", selection: Binding(
                            get: { prefs.switchFrequency },
                            set: { freq in
                                var next = prefs
                                next.switchFrequency = freq
                                audioWearables.updatePreferences(next)
                            }
                        )) {
                            Text("Rare (6–12m)").tag(AudioAccessorySwitchFrequency.rare)
                            Text("Normal (3–8m)").tag(AudioAccessorySwitchFrequency.normal)
                            Text("Frequent (1.5–4m)").tag(AudioAccessorySwitchFrequency.frequent)
                            Text("Custom").tag(AudioAccessorySwitchFrequency.custom)
                        }
                        .labelsHidden()
                        .frame(width: 170)
                    }
                }

                SettingsRow(symbol: "dot.radiowaves.left.and.right", title: "Mirror from",
                            caption: "Active output mirrors the selected Mac output. Connected device falls back to a paired Bluetooth headset.") {
                    Picker("Mirror from", selection: Binding(
                        get: { prefs.source },
                        set: { source in
                            var next = prefs
                            next.source = source
                            audioWearables.updatePreferences(next)
                        }
                    )) {
                        Text("Active audio output").tag(AudioAccessorySource.activeOutput)
                        Text("Connected device").tag(AudioAccessorySource.connectedDevice)
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                SettingsRow(symbol: "paintpalette", title: "Accessory color",
                            caption: "Applies to both headphones and earphones for \(selectedPack.name).") {
                    Picker("Accessory color", selection: Binding(
                        get: { style.colorMode },
                        set: { mode in
                            var nextStyle = style
                            nextStyle.colorMode = mode
                            if mode == .custom && nextStyle.customColorHex == nil {
                                nextStyle.customColorHex = defaultHex
                            }
                            previewCustomHexDraft = nextStyle.customColorHex ?? defaultHex
                            audioWearables.setStyle(nextStyle, for: characterID)
                        }
                    )) {
                        Text("Character default").tag(AudioAccessoryColorMode.characterDefault)
                        Text("Custom").tag(AudioAccessoryColorMode.custom)
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                if style.colorMode == .custom {
                    HStack(spacing: 12) {
                        ColorPicker("Custom color", selection: Binding(
                            get: { Self.swiftUIColor(fromHex: palette.primaryHex) },
                            set: { newColor in
                                if let hex = Self.hexString(from: newColor) {
                                    previewCustomHexDraft = hex
                                    audioWearables.setStyle(
                                        AudioAccessoryStyle(colorMode: .custom, customColorHex: hex),
                                        for: characterID
                                    )
                                }
                            }
                        ), supportsOpacity: false)
                        .labelsHidden()

                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Self.swiftUIColor(fromHex: palette.primaryHex))
                            .frame(width: 18, height: 18)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.25), lineWidth: 1)
                            )

                        TextField("#RRGGBB", text: Binding(
                            get: { previewCustomHexDraft.isEmpty ? palette.primaryHex : previewCustomHexDraft },
                            set: { raw in
                                previewCustomHexDraft = raw
                                if let normalized = AudioAccessoryPaletteResolver.normalizeHex(raw) {
                                    audioWearables.setStyle(
                                        AudioAccessoryStyle(colorMode: .custom, customColorHex: normalized),
                                        for: characterID
                                    )
                                }
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 96)

                        Spacer()

                        Button("Reset to character default") {
                            previewCustomHexDraft = defaultHex
                            audioWearables.resetStyle(for: characterID)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.leading, settingsRowTextInset)
                }
            }
        }
        .onChange(of: characterID) { _, newID in
            let nextStyle = audioWearables.preferences.style(for: newID)
            previewCustomHexDraft = nextStyle.customColorHex ?? AudioAccessoryPaletteResolver.defaultPrimaryHex(for: newID)
        }
    }

    private static func swiftUIColor(fromHex hex: String) -> Color {
        guard let (r, g, b) = AudioAccessoryPaletteResolver.rgbChannels(fromHex: hex) else {
            return .black
        }
        return Color(.sRGB, red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0, opacity: 1.0)
    }

    private static func hexString(from color: Color) -> String? {
        guard let cg = NSColor(color).usingColorSpace(.sRGB)?.cgColor,
              let comps = cg.components, comps.count >= 3 else {
            return nil
        }
        let r = Int((comps[0] * 255.0).rounded())
        let g = Int((comps[1] * 255.0).rounded())
        let b = Int((comps[2] * 255.0).rounded())
        return AudioAccessoryPaletteResolver.hexString(r: r, g: g, b: b)
    }

    private var shapes: some View {
        HStack(spacing: 8) {
            ForEach(NotchMascotShape.allCases) { item in
                let selected = look.shape == item
                Button { shape = item.rawValue } label: {
                    NotchMascotView(look: NotchMascotLook(style: .minimal, shape: item, palette: look.palette),
                                    size: 24, idles: false)
                        .frame(width: 24, height: 24)
                        .frame(width: 58, height: 40)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(2)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(text.shape(item))
                .accessibilityLabel(text.shape(item))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
            }
        }
        .padding(.leading, settingsRowTextInset)
    }

    private var swatches: some View {
        HStack(spacing: 8) {
            ForEach(NotchMascotPalette.allCases) { item in
                let selected = look.palette == item
                Button { palette = item.rawValue } label: {
                    Circle()
                        .fill(LinearGradient(colors: [Color(cgColor: item.light.cgColor), Color(cgColor: item.shade.cgColor)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(text.palette(item))
                .accessibilityLabel(text.palette(item))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
            }
        }
        .padding(.leading, settingsRowTextInset)
    }

    // MARK: Behavior

    private var behavior: some View {
        SettingsCard(title: text.behavior) {
            if restsBesideCamera {
                SettingsRow(symbol: "arrow.left.and.right", title: text.side) { EmptyView() }
                HStack(spacing: 10) {
                    ForEach(NotchMascotSide.allCases) { item in
                        NotchMascotChoiceTile(title: text.side(item), selected: restingSide == item) {
                            side = item.rawValue
                        } preview: {
                            NotchMascotSideSample(look: look, side: item)
                        }
                    }
                }
                .padding(.leading, settingsRowTextInset)
            }
            switchRow("eye.slash", text.hidesWhenIdle, caption: text.hidesWhenIdleHint, isOn: $hidesWhenIdle)
            switchRow("figure.walk", text.visits, caption: text.visitsHint, isOn: $visits)
            if visits {
                SettingsChoiceRow(symbol: "clock", title: text.frequency, selection: $frequency) {
                    ForEach(NotchMascotVisitFrequency.allCases) { Text(text.frequency($0)).tag($0.rawValue) }
                }
                .padding(.leading, settingsRowTextInset)
                .transition(.opacity)
            }
            switchRow("theatermasks", text.reactions, caption: text.reactionsHint, isOn: $reactions)
        }
        .animation(animation, value: visits)
    }

    // MARK: Desktop Companion

    private var desktopCompanionCard: some View {
        SettingsCard(title: desktopText.title) {
            switchRow("desktopcomputer", desktopText.enable, caption: desktopText.enableHint, isOn: $desktopEnabled)
                .onChange(of: desktopEnabled) { _, _ in
                    DesktopCompanionService.shared.syncWithPreferences()
                }
            if desktopEnabled {
                HStack(spacing: 10) {
                    Button(desktopText.exploreDesktop) {
                        desktopCompanion.exploreDesktop()
                    }
                    .disabled(!desktopCompanion.canExploreDesktop)
                    Button(desktopText.returnHome) {
                        desktopCompanion.returnHome()
                    }
                    .disabled(!desktopCompanion.canReturnHome)
                    Button(desktopCompanion.isRoamingPaused ? desktopText.resumeRoaming : desktopText.pauseRoaming) {
                        if desktopCompanion.isRoamingPaused {
                            desktopCompanion.resumeRoaming()
                        } else {
                            desktopCompanion.pauseRoaming()
                        }
                    }
                    .disabled(!desktopCompanion.isEnabled)
                }
                .padding(.leading, settingsRowTextInset)
                .transition(.opacity)

                switchRow("figure.walk.motion", desktopText.autonomousRoaming, isOn: $desktopAutonomous)
                SettingsChoiceRow(symbol: "sparkles", title: desktopText.personality,
                                  selection: $desktopPersonality) {
                    ForEach(DesktopCompanionPersonality.allCases) {
                        Text(desktopText.personality($0)).tag($0.rawValue)
                    }
                }
                SettingsChoiceRow(symbol: "clock", title: desktopText.explorationFrequency,
                                  selection: $desktopFrequency) {
                    ForEach(DesktopCompanionExplorationFrequency.allCases) {
                        Text(desktopText.frequency($0)).tag($0.rawValue)
                    }
                }
                SettingsChoiceRow(symbol: "display.2", title: desktopText.displayBehavior,
                                  selection: $desktopDisplayMode) {
                    ForEach(DesktopCompanionDisplayMode.allCases) {
                        Text(desktopText.displayMode($0)).tag($0.rawValue)
                    }
                }
                switchRow("macwindow.badge.plus", desktopText.investigateWindows, isOn: $desktopInvestigateWindows)
                switchRow("macwindow", desktopText.restOnWindowEdges, isOn: $desktopRestOnWindowEdges)
                switchRow("cursorarrow.motionlines", desktopText.avoidPointer, isOn: $desktopAvoidPointer)
                switchRow("music.note", desktopText.reactToMusic, isOn: $desktopReactToMusic)
                switchRow("play.rectangle", desktopText.reactToVideos, isOn: $desktopReactToVideos)
                switchRow("wand.and.stars", desktopText.showAccessories, isOn: $desktopShowAccessories)
                switchRow("moon.zzz", "Quiet mode", isOn: $desktopQuietMode)
                switchRow("rectangle.inset.filled", "Hide during fullscreen apps", isOn: $desktopHideInFullscreen)
                switchRow("laptopcomputer", "Reduce activity while working", isOn: $desktopReduceWhileWorking)
                switchRow("house", "Keep companion at home", isOn: $desktopKeepAtHome)
                switchRow("bell.badge", "System event reactions", isOn: $desktopReactToSystem)
                switchRow("sparkles.rectangle.stack", "Independent activities", isOn: $desktopIndependentActivities)
                switchRow("cursorarrow.rays", "Cursor gaze & petting", isOn: $desktopCursorInteractions)
                SettingsRow(symbol: "hand.draw", title: "Reposition companion") {
                    Button(desktopCompanion.explicitInteractionMode ? "Done Dragging" : "Enable Drag Mode") {
                        desktopCompanion.setExplicitInteractionMode(!desktopCompanion.explicitInteractionMode)
                    }
                    .disabled(!desktopCompanion.isEnabled)
                }

                SettingsChoiceRow(symbol: "arrow.up.left.and.arrow.down.right", title: desktopText.companionSize,
                                  selection: $desktopSize) {
                    ForEach(DesktopCompanionSize.allCases) {
                        Text(desktopText.size($0)).tag($0.rawValue)
                    }
                }
                .onChange(of: desktopSize) { _, newValue in
                    if let preset = DesktopCompanionSize(rawValue: newValue) {
                        desktopCustomSize = Double(preset.points)
                    }
                    DesktopCompanionService.shared.syncWithPreferences()
                }

                switchRow("face.smiling", "Compact desktop presentation", caption: "Allow compatible characters to return to face-only mode after resting quietly on the desktop.", isOn: $desktopCompactEnabled)
                    .onChange(of: desktopCompactEnabled) { _, _ in
                        DesktopCompanionService.shared.syncWithPreferences()
                    }

                SettingsRow(symbol: "slider.horizontal.3", title: "Fine Size (\(Int(desktopCustomSize.rounded())) pt)") {
                    HStack(spacing: 8) {
                        Button {
                            desktopCustomSize = max(20, desktopCustomSize - 4)
                            DesktopCompanionService.shared.syncWithPreferences()
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .disabled(desktopCustomSize <= 20)

                        Slider(value: $desktopCustomSize, in: 20...120, step: 2)
                            .frame(width: 120)
                            .onChange(of: desktopCustomSize) { _, _ in
                                DesktopCompanionService.shared.syncWithPreferences()
                            }

                        Button {
                            desktopCustomSize = min(120, desktopCustomSize + 4)
                            DesktopCompanionService.shared.syncWithPreferences()
                        } label: {
                            Image(systemName: "plus.circle")
                        }
                        .buttonStyle(.borderless)
                        .disabled(desktopCustomSize >= 120)
                    }
                }

                SettingsChoiceRow(symbol: "gauge.with.dots.needle.67percent", title: desktopText.movementSpeed,
                                  selection: $desktopSpeed) {
                    ForEach(DesktopCompanionSpeed.allCases) {
                        Text(desktopText.speed($0)).tag($0.rawValue)
                    }
                }
                .onChange(of: desktopSpeed) { _, _ in
                    DesktopCompanionService.shared.syncWithPreferences()
                }

                SettingsRow(symbol: "play.circle", title: desktopText.playAnimation) {
                    HStack(spacing: 8) {
                        Picker(desktopText.playAnimation, selection: $selectedPlayAction) {
                            ForEach(DesktopCompanionPlayableAction.allCases) {
                                Text(desktopText.action($0)).tag($0)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Button(desktopText.playAnimation) {
                            desktopCompanion.playAction(selectedPlayAction)
                        }
                        .disabled(!desktopCompanion.isEnabled)
                    }
                }

                SettingsRow(symbol: "sparkle.magnifyingglass", title: desktopText.previewEffects) {
                    HStack(spacing: 8) {
                        Picker(desktopText.previewEffects, selection: $selectedPreviewEffect) {
                            ForEach(DesktopCompanionEffectKind.allCases) {
                                Text(desktopText.effect($0)).tag($0)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Button(desktopText.previewEffects) {
                            desktopCompanion.previewEffect(selectedPreviewEffect)
                        }
                        .disabled(!desktopCompanion.isEnabled)
                    }
                }
            }
        }
        .animation(animation, value: desktopEnabled)
    }

    // MARK: Command Bar

    private var commandBarCard: some View {
        let available = features.isAvailable(.commandBar)
        let bar = FeatureStrings.commandBar(l10n.language)
        return SettingsCard(title: bar.pageTitle) {
            SettingsFeatureSwitchRow(symbol: "command", title: text.commandBar, caption: text.commandBarHint,
                                     isOn: $commandBar, feature: .commandBar)
            if available, commandBar {
                SettingsRow(symbol: "drop", title: text.opensAs) { EmptyView() }
                    .transition(.opacity)
                HStack(spacing: 10) {
                    ForEach(NotchCommandBarStyle.allCases) { item in
                        NotchMascotChoiceTile(title: text.commandBarStyle(item),
                                              selected: (NotchCommandBarStyle(rawValue: commandBarStyle) ?? .droplet) == item) {
                            commandBarStyle = item.rawValue
                        } preview: {
                            NotchCommandBarStyleSample(style: item, look: look)
                        }
                    }
                }
                .padding(.leading, settingsRowTextInset)
                .transition(.opacity)
            }
        }
        .animation(animation, value: available && commandBar)
    }

    private var thoughtsAndRemindersCard: some View {
        SettingsCard(title: "Reminders, Quotes & Motivation") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    switchRow("cloud.fill", "Show thinking cloud on desktop",
                              caption: "Randomly displays reminders, quotes, motivations, and cheering-up notes near your companion.",
                              isOn: $desktopThoughtsEnabled)
                        .onChange(of: desktopThoughtsEnabled) { _, _ in
                            DesktopCompanionService.shared.syncWithPreferences()
                        }
                    Button("Show Random Now") {
                        DesktopCompanionService.shared.showRandomThoughtNow()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!desktopEnabled)
                }

                SettingsRow(symbol: "clock", title: "Thinking cloud interval",
                            caption: "Choose how often your companion shares a reminder, quote or thought.") {
                    HStack(spacing: 8) {
                        Picker("Thinking cloud interval", selection: $thoughtIntervalPresetRaw) {
                            ForEach(CompanionThoughtIntervalPreset.allCases) { preset in
                                Text(preset.displayName).tag(preset.rawValue)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)
                        .onChange(of: thoughtIntervalPresetRaw) { _, _ in
                            DesktopCompanionService.shared.syncWithPreferences()
                        }

                        Picker("Schedule", selection: $thoughtScheduleModeRaw) {
                            ForEach(CompanionThoughtScheduleMode.allCases) { mode in
                                Text(mode.displayName).tag(mode.rawValue)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 95)
                        .onChange(of: thoughtScheduleModeRaw) { _, _ in
                            DesktopCompanionService.shared.syncWithPreferences()
                        }
                    }
                }

                if thoughtIntervalPresetRaw == CompanionThoughtIntervalPreset.custom.rawValue {
                    SettingsRow(symbol: "timer", title: "Custom interval (seconds)",
                                caption: "Minimum 30s, maximum 86,400s (24h).") {
                        TextField("Seconds", value: Binding(
                            get: { CompanionThoughtPreferences.sanitizedCustomInterval(thoughtCustomSeconds) },
                            set: { val in
                                thoughtCustomSeconds = CompanionThoughtPreferences.sanitizedCustomInterval(val)
                                DesktopCompanionService.shared.syncWithPreferences()
                            }
                        ), format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                    }
                }

                switchRow("checklist", "Show reminders only",
                          caption: "Exclude quotes, motivation, and cheering-up notes from autonomous clouds.",
                          isOn: $thoughtRemindersOnly)
                    .onChange(of: thoughtRemindersOnly) { _, _ in
                        DesktopCompanionService.shared.syncWithPreferences()
                    }

                if !thoughtRemindersOnly {
                    HStack(spacing: 8) {
                        Text("Allowed categories:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(CompanionThoughtKind.allCases) { kind in
                            let isAllowed = allowedThoughtCategories.contains(kind)
                            Button(kind.displayName) {
                                if isAllowed {
                                    allowedThoughtCategories.remove(kind)
                                } else {
                                    allowedThoughtCategories.insert(kind)
                                }
                                UserDefaults.standard.set(
                                    allowedThoughtCategories.map(\.rawValue).sorted(),
                                    forKey: DefaultsKey.notchMascotThoughtAllowedCategories
                                )
                                DesktopCompanionService.shared.syncWithPreferences()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .tint(isAllowed ? .accentColor : .secondary)
                        }
                    }
                    .padding(.leading, settingsRowTextInset)
                }

                switchRow("pin", "Enable pinned reminders",
                          caption: "Detach reminder clouds and place them anywhere on your desktop.",
                          isOn: $pinnedRemindersEnabled)
                    .onChange(of: pinnedRemindersEnabled) { _, _ in
                        DesktopCompanionService.shared.syncWithPreferences()
                    }

                if pinnedRemindersEnabled {
                    switchRow("shield", "Companion stays near pinned reminders",
                              caption: "Reminder Guardian Mode: your companion rests and patrols around pinned tasks.",
                              isOn: $reminderGuardianEnabled)
                        .onChange(of: reminderGuardianEnabled) { _, _ in
                            DesktopCompanionService.shared.syncWithPreferences()
                        }

                    switchRow("moon.zzz", "Pause other thoughts while reminders are pinned",
                              caption: "Keeps the desktop calm while pinned reminders are active.",
                              isOn: $pauseThoughtsInGuardianMode)
                        .onChange(of: pauseThoughtsInGuardianMode) { _, _ in
                            DesktopCompanionService.shared.syncWithPreferences()
                        }
                }

                let activePins = pinnedStore.eligiblePinnedReminders(for: selectedPack.id, in: thoughtStore)
                if !activePins.isEmpty {
                    Divider().opacity(0.4)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Pinned Reminders (\(activePins.count))")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("Unpin All") {
                                DesktopCompanionService.shared.unpinAllReminders()
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.mini)
                        }
                        ForEach(activePins, id: \.pin.id) { entry in
                            HStack(spacing: 8) {
                                Button {
                                    thoughtStore.toggleReminderCompletion(id: entry.item.id)
                                    DesktopCompanionService.shared.syncPinnedReminderPanels()
                                } label: {
                                    Image(systemName: "square")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                Text(entry.item.text)
                                    .font(.callout)
                                    .lineLimit(1)
                                Spacer()
                                Button("Locate") {
                                    DesktopCompanionService.shared.locatePinnedReminder(pinID: entry.pin.id)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(!desktopEnabled)
                                Button("Unpin") {
                                    DesktopCompanionService.shared.unpinReminder(pinID: entry.pin.id)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Add Custom Item")
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 8) {
                        Picker("Type", selection: $newThoughtKind) {
                            ForEach(CompanionThoughtKind.allCases) { kind in
                                Text(kind.displayName).tag(kind)
                            }
                        }
                        .frame(maxWidth: 140)

                        Picker("Companion", selection: $newThoughtCharacterScope) {
                            Text("All Companions").tag("all")
                            ForEach(CharacterRegistry.shared.productionCharacters) { pack in
                                Text(pack.name).tag(pack.id)
                            }
                        }
                        .frame(maxWidth: 165)

                        TextField("Write a reminder, quote, or cheering-up note…", text: $newThoughtText)
                            .textFieldStyle(.roundedBorder)

                        Button("Add") {
                            let scope: String? = newThoughtCharacterScope == "all" ? nil : newThoughtCharacterScope
                            if thoughtStore.addCustomItem(kind: newThoughtKind, text: newThoughtText, characterID: scope) != nil {
                                newThoughtText = ""
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newThoughtText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                HStack(spacing: 6) {
                    Text("Filter:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("All") { thoughtFilterKind = nil }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(thoughtFilterKind == nil ? .accentColor : .secondary)
                    ForEach(CompanionThoughtKind.allCases) { kind in
                        Button(kind.displayName) { thoughtFilterKind = kind }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .tint(thoughtFilterKind == kind ? .accentColor : .secondary)
                    }
                    Spacer()
                    if !thoughtStore.completedDefaultIDs.isEmpty {
                        Button("Reset Default Reminders") {
                            thoughtStore.resetCompletedDefaultReminders()
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.mini)
                    }
                }

                let displayed = thoughtStore.items(for: selectedPack.id).filter { item in
                    thoughtFilterKind == nil || item.kind == thoughtFilterKind
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(displayed) { item in
                        HStack(spacing: 8) {
                            if item.kind == .reminder {
                                Button {
                                    thoughtStore.toggleReminderCompletion(id: item.id)
                                } label: {
                                    Image(systemName: item.isCompleted ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(item.isCompleted ? Color.accentColor : Color.secondary)
                                }
                                .buttonStyle(.plain)
                            } else {
                                Image(systemName: item.kind.symbolName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 14)
                            }

                            Text(item.text)
                                .font(.callout)
                                .strikethrough(item.kind == .reminder && item.isCompleted, color: .secondary)
                                .foregroundStyle(item.kind == .reminder && item.isCompleted ? .secondary : .primary)
                                .lineLimit(2)

                            Spacer(minLength: 6)

                            if let charID = item.characterID,
                               let charName = CharacterRegistry.shared.pack(id: charID)?.name {
                                Text(charName)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }

                            Text(item.kind.displayName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            if item.kind == .reminder && !item.isCompleted && pinnedRemindersEnabled {
                                let isPinned = pinnedStore.isPinned(thoughtID: item.id)
                                Button {
                                    if isPinned {
                                        pinnedStore.unpin(thoughtID: item.id)
                                        DesktopCompanionService.shared.syncPinnedReminderPanels()
                                    } else {
                                        DesktopCompanionService.shared.pinReminder(item)
                                    }
                                } label: {
                                    Image(systemName: isPinned ? "pin.fill" : "pin")
                                        .font(.caption)
                                        .foregroundStyle(isPinned ? Color.accentColor : .secondary)
                                }
                                .buttonStyle(.borderless)
                                .help(isPinned ? "Unpin reminder" : "Pin reminder to desktop")
                                .disabled(!desktopEnabled)
                            }

                            Button {
                                DesktopCompanionService.shared.showRandomThoughtNow(item: item)
                            } label: {
                                Image(systemName: "bubble.left")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help("Preview in thinking cloud")
                            .disabled(!desktopEnabled)

                            if item.isCustom {
                                Button {
                                    thoughtStore.deleteCustomItem(id: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.red.opacity(0.8))
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
    }

    /// An option with its icon, a line about it and a switch, like the rest of Settings.
    private func switchRow(_ symbol: String, _ title: String, caption: String? = nil, isOn: Binding<Bool>) -> some View {
        SettingsRow(symbol: symbol, title: title, caption: caption) {
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
    }

    private func runPreviewTransition(to target: CompanionPresentationMode) {
        stopPreviewTransition()
        var ctrl = previewController ?? CompanionPresentationController(pack: selectedPack, at: CACurrentMediaTime())
        if ctrl.pack.id != selectedPack.id {
            ctrl.setPack(selectedPack, at: CACurrentMediaTime())
        }
        // If already settled at target, start from opposite mode so the preview visibly animates
        if ctrl.state.settledMode == target {
            _ = ctrl.requestMode(target == .body ? .face : .body, at: CACurrentMediaTime(), reducedMotion: true, explicit: true)
        }
        let outcome = ctrl.requestMode(target, at: CACurrentMediaTime(), reducedMotion: reduceMotion, explicit: true)
        previewController = ctrl
        previewPresentationState = ctrl.state
        if let cid = ctrl.currentClipID {
            previewClipID = cid
        }
        previewOverrideFrameIndex = ctrl.state.isTransitioning ? ctrl.currentFrameIndex : nil
        previewStatusNote = target == .body ? "Expanding face -> body" : "Collapsing body -> face"
        if outcome.completed {
            previewOverrideFrameIndex = nil
            return
        }
        startPreviewTimer()
    }

    private func reversePreviewTransition() {
        guard var ctrl = previewController, ctrl.state.isTransitioning else {
            runPreviewTransition(to: previewPresentationState == .face ? .body : .face)
            return
        }
        let opposite: CompanionPresentationMode = ctrl.state == .expanding ? .face : .body
        _ = ctrl.requestMode(opposite, at: CACurrentMediaTime(), reducedMotion: reduceMotion, explicit: true)
        previewController = ctrl
        previewPresentationState = ctrl.state
        if let cid = ctrl.currentClipID {
            previewClipID = cid
        }
        previewOverrideFrameIndex = ctrl.currentFrameIndex
        previewStatusNote = "Reversed mid-transition -> \(opposite.rawValue)"
    }

    private func startPreviewTimer() {
        previewTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { _ in
            guard var ctrl = previewController, ctrl.state.isTransitioning else {
                stopPreviewTransition()
                return
            }
            if let outcome = ctrl.advance(dtSeconds: 1.0 / 60.0, at: CACurrentMediaTime()), outcome.completed {
                previewController = ctrl
                previewPresentationState = ctrl.state
                previewOverrideFrameIndex = nil
                previewClipID = "idle"
                previewStatusNote = "Settled in \(ctrl.state.rawValue) mode"
                stopPreviewTransition()
            } else {
                previewController = ctrl
                previewPresentationState = ctrl.state
                if let cid = ctrl.currentClipID { previewClipID = cid }
                previewOverrideFrameIndex = ctrl.currentFrameIndex
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        previewTimer = timer
    }

    private func stopPreviewTransition() {
        previewTimer?.invalidate()
        previewTimer = nil
    }
}

// MARK: - Stage

/// The companion in a slice of the island as it rests there, bigger: it
/// blinks, its eyes follow the pointer, a moment's rest of the pointer on it
/// pets it, and it acts out a visit or a moment on request. Switched off,
/// it sleeps.
private struct NotchMascotStageCard: View {
    let look: NotchMascotLook
    let side: NotchMascotSide
    let awake: Bool
    /// Whether it can say hello in the island itself.
    let canGreet: Bool
    /// Turned on, each plays at once what it brings.
    let visits: Bool
    let reactions: Bool
    let hides: Bool
    let text: NotchMascotStrings
    let language: AppLanguage
    @State private var visit: NotchMascotVisit?
    @State private var reaction: NotchMascotReactionEvent?
    @State private var playing: NotchMascotMoment?
    @State private var playingWork: DispatchWorkItem?
    @State private var lookWork: DispatchWorkItem?
    /// The next moment a click on the companion acts out.
    @State private var nextMoment = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let reactions = NotchMascotMoment.allCases.filter { $0.reaction != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GeometryReader { proxy in
                NotchMascotStage(look: look, side: side, awake: awake, visit: visit, reaction: reaction,
                                 caption: playing.map { (text.moment($0, language: language), $0.symbol) },
                                 width: proxy.size.width)
                    .contentShape(Rectangle())
                    .onTapGesture { playNext() }
            }
            .frame(height: NotchMascotStage.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text.preview)
            .accessibilityHint(awake ? text.previewHint : "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { playNext() }
            HStack(alignment: .firstTextBaseline) {
                Text(text.momentsTitle).font(.headline)
                Spacer(minLength: 12)
                Button {
                    // Out of room in the island just now, it says hello here instead.
                    if !NotchService.shared.greetMascot() { play(.visit) }
                } label: {
                    Label(text.sayHi, systemImage: "hand.wave")
                }
                .controlSize(.small)
                .disabled(!canGreet)
                .help(text.sayHiHint)
            }
            FlowLayoutLite(spacing: 6) {
                ForEach(NotchMascotMoment.allCases) { moment in
                    NotchMascotMomentChip(title: text.moment(moment, language: language), symbol: moment.symbol,
                                          playing: playing == moment) { play(moment) }
                        .opacity(visit != nil && playing != moment ? 0.45 : 1)
                        .disabled(!awake)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: visit == nil)
            // Said here rather than as a tooltip, which came up over the
            // companion just as a resting pointer pets it.
            Label(text.previewHint + " " + text.petTip, systemImage: "hand.point.up.left")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                // Asleep while it is switched off, it answers none of this,
                // so the tip dims with the moments.
                .opacity(awake ? 1 : 0.45)
        }
        .padding(16)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onChange(of: awake) { _, awake in
            // A moment still playing ends; switched on, it wakes up with a
            // stretch, and off, it yawns and dozes off. Hidden a moment ago
            // to show how it hides, it is back in its place for that.
            playingWork?.cancel(); playingWork = nil
            playing = nil
            if visit?.kind == NotchMascotSupport.hideAway { visit = nil }
            react(awake ? .wakeUp : .yawn)
        }
        .onChange(of: side) { _, _ in
            // To the camera's other side: behind it, across and out, as in the island.
            guard awake, visit == nil else { return }
            startVisit(.cross, greeting: .wink)
        }
        .onChange(of: visits) { _, visits in
            // Its visits back on, it takes one right away.
            if visits { play(.visit) }
        }
        .onChange(of: reactions) { _, reactions in
            // Reacting again, it perks up.
            if reactions, awake, visit == nil { react(.perk) }
        }
        .onChange(of: hides) { _, hides in
            // Set to hide when idle, it shows how it goes into the island,
            // and a moment later comes back out, as the preview keeps it in sight.
            guard hides, awake, visit == nil else { return }
            playingWork?.cancel()
            playing = nil
            let away = NotchMascotVisit(id: UUID(), kind: NotchMascotSupport.hideAway, greeting: .idle,
                                        start: CACurrentMediaTime())
            visit = away
            let work = DispatchWorkItem {
                guard visit?.id == away.id else { return }
                startVisit(.arrive, greeting: .wink)
            }
            playingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + away.duration + 0.8, execute: work)
        }
        .onChange(of: look) { _, _ in
            // A new look, and it is glad of it, once the choosing settles.
            lookWork?.cancel()
            guard awake else { return }
            let work = DispatchWorkItem { if visit == nil { react(.celebrate) } }
            lookWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
        .onDisappear {
            playingWork?.cancel()
            lookWork?.cancel()
            // Never left hidden for the next time the page shows.
            if visit?.kind == NotchMascotSupport.hideAway { visit = nil }
        }
    }

    private func playNext() {
        guard awake, visit == nil else { return }
        let moment = Self.reactions[nextMoment % Self.reactions.count]
        nextMoment += 1
        play(moment)
    }

    private func play(_ moment: NotchMascotMoment) {
        guard awake, visit == nil else { return }
        playingWork?.cancel()
        playing = moment
        let length: TimeInterval
        if let reaction = moment.reaction {
            react(reaction)
            length = reaction.length + 0.15
        } else {
            length = startVisit(.lap, greeting: .wink)
        }
        guard let followUp = moment.followUp else {
            let work = DispatchWorkItem { playing = nil }
            playingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + length, execute: work)
            return
        }
        // The second beat, then the caption goes once it is over too.
        let work = DispatchWorkItem {
            guard playing == moment else { return }
            react(followUp)
            let done = DispatchWorkItem { playing = nil }
            playingWork = done
            DispatchQueue.main.asyncAfter(deadline: .now() + followUp.length + 0.15, execute: done)
        }
        playingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + length + 0.2, execute: work)
    }

    private func react(_ reaction: NotchMascotReaction) {
        self.reaction = NotchMascotReactionEvent(id: UUID(), reaction: reaction, start: CACurrentMediaTime())
    }

    /// Starts a stroll and clears it once it is over, returning how long it takes.
    @discardableResult
    private func startVisit(_ kind: NotchMascotVisit.Kind, greeting: NotchMascotMood) -> TimeInterval {
        let started = NotchMascotVisit(id: UUID(), kind: kind, greeting: greeting, start: CACurrentMediaTime())
        visit = started
        DispatchQueue.main.asyncAfter(deadline: .now() + started.duration) {
            if visit?.id == started.id { visit = nil }
        }
        return started.duration
    }
}

/// The slice of screen the stage draws: a menu bar with the island hanging
/// from it, the companion in its place beside the camera, or in a capsule's
/// middle, as the island on this Mac has it.
private struct NotchMascotStage: View {
    let look: NotchMascotLook
    let side: NotchMascotSide
    let awake: Bool
    let visit: NotchMascotVisit?
    let reaction: NotchMascotReactionEvent?
    /// The moment it acts out, named under the island while it plays.
    let caption: (title: String, symbol: String)?
    let width: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let height: CGFloat = 104

    var body: some View {
        let model = NotchMascotStageModel(side: side)
        let scale = model.scale(toFit: width)
        let island = CGSize(width: model.strip.width * scale, height: model.strip.height * scale)
        let bar = model.menuBarHeight * scale
        let track = model.track.scaled(by: scale)
        let dark = colorScheme == .dark
        ZStack(alignment: .top) {
            // The desktop, washed with the accent color like a wallpaper,
            // and the menu bar across it, translucent as the real one.
            LinearGradient(colors: [Color.accentColor.opacity(dark ? 0.30 : 0.20),
                                    Color.accentColor.opacity(dark ? 0.08 : 0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle()
                .fill(dark ? Color.black.opacity(0.28) : Color.white.opacity(0.55))
                .frame(height: bar)
            menuBarItems(bar: bar, island: island.width)
            model.shape(height: island.height)
                .fill(.black)
                .frame(width: island.width, height: island.height)
                .overlay(alignment: .topLeading) {
                    if model.hasCamera, let camera = track.hidden {
                        NotchMascotLens(diameter: 6 * scale)
                            .position(x: (camera.lowerBound + camera.upperBound) / 2, y: island.height / 2)
                    }
                }
                .overlay(alignment: .top) {
                    NotchMascotTrackView(look: look, track: track, rests: true, visit: visit, mood: .idle,
                                         reaction: reaction, awake: awake)
                        .frame(width: track.width, height: track.height)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    if !awake {
                        NotchMascotSleepZs(origin: CGPoint(x: track.rest, y: track.baseline - track.size * 0.05),
                                           size: track.size, toward: track.mirrored ? -1 : 1)
                            .transition(.opacity)
                    }
                }
                .clipShape(model.shape(height: island.height))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: awake)
            if let caption {
                Label(caption.title, systemImage: caption.symbol)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 10)
                    .id(caption.title)
                    .transition(.opacity.combined(with: .offset(y: 4)))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: caption?.title)
        .frame(width: width, height: Self.height, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.07)))
    }

    /// Menus on the left and status icons on the right, as far as they fit
    /// clear of the island.
    private func menuBarItems(bar: CGFloat, island: CGFloat) -> some View {
        let inset = bar * 0.42
        let room = (width - island) / 2 - inset * 2
        let menus: [CGFloat] = [0.55, 0.85, 0.7, 0.75].map { $0 * bar }
        let icon = bar * 0.3
        let gap = bar * 0.3
        let shownMenus = Self.fitting(menus, gap: gap, in: room)
        let shownIcons = Self.fitting(Array(repeating: icon, count: 4), gap: gap, in: room)
        return HStack(spacing: gap) {
            ForEach(Array(shownMenus.enumerated()), id: \.offset) { _, menu in
                Capsule().fill(.primary.opacity(0.2)).frame(width: menu, height: bar * 0.2)
            }
            Spacer(minLength: 0)
            ForEach(Array(shownIcons.enumerated()), id: \.offset) { _, size in
                Circle().fill(.primary.opacity(0.2)).frame(width: size, height: size)
            }
        }
        .padding(.horizontal, inset)
        .frame(height: bar)
        .accessibilityHidden(true)
    }

    /// The leading items that fit in `room` with `gap` between them.
    private static func fitting(_ items: [CGFloat], gap: CGFloat, in room: CGFloat) -> [CGFloat] {
        var used: CGFloat = 0
        var shown: [CGFloat] = []
        for item in items {
            let next = used + (shown.isEmpty ? 0 : gap) + item
            guard next <= room else { break }
            used = next
            shown.append(item)
        }
        return shown
    }
}

/// The island the stage draws, at its real size: the closed island at rest
/// with the companion, its wings beside the camera or a floating capsule,
/// taken from this Mac's island when it has one to go by.
struct NotchMascotStageModel {
    let strip: CGSize
    let menuBarHeight: CGFloat
    let floatingGap: CGFloat?
    let track: NotchMascotTrack
    /// A real camera sits in the middle, not a drawn cutout.
    let hasCamera: Bool

    init(side: NotchMascotSide, geometry live: NotchGeometry = NotchService.shared.geometry,
         islandRuns: Bool = NotchService.shared.running) {
        // An island that is not running has not measured its display.
        let usable = islandRuns && live.screen.width > 0 && live.stripHeight >= 16
        let geometry = usable ? live : Self.template
        floatingGap = geometry.floatingGap
        hasCamera = geometry.isNotched
        if geometry.floats {
            let size = geometry.restingSize(showsContent: false)
            strip = size
            menuBarHeight = max(geometry.menuBarHeight, size.height)
            track = NotchMascotSupport.track(stripWidth: size.width, stripHeight: geometry.stripHeight, wing: 0,
                                             cameraWidth: 0, floats: true, bodyHeight: geometry.stripBodyHeight)
        } else {
            // A crowded menu bar can leave the closed island no wings, but
            // the preview always shows where it would rest.
            let wing: CGFloat = 44
            strip = CGSize(width: geometry.cameraWidth + wing * 2, height: geometry.stripHeight)
            menuBarHeight = geometry.menuBarHeight
            track = NotchMascotSupport.track(stripWidth: strip.width, stripHeight: strip.height, wing: wing,
                                             cameraWidth: geometry.cameraWidth, floats: false,
                                             bodyHeight: geometry.stripBodyHeight, side: side)
        }
    }

    /// A MacBook's island, for a Mac whose island has not measured itself yet.
    static var template: NotchGeometry {
        NotchSupport.hasNotchedDisplay
            ? NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32, cameraWidth: 185,
                            menuBarHeight: 32)
            : NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1920, height: 1080), safeAreaTop: 0, cameraWidth: 0,
                            menuBarHeight: 24, silhouette: .capsule)
    }

    /// As large as leaves the menu bar room on both sides, at most twice its size.
    func scale(toFit width: CGFloat) -> CGFloat {
        guard strip.width > 0, strip.height > 0 else { return 1 }
        let byWidth = width * 0.66 / strip.width
        let byHeight = (NotchMascotStage.height - 36) / menuBarHeight
        return max(1, min(2, byWidth, byHeight))
    }

    func shape(height: CGFloat) -> NotchShape {
        NotchShape(attached: true, radius: NotchLayout.surfaceRadius(height: height),
                   floatingGap: floatingGap.map { $0 * height / max(1, strip.height) })
    }
}

/// Asleep, little z's drift up from its head and fade. Each one rises on
/// its own share of the same beat, so they never bunch up; with Reduce
/// Motion two of them stay still.
private struct NotchMascotSleepZs: View {
    /// Where they start, in the island's points.
    let origin: CGPoint
    let size: CGFloat
    /// Toward the camera, where the island has black to spare.
    let toward: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var settingsWindow = SettingsWindowVisibility.shared

    private static let period: TimeInterval = 2.7

    var body: some View {
        Group {
            if reduceMotion {
                ZStack(alignment: .topLeading) {
                    z(phase: 0.35)
                    z(phase: 0.7)
                }
            } else {
                // Drifting slowly, they need no more than 30 frames a second,
                // and none while Settings is closed or out of sight.
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !settingsWindow.isVisible)) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate / Self.period
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<3, id: \.self) { index in
                            z(phase: (time + Double(index) / 3).truncatingRemainder(dividingBy: 1))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One z, `phase` of the way through its rise.
    private func z(phase: Double) -> some View {
        let share = CGFloat(phase)
        return Text(verbatim: "z")
            .font(.system(size: size * 0.42, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .scaleEffect(0.5 + 0.6 * share)
            .opacity(0.8 * sin(Double.pi * phase))
            .position(x: origin.x + toward * size * (0.6 + 0.9 * share),
                      y: origin.y - size * 0.62 * share)
    }
}

/// The camera's lens, faint in the black, so the island reads as the one
/// around the camera.
private struct NotchMascotLens: View {
    let diameter: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.085))
            Circle().fill(Color(red: 0.10, green: 0.11, blue: 0.19)).padding(diameter * 0.26)
            Circle().fill(Color.white.opacity(0.18)).frame(width: diameter * 0.14, height: diameter * 0.14)
                .offset(x: -diameter * 0.1, y: -diameter * 0.1)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

/// One moment the stage can act out, named as the island names it.
private struct NotchMascotMomentChip: View {
    let title: String
    let symbol: String
    let playing: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .foregroundStyle(playing ? Color.accentColor : .primary)
                .background(Capsule().fill(playing ? Color.accentColor.opacity(0.16)
                                           : Color.primary.opacity(hovering && isEnabled ? 0.11 : 0.06)))
                .overlay(Capsule().strokeBorder(playing ? Color.accentColor.opacity(0.5) : .clear, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: playing)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
        .accessibilityAddTraits(playing ? .isSelected : [])
    }
}

// MARK: - Tiles

/// A choice drawn as what it gives, with its name under it, like the size
/// and shape choices on the Dynamic Island page.
private struct NotchMascotChoiceTile<Preview: View>: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let preview: () -> Preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                preview()
                Text(title).font(.system(size: 11, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 68)
            .padding(8)
            .foregroundStyle(selected ? Color.accentColor : .primary)
            .background(selected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.7) : .clear, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        // The button keeps its own element, so VoiceOver can press it.
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
    }
}

/// Black reads as the island's own color on a light page, and needs a faint
/// edge to stand off a dark one.
private extension Shape {
    func islandSample() -> some View {
        fill(.black).overlay(stroke(Color.primary.opacity(0.14), lineWidth: 0.5))
    }
}

/// A small island with the companion resting on one side of the camera.
private struct NotchMascotSideSample: View {
    let look: NotchMascotLook
    let side: NotchMascotSide

    var body: some View {
        let size = CGSize(width: 92, height: 20)
        let wing: CGFloat = 22
        NotchShape(attached: true, radius: NotchLayout.surfaceRadius(height: size.height))
            .islandSample()
            .frame(width: size.width, height: size.height)
            .overlay(alignment: side == .left ? .leading : .trailing) {
                NotchMascotView(look: look, size: 13, idles: false)
                    .frame(width: 13, height: 13)
                    .frame(width: wing, height: size.height)
                    .padding(side == .left ? .leading : .trailing, 4)
            }
            .frame(height: 30)
            .accessibilityHidden(true)
    }
}

/// How the Command Bar comes out: a drop falling from the island into a
/// bar below it, or the bar inside the opened island.
private struct NotchCommandBarStyleSample: View {
    let style: NotchCommandBarStyle
    let look: NotchMascotLook

    var body: some View {
        Group {
            switch style {
            case .droplet:
                VStack(spacing: 2) {
                    NotchShape(attached: true, radius: NotchLayout.surfaceRadius(height: 9))
                        .islandSample()
                        .frame(width: 46, height: 9)
                    Circle().islandSample().frame(width: 5, height: 5)
                    bar(width: 84, height: 18)
                }
            case .island:
                NotchShape(attached: true, radius: NotchLayout.surfaceRadius(height: 32))
                    .islandSample()
                    .frame(width: 92, height: 34)
                    .overlay(alignment: .bottom) {
                        field.padding(.bottom, 6)
                    }
            }
        }
        .frame(height: 38, alignment: .top)
        .accessibilityHidden(true)
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: height / 2, style: .continuous)
            .islandSample()
            .frame(width: width, height: height)
            .overlay { field }
    }

    /// The bar's field with the companion as its face.
    private var field: some View {
        HStack(spacing: 4) {
            NotchMascotView(look: look, size: 10, idles: false).frame(width: 10, height: 10)
            Capsule().fill(.white.opacity(0.28)).frame(width: 38, height: 3)
        }
        .frame(width: 68, alignment: .leading)
    }
}
