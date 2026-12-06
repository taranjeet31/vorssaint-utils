// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Loads the bundled `AudioWearables/manifest.json` contract and resolves
/// relative SVG asset paths for overlays, connect/disconnect frames, and
/// frame-based activity clips.
final class AudioWearableAssetCatalog: @unchecked Sendable {
    static let shared = AudioWearableAssetCatalog()

    struct WearableSlotAssets: Codable, Equatable, Sendable {
        let wearing: String
        let rear: String
        let front: String
        let connectFrames: [String]
        let disconnectFrames: [String]
    }

    struct ActivityClipAssets: Codable, Equatable, Sendable {
        let frames: [String]
        let durationsMs: [Int]
        let hiddenAccessoryFrames: [Int]
        let loop: Bool
    }

    struct CharacterEntry: Codable, Equatable, Sendable {
        let single: [String: WearableSlotAssets]?
        let face: [String: WearableSlotAssets]?
        let body: [String: WearableSlotAssets]?
        let clips: [String: [String: ActivityClipAssets]]?
    }

    struct Manifest: Codable, Equatable, Sendable {
        let schemaVersion: Int
        let characters: [String: CharacterEntry]
        let connectFrameDurationsMs: [Int]
        let disconnectFrameDurationsMs: [Int]
    }

    let rootURL: URL?
    let manifest: Manifest?

    var connectFrameDurationsSeconds: [TimeInterval] {
        let ms = manifest?.connectFrameDurationsMs ?? [90, 85, 85, 90, 150]
        return ms.map { TimeInterval($0) / 1000.0 }
    }

    var disconnectFrameDurationsSeconds: [TimeInterval] {
        let ms = manifest?.disconnectFrameDurationsMs ?? [100, 90, 85, 85, 90]
        return ms.map { TimeInterval($0) / 1000.0 }
    }

    init(rootURL: URL? = AudioWearableAssetCatalog.discoverRootURL()) {
        self.rootURL = rootURL
        if let rootURL {
            let manifestURL = rootURL.appendingPathComponent("manifest.json")
            if let data = try? Data(contentsOf: manifestURL),
               let decoded = try? JSONDecoder().decode(Manifest.self, from: data) {
                self.manifest = decoded
            } else {
                self.manifest = nil
            }
        } else {
            self.manifest = nil
        }
    }

    static func discoverRootURL() -> URL? {
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent("AudioWearables", isDirectory: true),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/AudioWearables", isDirectory: true),
        ]
        for candidate in candidates.compactMap({ $0 }) {
            let manifest = candidate.appendingPathComponent("manifest.json")
            if FileManager.default.fileExists(atPath: manifest.path) {
                return candidate
            }
        }
        return nil
    }

    func resolveURL(relativePath: String) -> URL? {
        guard let rootURL, !relativePath.isEmpty else { return nil }
        return rootURL.appendingPathComponent(relativePath)
    }

    func slotAssets(characterID: String,
                    form: String,
                    kind: AudioWearableKind) -> WearableSlotAssets? {
        guard kind != .none, let entry = manifest?.characters[characterID] else { return nil }
        let formMap: [String: WearableSlotAssets]?
        switch form {
        case "face": formMap = entry.face ?? entry.single
        case "body": formMap = entry.body ?? entry.single
        default: formMap = entry.single ?? entry.body ?? entry.face
        }
        return formMap?[kind.rawValue]
    }

    func activityClip(characterID: String,
                      clipID: String,
                      kind: AudioWearableKind) -> ActivityClipAssets? {
        guard kind != .none,
              let clips = manifest?.characters[characterID]?.clips,
              let byKind = clips[clipID] else { return nil }
        return byKind[kind.rawValue]
    }

    /// Resolves the relative SVG path for a frame-based character (`baymax` / `batman`)
    /// given presentation state, clip, frame index, and current wearable phase.
    func frameAssetPath(characterID: String,
                        presentationState: CompanionPresentationState,
                        clipID: String,
                        frameIndex: Int,
                        wearable: AudioWearableRenderState) -> (path: String, isHiddenAccessoryFrame: Bool)? {
        let kind = wearable.effectiveVisibleKind
        guard kind != .none else { return nil }

        switch presentationState {
        case .face:
            guard let slot = slotAssets(characterID: characterID, form: "face", kind: kind) else { return nil }
            switch wearable.phase {
            case .none:
                return nil
            case .connecting:
                let idx = max(0, min(slot.connectFrames.count - 1, wearable.frameIndex))
                return (slot.connectFrames[idx], false)
            case .disconnecting:
                let idx = max(0, min(slot.disconnectFrames.count - 1, wearable.frameIndex))
                return (slot.disconnectFrames[idx], false)
            case .wearing:
                return (slot.wearing, false)
            }

        case .expanding, .collapsing, .body:
            // If connecting/disconnecting while in body mode, use body connect/disconnect frames
            // when idle, or overlay-based staging for active clips.
            if wearable.phase == .connecting || wearable.phase == .disconnecting {
                if clipID == "idle" || clipID == "stand" {
                    if let slot = slotAssets(characterID: characterID, form: "body", kind: kind) {
                        let frames = wearable.phase == .connecting ? slot.connectFrames : slot.disconnectFrames
                        let idx = max(0, min(frames.count - 1, wearable.frameIndex))
                        return (frames[idx], false)
                    }
                }
            }
            if let clip = activityClip(characterID: characterID, clipID: clipID, kind: kind),
               !clip.frames.isEmpty {
                let idx = max(0, min(clip.frames.count - 1, frameIndex))
                let isHidden = clip.hiddenAccessoryFrames.contains(idx)
                return (clip.frames[idx], isHidden)
            }
            if let idleClip = activityClip(characterID: characterID, clipID: "idle", kind: kind),
               !idleClip.frames.isEmpty {
                let idx = max(0, min(idleClip.frames.count - 1, frameIndex))
                let isHidden = idleClip.hiddenAccessoryFrames.contains(idx)
                return (idleClip.frames[idx], isHidden)
            }
            if let slot = slotAssets(characterID: characterID, form: "body", kind: kind) {
                return (slot.wearing, false)
            }
            return nil
        }
    }
}
