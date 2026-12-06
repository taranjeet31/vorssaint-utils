import Foundation

/// Data-driven shared vocabulary. A pack binds these to its own named clips.
public enum Intent: String, Codable, CaseIterable, Sendable {
    case idle, travel, greet, sleep, yield, investigate, music, watch, pet, celebrate
    case lowBattery, focus, explore, returnHome, play, drag
}
public struct RigNode: Codable, Sendable {
    public let id: String, pivot: [Double], art: String, children: [RigNode]
    public var ids: [String] { [id] + children.flatMap(\.ids) }
}
public struct PoseKey: Codable, Sendable {
    public let time: Double
    /// [x, y, angleDegrees, scaleX, scaleY, opacity]
    public let pose: [String: [Double]]
}
public struct MotionClip: Codable, Sendable {
    public let id: String, duration: Double, loop: Bool, keys: [PoseKey]
    public func sample(at elapsed: Double, stepped: Bool = false) -> [String: [Double]] {
        guard let first = keys.first, let last = keys.last, duration > 0 else { return [:] }
        let t = loop ? max(0, elapsed).truncatingRemainder(dividingBy: duration) / duration : min(1, max(0, elapsed / duration))
        if t >= last.time { return last.pose }
        guard let hi = keys.firstIndex(where: { $0.time > t }), hi > 0 else { return first.pose }
        let a = keys[hi - 1], b = keys[hi]
        if stepped { return a.pose }
        let u = (t - a.time) / (b.time - a.time)
        // Solve the same cubic-bezier(.42,0,.58,1) as SVG SMIL.
        func bezier(_ t: Double, _ p: Double, _ q: Double) -> Double { 3 * (1-t) * (1-t) * t * p + 3 * (1-t) * t * t * q + t*t*t }
        var lo = 0.0, high = 1.0
        for _ in 0..<16 { let mid = (lo + high) / 2; if bezier(mid, 0.42, 0.58) < u { lo = mid } else { high = mid } }
        let f = bezier((lo + high) / 2, 0, 1)
        return a.pose.mapValues { $0 }.reduce(into: [:]) { out, item in
            if let end = b.pose[item.key] { out[item.key] = zip(item.value, end).map { $0 + ($1 - $0) * f } }
        }
    }
}
public struct WeightedAction: Codable, Sendable { public let clip: String, weight: Double }
public struct CharacterPack: Codable, Sendable {
    public struct Traits: Codable, Sendable { public let energy: Double, affection: Double, curiosity: Double }
    public let id: String, name: String, description: String, artStyle: String, model: String
    public let traits: Traits, signatureActions: [String], rig: RigNode, clips: [MotionClip]
    public let anchors: [String: [Double]], supports: [String]
    public let bindings: [String: String], autonomous: [WeightedAction], props: [RigNode]
    public func clip(_ id: String) -> MotionClip? { clips.first { $0.id == id } }
    public func resolve(_ intent: Intent) -> MotionClip { clip(bindings[intent.rawValue] ?? intent.rawValue) ?? clip("idle")! }
    public static func load(_ data: Data) throws -> CharacterPack {
        let pack = try JSONDecoder().decode(Self.self, from: data)
        try pack.validate(); return pack
    }
    public enum Invalid: Error { case malformed(String) }
    public func validate() throws {
        func require(_ value: Bool, _ message: String) throws { if !value { throw Invalid.malformed(message) } }
        try require(!id.isEmpty && !name.isEmpty, "missing identity")
        try require(Set(rig.ids).count == rig.ids.count && rig.ids.contains("root"), "duplicate/missing rig nodes")
        try require(Set(clips.map(\.id)).count == clips.count && clip("idle") != nil, "duplicate clips or missing idle")
        try require([traits.energy, traits.affection, traits.curiosity].allSatisfy { (0...1).contains($0) }, "trait out of range")
        for c in clips {
            try require(c.duration.isFinite && c.duration > 0 && c.keys.count >= 2, "duration/keys: \(c.id)")
            try require(c.keys.first?.time == 0 && c.keys.last?.time == 1, "key range: \(c.id)")
            let expected = Set(c.keys[0].pose.keys)
            for (i,k) in c.keys.enumerated() {
                try require(i == 0 || k.time > c.keys[i-1].time, "unordered key")
                try require(Set(k.pose.keys) == expected, "inconsistent tracks")
                for (layer,v) in k.pose {
                    try require(rig.ids.contains(layer) || props.map(\.id).contains(layer), "unknown layer \(layer)")
                    try require(v.count == 6 && v.allSatisfy(\.isFinite) && v[3] > 0 && v[4] > 0 && (0...1).contains(v[5]), "bad pose")
                }
            }
        }
        try require(bindings.values.allSatisfy { clip($0) != nil } && signatureActions.allSatisfy { clip($0) != nil }, "unresolved binding")
        try require(autonomous.allSatisfy { $0.weight.isFinite && $0.weight > 0 && clip($0.clip) != nil }, "invalid autonomous choice")
    }
}
public enum Media: String, Sendable { case none, music, video }
public struct Environment: Sendable {
    public var locked = false, fullScreen = false, quiet = false, reducedMotion = false
    public var pointerThreat = false, deliberateGrab = false, focused = false, lowBattery = false
    public var media: Media = .none
    public init() {}
}
public enum Event: Sendable { case newWindow(String), windowGone(String), activeDisplay(String), pet, click, completed, unlocked, dragEnded }
public enum Destination: Equatable, Sendable { case home, window(String), display(String), safeRest, awayFromPointer }
public struct Decision: Equatable, Sendable {
    public let clip: String, destination: Destination?, hidden: Bool, ignoresMouseEvents: Bool, reducedMotion: Bool
    public let generation: UInt64
}
/// A single-owner scheduler. Drive from the main actor with a monotonic clock.
/// The host alone owns hit testing, geometry, path planning and native animation.
public struct CharacterEngine {
    public private(set) var pack: CharacterPack
    private var random: UInt64, current = "idle", until = 0.0, nextAutonomy = 0.0
    private var lastTime = -Double.infinity, generation: UInt64 = 0
    private var lastMedia: Media = .none, lastEvent = -Double.infinity
    private var lastAutonomous: String?, mode = "normal", target: Destination?
    public init(pack: CharacterPack, seed: UInt64 = 42) { self.pack = pack; self.random = max(seed, 1) }
    private mutating func unit() -> Double { random = random &* 6364136223846793005 &+ 1442695040888963407; return Double(random >> 11) / 9007199254740992 }
    private mutating func delay(_ now: Double) { nextAutonomy = now + 25 + (1-pack.traits.energy)*35 + unit()*45 }
    private mutating func begin(_ clip: String, at now: Double, destination: Destination? = nil, hold: Double? = nil) {
        current = clip; target = destination; generation &+= 1
        until = now + (hold ?? pack.clip(clip)?.duration ?? 1)
    }
    private mutating func start(_ intent: Intent, at now: Double, destination: Destination? = nil, hold: Double? = nil) { begin(pack.resolve(intent).id, at: now, destination: destination, hold: hold) }
    public mutating func update(at time: Double, context c: Environment, events: [Event] = []) -> Decision {
        let now = max(lastTime, time); lastTime = now
        func output(_ hidden: Bool = false, _ interactive: Bool = false) -> Decision { Decision(clip: c.reducedMotion ? "idle" : current, destination: target, hidden: hidden, ignoresMouseEvents: !interactive, reducedMotion: c.reducedMotion, generation: generation) }
        // Safety has priority over every animation and every personality.
        if c.locked || c.fullScreen {
            if mode != "hidden" { mode = "hidden"; start(.idle, at: now); target = nil }
            return output(true)
        }
        if c.deliberateGrab {
            if mode != "drag" { mode = "drag"; start(.drag, at: now) }
            return output(false, true)
        }
        if c.pointerThreat {
            if mode != "yield" { mode = "yield"; start(.yield, at: now, destination: .awayFromPointer) }
            return output() // never capture the underlying click
        }
        if mode != "normal" { mode = "normal"; start(.idle, at: now); delay(now) }
        if c.quiet || c.focused {
            if current != pack.resolve(.idle).id || target != .home { start(.idle, at: now, destination: .home) }
            return output()
        }
        // Invalid anchor overrides ongoing actions.
        for event in events {
            if case .windowGone(let id) = event, target == .window(id) { start(.travel, at: now, destination: .safeRest, hold: 2); delay(now); return output() }
        }
        // User-driven affection can interrupt loops, with a cooldown.
        if now - lastEvent >= 1.5 {
            for e in events {
                switch e {
                case .pet, .click: start(.pet, at: now); lastEvent = now; delay(now); return output()
                case .completed: start(.celebrate, at: now); lastEvent = now; delay(now); return output()
                case .unlocked: start(.greet, at: now, destination: .home); lastEvent = now; delay(now); return output()
                default: break
                }
            }
        }
        if c.lowBattery {
            let id = pack.resolve(.lowBattery).id
            if current != id { start(.lowBattery, at: now, hold: 5) }
            return output()
        }
        if c.media != lastMedia { lastMedia = c.media; start(c.media == .music ? .music : c.media == .video ? .watch : .idle, at: now, hold: 5); delay(now); return output() }
        if now < until { return output() }
        if c.media != .none { start(c.media == .music ? .music : .watch, at: now, hold: 8); return output() }
        if now - lastEvent >= 6 {
            for e in events {
                switch e {
                case .newWindow(let id):
                    if unit() < pack.traits.curiosity { start(.investigate, at: now, destination: .window(id), hold: 4); lastEvent = now; delay(now); return output() }
                case .activeDisplay(let id):
                    if unit() < pack.traits.energy { start(.travel, at: now, destination: .display(id), hold: 4); lastEvent = now; delay(now); return output() }
                default: break
                }
            }
        }
        if nextAutonomy == 0 { delay(now) }
        if now >= nextAutonomy {
            let choices = pack.autonomous.filter { $0.clip != lastAutonomous }
            let total = choices.reduce(0) { $0 + $1.weight }
            if total > 0 {
                var ticket = unit() * total
                let choice = choices.first { ticket -= $0.weight; return ticket < 0 } ?? choices.last!
                lastAutonomous = choice.clip
                begin(choice.clip, at: now, destination: choice.clip == pack.resolve(.travel).id ? .safeRest : nil, hold: max(3, pack.clip(choice.clip)?.duration ?? 3)); delay(now); return output()
            }
            delay(now)
        }
        if current != pack.resolve(.idle).id { start(.idle, at: now) }
        return output()
    }
}
