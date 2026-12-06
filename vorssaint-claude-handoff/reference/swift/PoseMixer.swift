import Foundation

/// Renderer-neutral, interruptible pose mixer. Time must use a monotonic clock.
/// A renderer applies these local transforms to its rig; world-space navigation
/// is deliberately independent. This is pose continuity, not inverse kinematics.
public struct PoseMixer {
    public typealias Pose = [String: [Double]]
    public let pack: CharacterPack
    private var clip: MotionClip
    private var started: Double
    private var source: Pose = [:]
    private var blendDuration: Double = 0
    public init(pack: CharacterPack, at time: Double = 0) {
        self.pack = pack; self.clip = pack.resolve(.idle); self.started = time
    }
    private func neutral(_ id: String) -> [Double] { [0, 0, 0, 1, 1, id.hasPrefix("prop_") ? 0 : 1] }
    public var currentClip: String { clip.id }
    public var completeAt: Double? { clip.loop ? nil : started + clip.duration }
    public func sample(at time: Double, reducedMotion: Bool = false) -> Pose {
        let stepped = pack.artStyle == "pixel"
        let elapsed = max(0, time - started)
        let target = reducedMotion ? [:] : clip.sample(at: elapsed, stepped: stepped)
        let t = reducedMotion || stepped || blendDuration == 0 ? 1 : min(1, elapsed / blendDuration)
        // Smoothstep preserves the source pose on interruption. The clip uses
        // its own spline internally. Opacity also blends for prop continuity.
        let w = t * t * (3 - 2 * t)
        return (pack.rig.ids + pack.props.flatMap(\.ids)).reduce(into: Pose()) { out, id in
            let a = source[id] ?? neutral(id), b = target[id] ?? neutral(id)
            out[id] = zip(a,b).map { $0 + ($1 - $0) * w }
        }
    }
    @discardableResult public mutating func play(_ id: String, at time: Double, reducedMotion: Bool = false, immediate: Bool = false) -> Bool {
        guard let next = pack.clip(id) else { return false }
        // Sample the already mixed pose, never the previous clip's initial key.
        source = sample(at: time, reducedMotion: reducedMotion)
        clip = next; started = time
        blendDuration = reducedMotion || immediate || pack.artStyle == "pixel" ? 0 : (id == pack.resolve(.yield).id ? 0.09 : 0.22)
        return true
    }
    /// Call once per decision generation, not every display refresh.
    public mutating func apply(_ decision: Decision, at time: Double) {
        _ = play(decision.clip, at: time, reducedMotion: decision.reducedMotion, immediate: decision.hidden)
    }
}
