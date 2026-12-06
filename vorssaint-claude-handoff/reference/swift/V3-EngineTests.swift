import XCTest
@testable import CompanionEngine

final class EngineTests: XCTestCase {
    private func pack(_ id: String) throws -> CharacterPack {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try CharacterPack.load(Data(contentsOf: root.appendingPathComponent("characters/\(id).json")))
    }
    func testAllPacksAndTracks() throws {
        for id in ["baymax","baymax-armor","spider-man","doxie","patch","miso","shade","claude"] {
            let p = try pack(id)
            for clip in p.clips {
                let frame = clip.sample(at: clip.duration * 0.4, stepped: p.artStyle == "pixel")
                XCTAssertEqual(Set(frame.keys), Set(clip.keys[0].pose.keys))
            }
            for intent in Intent.allCases { XCTAssertFalse(p.resolve(intent).id.isEmpty) }
        }
    }
    func testSafetyPriorityAndDrag() throws {
        var e = CharacterEngine(pack: try pack("baymax")); var c = Environment()
        c.media = .music; c.pointerThreat = true
        let yield = e.update(at: 0, context: c, events: [.pet]); XCTAssertEqual(yield.clip,"yield"); XCTAssertEqual(yield.destination,.awayFromPointer); XCTAssertTrue(yield.ignoresMouseEvents)
        XCTAssertEqual(e.update(at: 0.1, context: c).generation,yield.generation)
        c.deliberateGrab = true; XCTAssertFalse(e.update(at: 1, context: c).ignoresMouseEvents)
        c.locked = true; XCTAssertTrue(e.update(at: 2, context: c).hidden); XCTAssertTrue(e.update(at: 2.1, context: c).ignoresMouseEvents)
    }
    func testCharacterBindings() throws {
        let h = try pack("baymax"), d = try pack("doxie"), b = try pack("claude")
        XCTAssertEqual(h.resolve(.pet).id,"hug"); XCTAssertEqual(d.resolve(.investigate).id,"sniff"); XCTAssertEqual(b.resolve(.investigate).id,"detective")
    }
    func testMediaTransitionsAndQuiet() throws {
        var e = CharacterEngine(pack: try pack("miso")); var c = Environment(); c.media = .video
        XCTAssertEqual(e.update(at: 0, context: c).clip,"watch")
        c.media = .none; XCTAssertEqual(e.update(at: 2, context: c).clip,"idle")
        c.quiet = true; let q = e.update(at: 3, context: c, events: [.pet]); XCTAssertEqual(q.destination,.home); XCTAssertEqual(q.clip,"idle")
        XCTAssertEqual(e.update(at: 4, context: c).generation,q.generation)
    }
    func testReducedMotionAndSeededBehavior() throws {
        let p = try pack("claude"); var a = CharacterEngine(pack:p,seed:7), b = CharacterEngine(pack:p,seed:7); var c = Environment()
        for t in stride(from: 0.0, through: 300, by: 1) { XCTAssertEqual(a.update(at:t,context:c),b.update(at:t,context:c)) }
        c.reducedMotion = true; c.pointerThreat = true; let r = a.update(at: 301, context:c); XCTAssertEqual(r.clip,"idle"); XCTAssertTrue(r.reducedMotion); XCTAssertEqual(r.destination,.awayFromPointer)
    }
    func testInterruptPreservesPoseAndFadesProps() throws {
        let p = try pack("baymax")
        var m = PoseMixer(pack:p)
        XCTAssertTrue(m.play("hug", at:0))
        let previous = m.sample(at:1.3)
        XCTAssertTrue(m.play("travel", at:1.3))
        XCTAssertEqual(previous,m.sample(at:1.3))
        XCTAssertEqual(m.sample(at:1.53)["prop_heart"]?[5],0)
        XCTAssertTrue(m.play("yield", at:1.6))
        XCTAssertEqual(m.sample(at:1.7)["prop_heart"]?[5],0)
    }
    func testPixelAndReducedMotion() throws {
        let p = try pack("claude"); var m = PoseMixer(pack:p)
        XCTAssertTrue(m.play("travel", at:0))
        let pose = m.sample(at:0.13)
        for id in p.rig.ids { XCTAssertEqual(pose[id]?[0].truncatingRemainder(dividingBy:4),0); XCTAssertEqual(pose[id]?[1].truncatingRemainder(dividingBy:4),0) }
        XCTAssertEqual(m.sample(at:0.13,reducedMotion:true)["root"],[0,0,0,1,1,1])
    }
    func testBaymaxVariantsShareRigAndBindings() throws {
        let a = try pack("baymax"), b = try pack("baymax-armor")
        XCTAssertEqual(a.rig.ids,b.rig.ids)
        XCTAssertEqual(a.bindings,b.bindings)
        XCTAssertEqual(a.traits.energy,b.traits.energy)
        XCTAssertEqual(a.resolve(.pet).id,b.resolve(.pet).id)
    }
}
