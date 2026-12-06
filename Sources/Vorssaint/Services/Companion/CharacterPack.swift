// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Character Pack Schema (v1)

enum CharacterArtStyle: String, Codable, Equatable, Sendable {
    case pixel
    case vector
}

enum CharacterRepresentationKind: String, Codable, Equatable, Sendable {
    case articulatedRig
    case frameBased
}

struct FrameAnimationFrame: Codable, Equatable, Sendable {
    let file: String
    let durationMs: Int
    let angleDeg: Double?
    let bodyProgress: Double?

    init(file: String, durationMs: Int, angleDeg: Double? = nil, bodyProgress: Double? = nil) {
        self.file = file
        self.durationMs = durationMs
        self.angleDeg = angleDeg
        self.bodyProgress = bodyProgress
    }
}

struct FrameAnimationClip: Codable, Equatable, Sendable {
    let id: String
    let durationMs: Int
    let loop: Bool
    let frames: [FrameAnimationFrame]
    let worldMovement: String?
    let terminalMode: String?
    let reducedMotion: String?

    var durationSeconds: TimeInterval {
        Double(durationMs) / 1000.0
    }
}

struct CharacterRenderingPolicy: Codable, Equatable, Sendable {
    let sampling: String
    let interpolation: String
    let scalePolicy: String
}

struct CharacterCompactDesktopConfig: Codable, Equatable, Sendable {
    let enabledByDefault: Bool
    let eligibleAfterIdleMs: Int
    let triggers: [String]
    let expandTriggers: [String]
    let requireSafeAnchor: Bool
    let allowDuringTravel: Bool
}

struct CharacterPresentationConfig: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let modes: [String]
    let initialMode: String
    let homeMode: String
    let desktopMode: String
    let compactDesktop: CharacterCompactDesktopConfig?
    let enterClip: String?
    let exitClip: String?
    let faceAsset: String?
    let bodyAsset: String?
    let transitionAnchor: [Double]?
    let desktopGroundAnchor: [Double]?
    let minimumBodyDwellMs: Int
    let autonomousExcursionCooldownMs: [Int]?
    let faceOnlyIntents: [String]?
    let bodyIntents: [String]?
    let expandTriggers: [String]?
    let collapseTriggers: [String]?
    let suspendTriggers: [String]?
    let quietPolicy: String?
    let inputPolicy: String?
    let interruptPolicy: String?
    let reducedMotion: String?
    let homeHandoff: String?

    var supportsMultipleModes: Bool {
        modes.count > 1
    }

    var minimumBodyDwellSeconds: TimeInterval {
        TimeInterval(minimumBodyDwellMs) / 1000.0
    }

    var compactEligibleAfterIdleSeconds: TimeInterval {
        TimeInterval(compactDesktop?.eligibleAfterIdleMs ?? 45_000) / 1000.0
    }
}

enum CharacterTrackChannel: String, Codable, Equatable, Sendable {
    case locomotion
    case body
    case expression
    case gaze
    case accessory
}

struct CharacterGazeLimits: Codable, Equatable, Sendable {
    var maxX: Double
    var maxY: Double

    static let standard = CharacterGazeLimits(maxX: 4.0, maxY: 3.0)
}

struct CharacterCapabilities: Codable, Equatable, Sendable {
    var locomotion: [String]
    var expressions: [String]
    var gazeLimits: CharacterGazeLimits
    var supportsAccessories: Bool
    var supportsSteppedAnimation: Bool

    init(locomotion: [String] = ["walk", "hop", "slide", "peek"],
         expressions: [String] = CompanionExpression.allCases.map(\.rawValue),
         gazeLimits: CharacterGazeLimits = .standard,
         supportsAccessories: Bool = true,
         supportsSteppedAnimation: Bool = true) {
        self.locomotion = locomotion
        self.expressions = expressions
        self.gazeLimits = gazeLimits
        self.supportsAccessories = supportsAccessories
        self.supportsSteppedAnimation = supportsSteppedAnimation
    }
}

struct CharacterPersonalityTraits: Codable, Equatable, Sendable {
    var energy: Double
    var curiosity: Double
    var affection: Double
    var playfulness: Double
    var independence: Double
    var sociability: Double
    var patience: Double
    var restfulness: Double

    static let balanced = CharacterPersonalityTraits(
        energy: 0.60, curiosity: 0.70, affection: 0.65, playfulness: 0.65,
        independence: 0.70, sociability: 0.60, patience: 0.70, restfulness: 0.60
    )

    var allValues: [Double] {
        [energy, curiosity, affection, playfulness, independence, sociability, patience, restfulness]
    }
}

struct RigNode: Codable, Equatable, Sendable {
    let id: String
    let pivot: [Double]
    let art: String
    let zIndex: Int?
    let children: [RigNode]

    init(id: String, pivot: [Double] = [0, 0], art: String = "", zIndex: Int? = nil, children: [RigNode] = []) {
        self.id = id
        self.pivot = pivot
        self.art = art
        self.zIndex = zIndex
        self.children = children
    }

    var allNodeIDs: [String] {
        [id] + children.flatMap(\.allNodeIDs)
    }

    func findNode(_ targetID: String) -> RigNode? {
        if id == targetID { return self }
        for child in children {
            if let found = child.findNode(targetID) { return found }
        }
        return nil
    }
}

struct AccessoryDefinition: Codable, Equatable, Sendable {
    let id: String
    let attachTo: String
    let anchorOffset: [Double]?
    let pivot: [Double]
    let art: String
    let zIndex: Int?

    init(id: String, attachTo: String = "root", anchorOffset: [Double]? = nil,
         pivot: [Double] = [64, 64], art: String = "", zIndex: Int? = nil) {
        self.id = id
        self.attachTo = attachTo
        self.anchorOffset = anchorOffset
        self.pivot = pivot
        self.art = art
        self.zIndex = zIndex
    }
}

struct AnimationMarker: Codable, Equatable, Sendable {
    let time: Double
    let name: String
}

struct AnimationKey: Codable, Equatable, Sendable {
    /// Normalized time in `0...1`.
    let time: Double
    /// Node ID -> `[x, y, angleDegrees, scaleX, scaleY, opacity]`.
    let pose: [String: [Double]]
    let expression: String?
    let easing: String?

    init(time: Double, pose: [String: [Double]], expression: String? = nil, easing: String? = nil) {
        self.time = time
        self.pose = pose
        self.expression = expression
        self.easing = easing
    }
}

struct AnimationClip: Codable, Equatable, Sendable {
    let id: String
    let duration: Double
    let loop: Bool
    let channel: CharacterTrackChannel?
    let interpolation: String?
    let markers: [AnimationMarker]?
    let keys: [AnimationKey]

    init(id: String, duration: Double, loop: Bool,
         channel: CharacterTrackChannel? = nil, interpolation: String? = nil,
         markers: [AnimationMarker]? = nil, keys: [AnimationKey]) {
        self.id = id
        self.duration = duration
        self.loop = loop
        self.channel = channel
        self.interpolation = interpolation
        self.markers = markers
        self.keys = keys
    }
}

struct ExpressionDefinition: Codable, Equatable, Sendable {
    /// Optional SVG fragment overriding the `eyes` node for this expression.
    let eyeArt: String?
    /// Optional gaze offset `[x, y]` in canvas units.
    let gazeOffset: [Double]?
    /// Optional head/body tilt in degrees.
    let tiltDegrees: Double?
    let allowsBlink: Bool?

    init(eyeArt: String? = nil, gazeOffset: [Double]? = nil, tiltDegrees: Double? = nil, allowsBlink: Bool? = nil) {
        self.eyeArt = eyeArt
        self.gazeOffset = gazeOffset
        self.tiltDegrees = tiltDegrees
        self.allowsBlink = allowsBlink
    }
}

struct CompositeBehaviorStep: Codable, Equatable, Sendable {
    let intent: String
    let duration: Double?
    let requiresTarget: Bool?
}

struct BehaviorDefinition: Codable, Equatable, Sendable {
    let identifier: String
    let semanticIntent: String
    let eligibilityConditions: [String]
    let requiredCapabilities: [String]
    let priority: Int
    let weight: Double
    let cooldown: TimeInterval
    let minimumDuration: TimeInterval
    let maximumDuration: TimeInterval
    let entryAction: String?
    let activityAction: String
    let exitAction: String?
    let interruptionPolicy: String
    let completionConditions: [String]?
    let fallbackIntent: String?
    let steps: [CompositeBehaviorStep]?

    init(identifier: String,
         semanticIntent: String,
         eligibilityConditions: [String] = [],
         requiredCapabilities: [String] = [],
         priority: Int = 2,
         weight: Double = 1.0,
         cooldown: TimeInterval = 30,
         minimumDuration: TimeInterval = 2.0,
         maximumDuration: TimeInterval = 8.0,
         entryAction: String? = nil,
         activityAction: String,
         exitAction: String? = nil,
         interruptionPolicy: String = "cancel",
         completionConditions: [String]? = nil,
         fallbackIntent: String? = nil,
         steps: [CompositeBehaviorStep]? = nil) {
        self.identifier = identifier
        self.semanticIntent = semanticIntent
        self.eligibilityConditions = eligibilityConditions
        self.requiredCapabilities = requiredCapabilities
        self.priority = priority
        self.weight = weight
        self.cooldown = cooldown
        self.minimumDuration = minimumDuration
        self.maximumDuration = maximumDuration
        self.entryAction = entryAction
        self.activityAction = activityAction
        self.exitAction = exitAction
        self.interruptionPolicy = interruptionPolicy
        self.completionConditions = completionConditions
        self.fallbackIntent = fallbackIntent
        self.steps = steps
    }
}

struct CharacterPaletteVariant: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    /// Hex color replacements e.g. `"#e67f55": "#5e9ce6"`.
    let colorMap: [String: String]
}

struct CharacterTransitionConfig: Codable, Equatable, Sendable {
    let blendSeconds: Double
    let yieldSeconds: Double
    let interpolation: String
}

/// Complete, versioned character pack definition.
struct CharacterPack: Codable, Equatable, Identifiable, Sendable {
    static let supportedSchemaVersions = 1...1

    let schemaVersion: Int
    let id: String
    let name: String
    let description: String
    let version: String?
    let artStyle: CharacterArtStyle
    let canvasSize: [Double]
    let pixelGridSize: Double?
    let supportedSizes: [String]?
    let capabilities: CharacterCapabilities
    let traits: CharacterPersonalityTraits
    let rig: RigNode
    let anchors: [String: [Double]]
    let expressions: [String: ExpressionDefinition]
    let clips: [AnimationClip]
    let props: [AccessoryDefinition]
    let bindings: [String: String]
    let eventMappings: [String: String]?
    let behaviors: [BehaviorDefinition]
    let fallbacks: [String: String]?
    let palettes: [CharacterPaletteVariant]?
    let transition: CharacterTransitionConfig?
    /// True for Vorssaint's built-in vector mascot (rendered by `NotchMascotRig`).
    let usesBuiltInVectorRig: Bool?

    // Frame-based & multi-mode extensions (optional for v1 articulated packs)
    let representationKind: CharacterRepresentationKind?
    let frameClips: [String: FrameAnimationClip]?
    let models: [String: String]?
    let expressionAssets: [String: String]?
    let rendering: CharacterRenderingPolicy?
    let presentation: CharacterPresentationConfig?
    let packageRootURL: URL?

    init(schemaVersion: Int,
         id: String,
         name: String,
         description: String,
         version: String? = nil,
         artStyle: CharacterArtStyle,
         canvasSize: [Double],
         pixelGridSize: Double? = nil,
         supportedSizes: [String]? = nil,
         capabilities: CharacterCapabilities,
         traits: CharacterPersonalityTraits,
         rig: RigNode,
         anchors: [String: [Double]],
         expressions: [String: ExpressionDefinition],
         clips: [AnimationClip],
         props: [AccessoryDefinition],
         bindings: [String: String],
         eventMappings: [String: String]? = nil,
         behaviors: [BehaviorDefinition],
         fallbacks: [String: String]? = nil,
         palettes: [CharacterPaletteVariant]? = nil,
         transition: CharacterTransitionConfig? = nil,
         usesBuiltInVectorRig: Bool? = nil,
         representationKind: CharacterRepresentationKind? = nil,
         frameClips: [String: FrameAnimationClip]? = nil,
         models: [String: String]? = nil,
         expressionAssets: [String: String]? = nil,
         rendering: CharacterRenderingPolicy? = nil,
         presentation: CharacterPresentationConfig? = nil,
         packageRootURL: URL? = nil) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.description = description
        self.version = version
        self.artStyle = artStyle
        self.canvasSize = canvasSize
        self.pixelGridSize = pixelGridSize
        self.supportedSizes = supportedSizes
        self.capabilities = capabilities
        self.traits = traits
        self.rig = rig
        self.anchors = anchors
        self.expressions = expressions
        self.clips = clips
        self.props = props
        self.bindings = bindings
        self.eventMappings = eventMappings
        self.behaviors = behaviors
        self.fallbacks = fallbacks
        self.palettes = palettes
        self.transition = transition
        self.usesBuiltInVectorRig = usesBuiltInVectorRig
        self.representationKind = representationKind
        self.frameClips = frameClips
        self.models = models
        self.expressionAssets = expressionAssets
        self.rendering = rendering
        self.presentation = presentation
        self.packageRootURL = packageRootURL
    }

    var effectiveRepresentation: CharacterRepresentationKind {
        representationKind ?? .articulatedRig
    }

    var isFrameBased: Bool {
        effectiveRepresentation == .frameBased
    }

    var supportsMultiModePresentation: Bool {
        presentation?.supportsMultipleModes ?? false
    }

    var allClipIDs: [String] {
        if let frameClips, !frameClips.isEmpty {
            return frameClips.keys.sorted()
        }
        return clips.map(\.id)
    }

    func frameClip(_ id: String) -> FrameAnimationClip? {
        frameClips?[id]
    }

    func clip(_ id: String) -> AnimationClip? {
        if let found = clips.first(where: { $0.id == id }) {
            return found
        }
        if let fc = frameClips?[id] {
            let neutral: [String: [Double]] = ["root": [0, 0, 0, 1, 1, 1]]
            return AnimationClip(
                id: fc.id,
                duration: max(0.05, fc.durationSeconds),
                loop: fc.loop,
                channel: .body,
                interpolation: "stepped",
                keys: [
                    AnimationKey(time: 0.0, pose: neutral),
                    AnimationKey(time: 1.0, pose: neutral),
                ]
            )
        }
        return nil
    }

    func resolveClip(for intent: CompanionIntent) -> AnimationClip {
        let resolvedID = resolveIntentName(for: intent)
        return clip(resolvedID) ?? clip("idle") ?? clips[0]
    }

    func resolveIntentName(for intent: CompanionIntent) -> String {
        for key in intentLookupKeys(for: intent) {
            if let bound = bindings[key], hasClip(bound) {
                return bound
            }
            if hasClip(key) {
                return key
            }
        }
        if let fallback = fallbacks?[intent.rawValue], hasClip(fallback) {
            return fallback
        }
        return "idle"
    }

    func hasClip(_ id: String) -> Bool {
        clips.contains(where: { $0.id == id }) || frameClips?[id] != nil
    }

    private func intentLookupKeys(for intent: CompanionIntent) -> [String] {
        switch intent {
        case .walk: return ["walk", "travel"]
        case .music: return ["music", "mediaMusic"]
        case .watch: return ["watch", "mediaVideo"]
        case .sleep: return ["sleep", "rest"]
        case .lookAround: return ["lookAround", "look"]
        case .lowBattery: return ["lowBattery", "low-battery"]
        case .detective: return ["detective", "investigate"]
        case .pet: return ["pet", "greet"]
        default: return [intent.rawValue]
        }
    }

    func resolveAssetURL(relativePath: String) -> URL? {
        guard let root = packageRootURL else { return nil }
        return root.appendingPathComponent(relativePath)
    }

    func expressionAssetPath(for expression: CompanionExpression) -> String? {
        guard let expressionAssets else { return nil }
        let candidates: [String]
        switch expression {
        case .surprised: candidates = ["surprised", "surprise"]
        case .affectionate: candidates = ["affectionate", "affection", "happy"]
        case .sleepy: candidates = ["sleepy", "sleep", "tired"]
        case .blinking: candidates = ["blinking", "blink"]
        case .excited, .playful: candidates = [expression.rawValue, "happy"]
        case .bored: candidates = ["bored", "tired", "neutral"]
        case .focused, .determined: candidates = [expression.rawValue, "curious", "neutral"]
        case .lookingLeft, .lookingRight, .lookingUp, .lookingDown: candidates = [expression.rawValue, "curious", "neutral"]
        default: candidates = [expression.rawValue, "neutral"]
        }
        for key in candidates {
            if let path = expressionAssets[key] {
                return path
            }
        }
        return expressionAssets["neutral"]
    }

    func accessory(_ id: String) -> AccessoryDefinition? {
        props.first { $0.id == id }
    }
}

// MARK: - Validation

enum CharacterPackValidationError: Error, Equatable, LocalizedError {
    case unsupportedSchemaVersion(Int)
    case missingIdentity
    case invalidCanvasSize
    case duplicateRigNodeID(String)
    case missingRootRigNode
    case duplicateClipID(String)
    case missingIdleClip
    case traitOutOfRange(String)
    case invalidClipDuration(String)
    case insufficientKeyframes(String)
    case invalidKeyframeRange(String)
    case unorderedKeyframes(String)
    case inconsistentTrackKeys(String)
    case unknownPoseLayer(clip: String, layer: String)
    case invalidPoseTuple(clip: String, layer: String)
    case duplicateAccessoryID(String)
    case invalidAccessoryAttachment(accessory: String, target: String)
    case unresolvedBinding(intent: String, clip: String)
    case invalidBehavior(String)
    case invalidAnchor(String)
    case missingAsset(String)
    case invalidFrameClip(String)
    case invalidPresentationConfig(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let v): return "Unsupported character pack schema version: \(v)"
        case .missingIdentity: return "Character pack id and name must be non-empty"
        case .invalidCanvasSize: return "Character pack canvasSize must have 2 finite positive dimensions"
        case .duplicateRigNodeID(let id): return "Duplicate rig node identifier: \(id)"
        case .missingRootRigNode: return "Character rig must contain a 'root' node"
        case .duplicateClipID(let id): return "Duplicate animation clip identifier: \(id)"
        case .missingIdleClip: return "Character pack must define an 'idle' animation clip"
        case .traitOutOfRange(let msg): return "Personality trait out of range 0...1: \(msg)"
        case .invalidClipDuration(let id): return "Clip '\(id)' must have finite positive duration"
        case .insufficientKeyframes(let id): return "Clip '\(id)' must have at least 2 keyframes"
        case .invalidKeyframeRange(let id): return "Clip '\(id)' keyframes must start at 0.0 and end at 1.0"
        case .unorderedKeyframes(let id): return "Clip '\(id)' keyframes must be strictly increasing"
        case .inconsistentTrackKeys(let id): return "Clip '\(id)' keyframes have inconsistent pose layer keys"
        case .unknownPoseLayer(let clip, let layer): return "Clip '\(clip)' references unknown rig/prop layer '\(layer)'"
        case .invalidPoseTuple(let clip, let layer): return "Clip '\(clip)' layer '\(layer)' has invalid or non-finite 6-element pose"
        case .duplicateAccessoryID(let id): return "Duplicate accessory identifier: \(id)"
        case .invalidAccessoryAttachment(let acc, let target): return "Accessory '\(acc)' attaches to unknown rig node '\(target)'"
        case .unresolvedBinding(let intent, let clip): return "Binding for '\(intent)' references missing clip '\(clip)'"
        case .invalidBehavior(let msg): return "Invalid behavior definition: \(msg)"
        case .invalidAnchor(let name): return "Anchor '\(name)' must have 2 finite coordinates"
        case .missingAsset(let path): return "Missing referenced character asset: \(path)"
        case .invalidFrameClip(let msg): return "Invalid frame clip: \(msg)"
        case .invalidPresentationConfig(let msg): return "Invalid presentation config: \(msg)"
        }
    }
}

enum CharacterPackValidator {
    static func validate(_ pack: CharacterPack) throws {
        guard CharacterPack.supportedSchemaVersions.contains(pack.schemaVersion) else {
            throw CharacterPackValidationError.unsupportedSchemaVersion(pack.schemaVersion)
        }
        guard !pack.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !pack.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CharacterPackValidationError.missingIdentity
        }
        guard pack.canvasSize.count == 2,
              pack.canvasSize.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw CharacterPackValidationError.invalidCanvasSize
        }

        // Anchors
        for (anchorName, point) in pack.anchors {
            guard point.count == 2, point.allSatisfy(\.isFinite) else {
                throw CharacterPackValidationError.invalidAnchor(anchorName)
            }
        }

        // Traits
        for value in pack.traits.allValues {
            guard value.isFinite, (0.0...1.0).contains(value) else {
                throw CharacterPackValidationError.traitOutOfRange("\(value)")
            }
        }

        var seenClipIDs = Set<String>()

        if pack.isFrameBased {
            guard let frameClips = pack.frameClips, !frameClips.isEmpty else {
                throw CharacterPackValidationError.missingIdleClip
            }
            for (clipID, fclip) in frameClips {
                guard clipID == fclip.id, !clipID.isEmpty else {
                    throw CharacterPackValidationError.invalidFrameClip("Clip ID mismatch '\(clipID)'")
                }
                guard fclip.durationMs > 0 else {
                    throw CharacterPackValidationError.invalidClipDuration(clipID)
                }
                guard !fclip.frames.isEmpty else {
                    throw CharacterPackValidationError.invalidFrameClip("Clip '\(clipID)' has no frames")
                }
                for (idx, frame) in fclip.frames.enumerated() {
                    guard !frame.file.isEmpty, frame.durationMs > 0 else {
                        throw CharacterPackValidationError.invalidFrameClip("Clip '\(clipID)' frame \(idx) is invalid")
                    }
                    if let root = pack.packageRootURL {
                        let assetURL = root.appendingPathComponent(frame.file)
                        guard FileManager.default.fileExists(atPath: assetURL.path) else {
                            throw CharacterPackValidationError.missingAsset(frame.file)
                        }
                    }
                }
                seenClipIDs.insert(clipID)
            }
            if let root = pack.packageRootURL {
                for (_, path) in pack.models ?? [:] {
                    guard FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) else {
                        throw CharacterPackValidationError.missingAsset(path)
                    }
                }
                for (_, path) in pack.expressionAssets ?? [:] {
                    guard FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) else {
                        throw CharacterPackValidationError.missingAsset(path)
                    }
                }
            }
        } else {
            // Rig validation
            let rigIDs = pack.rig.allNodeIDs
            var seenRigIDs = Set<String>()
            for nodeID in rigIDs {
                if !seenRigIDs.insert(nodeID).inserted {
                    throw CharacterPackValidationError.duplicateRigNodeID(nodeID)
                }
            }
            guard seenRigIDs.contains("root") else {
                throw CharacterPackValidationError.missingRootRigNode
            }

            // Accessories
            var seenPropIDs = Set<String>()
            for prop in pack.props {
                if !seenPropIDs.insert(prop.id).inserted {
                    throw CharacterPackValidationError.duplicateAccessoryID(prop.id)
                }
                guard seenRigIDs.contains(prop.attachTo) else {
                    throw CharacterPackValidationError.invalidAccessoryAttachment(accessory: prop.id, target: prop.attachTo)
                }
            }

            // Clips
            for clip in pack.clips {
                if !seenClipIDs.insert(clip.id).inserted {
                    throw CharacterPackValidationError.duplicateClipID(clip.id)
                }
                guard clip.duration.isFinite, clip.duration > 0 else {
                    throw CharacterPackValidationError.invalidClipDuration(clip.id)
                }
                guard clip.keys.count >= 2 else {
                    throw CharacterPackValidationError.insufficientKeyframes(clip.id)
                }
                guard clip.keys.first?.time == 0.0, clip.keys.last?.time == 1.0 else {
                    throw CharacterPackValidationError.invalidKeyframeRange(clip.id)
                }

                let expectedLayers = Set(clip.keys[0].pose.keys)
                for (index, key) in clip.keys.enumerated() {
                    guard key.time.isFinite else {
                        throw CharacterPackValidationError.unorderedKeyframes(clip.id)
                    }
                    if index > 0 && key.time <= clip.keys[index - 1].time {
                        throw CharacterPackValidationError.unorderedKeyframes(clip.id)
                    }
                    if Set(key.pose.keys) != expectedLayers {
                        throw CharacterPackValidationError.inconsistentTrackKeys(clip.id)
                    }
                    for (layer, tuple) in key.pose {
                        guard seenRigIDs.contains(layer) || seenPropIDs.contains(layer) else {
                            throw CharacterPackValidationError.unknownPoseLayer(clip: clip.id, layer: layer)
                        }
                        guard tuple.count == 6,
                              tuple.allSatisfy(\.isFinite),
                              tuple[3] > 0, tuple[4] > 0,
                              (0.0...1.0).contains(tuple[5]) else {
                            throw CharacterPackValidationError.invalidPoseTuple(clip: clip.id, layer: layer)
                        }
                    }
                }
            }
        }

        guard seenClipIDs.contains("idle") else {
            throw CharacterPackValidationError.missingIdleClip
        }

        // Bindings & Fallbacks
        for (intent, clipID) in pack.bindings {
            guard seenClipIDs.contains(clipID) else {
                throw CharacterPackValidationError.unresolvedBinding(intent: intent, clip: clipID)
            }
        }
        if let fallbacks = pack.fallbacks {
            for (intent, clipID) in fallbacks {
                guard seenClipIDs.contains(clipID) else {
                    throw CharacterPackValidationError.unresolvedBinding(intent: intent, clip: clipID)
                }
            }
        }

        // Presentation config validation
        if let pres = pack.presentation {
            guard !pres.modes.isEmpty else {
                throw CharacterPackValidationError.invalidPresentationConfig("modes must not be empty")
            }
            guard pres.modes.contains(pres.initialMode),
                  pres.modes.contains(pres.homeMode),
                  pres.modes.contains(pres.desktopMode) else {
                throw CharacterPackValidationError.invalidPresentationConfig("initialMode/homeMode/desktopMode must be in modes")
            }
            if pres.supportsMultipleModes {
                guard let enter = pres.enterClip, seenClipIDs.contains(enter),
                      let exit = pres.exitClip, seenClipIDs.contains(exit) else {
                    throw CharacterPackValidationError.invalidPresentationConfig("multi-mode pack must define valid enterClip and exitClip")
                }
            }
            guard pres.minimumBodyDwellMs >= 0 else {
                throw CharacterPackValidationError.invalidPresentationConfig("minimumBodyDwellMs must be >= 0")
            }
            if let cooldown = pres.autonomousExcursionCooldownMs {
                guard cooldown.count == 2, cooldown[0] >= 0, cooldown[1] >= cooldown[0] else {
                    throw CharacterPackValidationError.invalidPresentationConfig("autonomousExcursionCooldownMs must be [min, max]")
                }
            }
            if let anchor = pres.transitionAnchor {
                guard anchor.count == 2, anchor.allSatisfy(\.isFinite) else {
                    throw CharacterPackValidationError.invalidAnchor("transitionAnchor")
                }
            }
            if let ground = pres.desktopGroundAnchor {
                guard ground.count == 2, ground.allSatisfy(\.isFinite) else {
                    throw CharacterPackValidationError.invalidAnchor("desktopGroundAnchor")
                }
            }
        }

        // Behaviors
        var seenBehaviors = Set<String>()
        for behavior in pack.behaviors {
            guard !behavior.identifier.isEmpty else {
                throw CharacterPackValidationError.invalidBehavior("empty identifier")
            }
            if !seenBehaviors.insert(behavior.identifier).inserted {
                throw CharacterPackValidationError.invalidBehavior("duplicate identifier '\(behavior.identifier)'")
            }
            guard behavior.weight.isFinite, behavior.weight > 0,
                  behavior.cooldown.isFinite, behavior.cooldown >= 0,
                  behavior.minimumDuration.isFinite, behavior.minimumDuration > 0,
                  behavior.maximumDuration.isFinite, behavior.maximumDuration >= behavior.minimumDuration else {
                throw CharacterPackValidationError.invalidBehavior(behavior.identifier)
            }
            guard seenClipIDs.contains(behavior.activityAction) else {
                throw CharacterPackValidationError.invalidBehavior("\(behavior.identifier) references missing clip '\(behavior.activityAction)'")
            }
            if let entry = behavior.entryAction, !seenClipIDs.contains(entry) {
                throw CharacterPackValidationError.invalidBehavior("\(behavior.identifier) entryAction '\(entry)' missing")
            }
            if let exit = behavior.exitAction, !seenClipIDs.contains(exit) {
                throw CharacterPackValidationError.invalidBehavior("\(behavior.identifier) exitAction '\(exit)' missing")
            }
        }
    }
}

// MARK: - Loader & Registry

enum CharacterVisibility: Equatable, Sendable {
    case production
    case testOnly
}

enum CharacterPackLoader {
    private struct RawFrameClipEntry: Decodable {
        let durationMs: Int
        let loop: Bool
        let frames: [FrameAnimationFrame]
        let worldMovement: String?
        let terminalMode: String?
        let reducedMotion: String?
    }

    private struct RawFrameTraits: Decodable {
        let energy: Double
        let curiosity: Double
        let affection: Double
        let playfulness: Double?
        let independence: Double?
        let sociability: Double?
        let patience: Double?
        let restfulness: Double?
    }

    private struct RawFrameCharacterPack: Decodable {
        let id: String
        let name: String
        let description: String?
        let version: String?
        let artStyle: CharacterArtStyle
        let logicalCanvas: [Double]
        let rendering: CharacterRenderingPolicy?
        let homeAnchor: [Double]?
        let groundAnchor: [Double]?
        let traits: RawFrameTraits
        let models: [String: String]?
        let expressions: [String: String]?
        let clips: [String: RawFrameClipEntry]
        let bindings: [String: String]?
        let presentation: CharacterPresentationConfig?
        let behaviors: [BehaviorDefinition]?
    }

    static func load(from data: Data, packageRootURL: URL? = nil) throws -> CharacterPack {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           json["logicalCanvas"] != nil || (json["clips"] is [String: Any]) {
            let raw = try JSONDecoder().decode(RawFrameCharacterPack.self, from: data)
            let pack = convertFramePack(raw, packageRootURL: packageRootURL)
            try CharacterPackValidator.validate(pack)
            return pack
        }
        let pack = try JSONDecoder().decode(CharacterPack.self, from: data)
        try CharacterPackValidator.validate(pack)
        return pack
    }

    static func load(from url: URL) throws -> CharacterPack {
        let data = try Data(contentsOf: url)
        let rootURL = url.deletingLastPathComponent()
        return try load(from: data, packageRootURL: rootURL)
    }

    private static func convertFramePack(_ raw: RawFrameCharacterPack, packageRootURL: URL?) -> CharacterPack {
        var frameClips: [String: FrameAnimationClip] = [:]
        for (clipID, entry) in raw.clips {
            frameClips[clipID] = FrameAnimationClip(
                id: clipID,
                durationMs: entry.durationMs,
                loop: entry.loop,
                frames: entry.frames,
                worldMovement: entry.worldMovement,
                terminalMode: entry.terminalMode,
                reducedMotion: entry.reducedMotion
            )
        }

        let traits = CharacterPersonalityTraits(
            energy: raw.traits.energy,
            curiosity: raw.traits.curiosity,
            affection: raw.traits.affection,
            playfulness: raw.traits.playfulness ?? (0.45 + raw.traits.curiosity * 0.25),
            independence: raw.traits.independence ?? (1.0 - raw.traits.affection * 0.35),
            sociability: raw.traits.sociability ?? raw.traits.affection,
            patience: raw.traits.patience ?? (1.0 - raw.traits.energy * 0.35),
            restfulness: raw.traits.restfulness ?? (1.0 - raw.traits.energy * 0.65)
        )

        var anchors: [String: [Double]] = [:]
        if let home = raw.homeAnchor { anchors["home"] = home }
        if let ground = raw.groundAnchor { anchors["ground"] = ground }
        if let t = raw.presentation?.transitionAnchor { anchors["transition"] = t }

        var locomotion: [String] = []
        for candidate in ["walk", "hop", "glide", "grapple"] where frameClips[candidate] != nil {
            locomotion.append(candidate)
        }
        if locomotion.isEmpty { locomotion = ["walk"] }

        let capabilities = CharacterCapabilities(
            locomotion: locomotion,
            expressions: Array((raw.expressions ?? [:]).keys).sorted(),
            gazeLimits: CharacterGazeLimits(maxX: 2.0, maxY: 1.5),
            supportsAccessories: false,
            supportsSteppedAnimation: true
        )

        let behaviors = raw.behaviors ?? synthesizeBehaviors(from: frameClips, traits: traits)

        return CharacterPack(
            schemaVersion: 1,
            id: raw.id,
            name: raw.name,
            description: raw.description ?? "\(raw.name) pixel-art companion",
            version: raw.version ?? "5.0.0",
            artStyle: raw.artStyle,
            canvasSize: raw.logicalCanvas,
            pixelGridSize: 1.0,
            supportedSizes: ["small", "medium", "large"],
            capabilities: capabilities,
            traits: traits,
            rig: RigNode(id: "root", pivot: raw.homeAnchor ?? [32, 32], art: "", children: []),
            anchors: anchors,
            expressions: [:],
            clips: [],
            props: [],
            bindings: raw.bindings ?? [:],
            eventMappings: nil,
            behaviors: behaviors,
            fallbacks: nil,
            palettes: nil,
            transition: CharacterTransitionConfig(blendSeconds: 0, yieldSeconds: 0, interpolation: "stepped"),
            usesBuiltInVectorRig: false,
            representationKind: .frameBased,
            frameClips: frameClips,
            models: raw.models,
            expressionAssets: raw.expressions,
            rendering: raw.rendering,
            presentation: raw.presentation,
            packageRootURL: packageRootURL
        )
    }

    private static func synthesizeBehaviors(from clips: [String: FrameAnimationClip],
                                            traits: CharacterPersonalityTraits) -> [BehaviorDefinition] {
        var result: [BehaviorDefinition] = []
        if clips["investigate"] != nil {
            result.append(BehaviorDefinition(
                identifier: "investigateWindow",
                semanticIntent: "investigate",
                eligibilityConditions: ["desktop", "hasWindow"],
                priority: 3,
                weight: 0.9 + traits.curiosity * 0.7,
                cooldown: 40,
                minimumDuration: 2.0,
                maximumDuration: 4.5,
                activityAction: "investigate"
            ))
        }
        if clips["look"] != nil {
            result.append(BehaviorDefinition(
                identifier: "lookAround",
                semanticIntent: "lookAround",
                eligibilityConditions: ["desktop"],
                priority: 2,
                weight: 0.8 + traits.curiosity * 0.4,
                cooldown: 25,
                minimumDuration: 1.4,
                maximumDuration: 2.8,
                activityAction: "look"
            ))
        }
        if clips["hop"] != nil {
            result.append(BehaviorDefinition(
                identifier: "playfulHop",
                semanticIntent: "hop",
                eligibilityConditions: ["desktop"],
                priority: 2,
                weight: 0.6 + traits.playfulness * 0.6,
                cooldown: 35,
                minimumDuration: 1.2,
                maximumDuration: 2.2,
                activityAction: "hop"
            ))
        }
        if clips["flower"] != nil {
            result.append(BehaviorDefinition(
                identifier: "offerFlower",
                semanticIntent: "flower",
                eligibilityConditions: ["desktop"],
                priority: 2,
                weight: 0.6 + traits.affection * 0.8,
                cooldown: 90,
                minimumDuration: 2.4,
                maximumDuration: 3.6,
                activityAction: "flower"
            ))
        }
        if clips["perch"] != nil {
            result.append(BehaviorDefinition(
                identifier: "perchOnWindow",
                semanticIntent: "perch",
                eligibilityConditions: ["desktop", "hasWindow"],
                priority: 2,
                weight: 0.9 + traits.independence * 0.5,
                cooldown: 45,
                minimumDuration: 4.0,
                maximumDuration: 9.0,
                activityAction: "perch"
            ))
        }
        if clips["glide"] != nil {
            result.append(BehaviorDefinition(
                identifier: "capeGlide",
                semanticIntent: "glide",
                eligibilityConditions: ["desktop"],
                priority: 2,
                weight: 0.7 + traits.energy * 0.5,
                cooldown: 55,
                minimumDuration: 1.6,
                maximumDuration: 2.6,
                activityAction: "glide"
            ))
        }
        if clips["grapple"] != nil {
            result.append(BehaviorDefinition(
                identifier: "grappleAnchor",
                semanticIntent: "grapple",
                eligibilityConditions: ["desktop", "hasWindow"],
                priority: 2,
                weight: 0.75 + traits.energy * 0.5,
                cooldown: 60,
                minimumDuration: 1.8,
                maximumDuration: 2.8,
                activityAction: "grapple"
            ))
        }
        if clips["sleep"] != nil {
            result.append(BehaviorDefinition(
                identifier: "quietNap",
                semanticIntent: "sleep",
                eligibilityConditions: ["desktop"],
                priority: 2,
                weight: 0.5 + traits.restfulness * 0.7,
                cooldown: 80,
                minimumDuration: 4.0,
                maximumDuration: 9.0,
                activityAction: "sleep"
            ))
        }
        return result
    }
}

/// Central registry of validated character packs.
/// Built-in Vorssaint Mascot is always available as a fallback; bundled packs (e.g. Claude)
/// are discovered deterministically from `Resources/CharacterPacks/`.
final class CharacterRegistry {
    static let shared = CharacterRegistry()

    struct Entry {
        let pack: CharacterPack
        let visibility: CharacterVisibility
    }

    private var entries: [String: Entry] = [:]
    private var orderedIDs: [String] = []
    private let lock = NSLock()

    init() {
        registerBuiltInDefaults()
    }

    func registerBuiltInDefaults() {
        _ = register(Self.builtInMascotPack(), visibility: .production)
        loadBundledPacks()
    }

    @discardableResult
    func register(_ pack: CharacterPack, visibility: CharacterVisibility = .production) -> Bool {
        do {
            try CharacterPackValidator.validate(pack)
        } catch {
            return false
        }
        lock.lock()
        defer { lock.unlock() }
        if entries[pack.id] == nil {
            orderedIDs.append(pack.id)
        }
        entries[pack.id] = Entry(pack: pack, visibility: visibility)
        return true
    }

    func pack(id: String) -> CharacterPack? {
        lock.lock()
        defer { lock.unlock() }
        return entries[id]?.pack
    }

    var productionCharacters: [CharacterPack] {
        lock.lock()
        defer { lock.unlock() }
        return orderedIDs.compactMap { id in
            guard let entry = entries[id], entry.visibility == .production else { return nil }
            return entry.pack
        }
    }

    var defaultCharacterID: String {
        if pack(id: "claude") != nil {
            return "claude"
        }
        return "vorssaint-mascot"
    }

    func loadBundledPacks() {
        let candidateRoots: [URL] = [
            Bundle.main.resourceURL?.appendingPathComponent("CharacterPacks", isDirectory: true),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/CharacterPacks", isDirectory: true),
        ].compactMap { $0 }

        for root in candidateRoots {
            guard FileManager.default.fileExists(atPath: root.path),
                  let contents = try? FileManager.default.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                  ) else { continue }

            for dir in contents.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let characterFile = dir.appendingPathComponent("character.json")
                guard FileManager.default.fileExists(atPath: characterFile.path) else { continue }
                if let loaded = try? CharacterPackLoader.load(from: characterFile) {
                    _ = register(loaded, visibility: .production)
                }
            }
        }
    }

    /// Built-in Vorssaint vector mascot represented as a valid `CharacterPack`
    /// so the engine treats it identically to any other character.
    static func builtInMascotPack() -> CharacterPack {
        let neutralPose: [String: [Double]] = ["root": [0, 0, 0, 1, 1, 1]]
        let defaultClip = { (id: String, duration: Double, loop: Bool) in
            AnimationClip(
                id: id,
                duration: duration,
                loop: loop,
                keys: [
                    AnimationKey(time: 0.0, pose: neutralPose),
                    AnimationKey(time: 1.0, pose: neutralPose),
                ]
            )
        }
        return CharacterPack(
            schemaVersion: 1,
            id: "vorssaint-mascot",
            name: "Vorssaint Mascot",
            description: "Built-in minimal vector companion",
            version: "1.0.0",
            artStyle: .vector,
            canvasSize: [100, 100],
            pixelGridSize: nil,
            supportedSizes: ["small", "medium", "large"],
            capabilities: CharacterCapabilities(
                locomotion: ["float", "hop", "glide", "roll", "sidestep", "peek"],
                expressions: CompanionExpression.allCases.map(\.rawValue),
                gazeLimits: CharacterGazeLimits(maxX: 5, maxY: 4),
                supportsAccessories: false,
                supportsSteppedAnimation: false
            ),
            traits: .balanced,
            rig: RigNode(id: "root", pivot: [50, 50], art: "", children: []),
            anchors: ["ground": [50, 95], "grab": [50, 50], "home": [50, 50]],
            expressions: [:],
            clips: [
                defaultClip("idle", 2.4, true),
                defaultClip("walk", 0.8, true),
                defaultClip("hop", 0.7, false),
                defaultClip("peek", 1.2, false),
                defaultClip("sleep", 3.0, true),
                defaultClip("greet", 1.2, false),
                defaultClip("celebrate", 1.0, false),
                defaultClip("investigate", 1.8, false),
                defaultClip("music", 1.4, true),
                defaultClip("watch", 2.2, true),
                defaultClip("pet", 1.2, false),
                defaultClip("yield", 0.5, false),
            ],
            props: [],
            bindings: [
                "travel": "walk",
                "lowBattery": "sleep",
                "returnHome": "walk",
                "explore": "investigate",
                "focus": "idle",
            ],
            eventMappings: nil,
            behaviors: [
                BehaviorDefinition(identifier: "wander", semanticIntent: "walk",
                                   eligibilityConditions: ["desktop"], weight: 1.4, cooldown: 20,
                                   minimumDuration: 2.0, maximumDuration: 5.0, activityAction: "walk"),
                BehaviorDefinition(identifier: "investigateWindow", semanticIntent: "investigate",
                                   eligibilityConditions: ["desktop", "hasWindow"], weight: 1.2, cooldown: 35,
                                   minimumDuration: 2.0, maximumDuration: 4.5, activityAction: "investigate"),
                BehaviorDefinition(identifier: "nap", semanticIntent: "sleep",
                                   eligibilityConditions: ["desktop"], weight: 0.7, cooldown: 90,
                                   minimumDuration: 4.0, maximumDuration: 10.0, activityAction: "sleep"),
            ],
            fallbacks: nil,
            palettes: nil,
            transition: CharacterTransitionConfig(blendSeconds: 0.22, yieldSeconds: 0.09, interpolation: "smooth"),
            usesBuiltInVectorRig: true
        )
    }
}
