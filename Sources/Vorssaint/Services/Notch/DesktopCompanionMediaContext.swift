// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DesktopCompanionMediaKind: String, Equatable, CaseIterable {
    case none
    case music
    case confirmedVideo
    case podcastOrAudiobook
    case unknownMedia
    case paused
}

struct DesktopCompanionMediaInput: Equatable {
    let sourcePID: Int32?
    let bundleIdentifier: String?
    let sourceName: String?
    let isMusicApp: Bool
    let isPlaying: Bool
    let title: String?
    let artist: String?
    let album: String?
    let duration: TimeInterval
    let sampledAt: TimeInterval
}

struct DesktopCompanionMediaState: Equatable {
    let kind: DesktopCompanionMediaKind
    let sourcePID: Int32?
    let bundleIdentifier: String?
    let sourceName: String?
    let title: String?
    let artist: String?
    let isPlaying: Bool
    let updatedAt: TimeInterval
    let trackRevision: UInt64

    static let empty = DesktopCompanionMediaState(
        kind: .none, sourcePID: nil, bundleIdentifier: nil, sourceName: nil,
        title: nil, artist: nil, isPlaying: false, updatedAt: 0, trackRevision: 0
    )

    var hasActivePlayback: Bool {
        switch kind {
        case .music, .confirmedVideo, .podcastOrAudiobook, .unknownMedia:
            return isPlaying
        case .none, .paused:
            return false
        }
    }
}

/// Classifies playback readings into companion media contexts without
/// assuming every browser session is YouTube or every audio source is music.
struct DesktopCompanionMediaClassifier {
    static let videoAppBundles: Set<String> = [
        "com.apple.QuickTimePlayerX",
        "org.videolan.vlc",
        "com.colliderli.iina",
        "com.apple.TV",
        "tv.plex.player",
    ]

    static let podcastAndBookBundles: Set<String> = [
        "com.apple.podcasts",
        "com.apple.iBooksX",
        "fm.overcast.mac",
        "au.com.shiftyjelly.PocketCasts",
        "com.audible.mac",
    ]

    static let browserBundles: Set<String> = [
        "com.apple.Safari",
        "com.google.Chrome",
        "com.brave.Browser",
        "company.thebrowser.Browser",
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "com.operasoftware.Opera",
    ]

    /// Stale threshold for paused or unresponsive readings (seconds).
    var stalePauseThreshold: TimeInterval = 180

    private(set) var currentState: DesktopCompanionMediaState = .empty
    private var lastTrackKey: String?

    mutating func reset() {
        currentState = .empty
        lastTrackKey = nil
    }

    /// Updates state from a new reading (or `nil` when playback stopped).
    mutating func update(from input: DesktopCompanionMediaInput?, at now: TimeInterval) -> DesktopCompanionMediaState {
        guard let input else {
            currentState = DesktopCompanionMediaState(
                kind: .none, sourcePID: nil, bundleIdentifier: nil, sourceName: nil,
                title: nil, artist: nil, isPlaying: false, updatedAt: now,
                trackRevision: currentState.trackRevision
            )
            lastTrackKey = nil
            return currentState
        }

        // Expire stale paused readings.
        if !input.isPlaying && (now - input.sampledAt) > stalePauseThreshold {
            currentState = DesktopCompanionMediaState(
                kind: .none, sourcePID: nil, bundleIdentifier: nil, sourceName: nil,
                title: nil, artist: nil, isPlaying: false, updatedAt: now,
                trackRevision: currentState.trackRevision
            )
            lastTrackKey = nil
            return currentState
        }

        let trackKey = "\(input.sourcePID ?? 0)|\(input.bundleIdentifier ?? "")|\(input.title ?? "")|\(input.artist ?? "")"
        var revision = currentState.trackRevision
        if trackKey != lastTrackKey && input.isPlaying {
            revision &+= 1
            lastTrackKey = trackKey
        }

        let kind: DesktopCompanionMediaKind
        if !input.isPlaying {
            kind = .paused
        } else {
            kind = classifyPlaying(input)
        }

        currentState = DesktopCompanionMediaState(
            kind: kind,
            sourcePID: input.sourcePID,
            bundleIdentifier: input.bundleIdentifier,
            sourceName: input.sourceName,
            title: input.title,
            artist: input.artist,
            isPlaying: input.isPlaying,
            updatedAt: now,
            trackRevision: revision
        )
        return currentState
    }

    private func classifyPlaying(_ input: DesktopCompanionMediaInput) -> DesktopCompanionMediaKind {
        let bundle = input.bundleIdentifier ?? ""
        let lowerTitle = (input.title ?? "").lowercased()
        let lowerSource = (input.sourceName ?? "").lowercased()
        let lowerArtist = (input.artist ?? "").lowercased()

        if Self.podcastAndBookBundles.contains(bundle) {
            return .podcastOrAudiobook
        }
        if Self.videoAppBundles.contains(bundle) {
            return .confirmedVideo
        }
        if input.isMusicApp {
            return .music
        }

        // Browser playback: only classify as confirmedVideo when metadata explicitly
        // identifies a known video platform, never blindly for every browser tab.
        if Self.browserBundles.contains(bundle) {
            let videoIndicators = ["youtube", "vimeo", "netflix", "twitch", "prime video", "disney+"]
            if videoIndicators.contains(where: { lowerTitle.contains($0) || lowerSource.contains($0) || lowerArtist.contains($0) }) {
                return .confirmedVideo
            }
            return .unknownMedia
        }

        return .unknownMedia
    }
}
