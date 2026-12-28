// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import HostIOKit

/// BALL x PIT's base against its other screens, each cell from the owner's recordings and screenshots.
final class SceneMarkTests: XCTestCase {
    static let mark = SceneMark(aspect: 1.42, width: 0.18, height: 0.72, columns: 6,
                                cells: "00060a16233109534d56674b10456d9e633a174798c86b401c5d5d667a4f21533234525025726e76805827678f848f492a627770844c2d6f898596562f674244645a317b777e876231777db093563370b3f997543375839c975c357753557762367f767b886735808ebc995c3473f8ff915533748199995c33855759816a326b6268e487307baac1fa9c2d699b80964f")
    static let screens: [(name: String, base: Bool, cells: String)] = [
        ("base", true, "050607080a0b060c0d0e0f0c070c0f130f0b090d1316100c090e0f10120d0a0e0b0c0e0e0a111112130f0b111413140e0b101212130e0b111414150f0b110d0d11100c12121314100c121317150f0c12181d150f0c12131615100c120f0f12110c13121213110c13141815100c121d1c150f0c12131515100c130f1013110c12101112110c13141616100b111313140f"),
        ("sheriff", true, "0506080b0f13071b1c1f22170919233123140b1a2f3c25160d1f2123291a0e1b13141c1a0f2726292c201024302c311b112229272d1c12262f2d331f132419192320132a292b2e2213292b3b321f14273b51331e14282d35332114291d1e2822152a282a2d23142b2f3c332014284b4d311e14272c323320142b1f1f2b23142523244b2f132a384051351225342b331d"),
        ("dimmed", true, "05060708090b060c0d0e0f0c070c10130f0c090d1316100c090e0f10120e0a0e0b0b0e0e0a111112130f0b101313140e0b101212130e0b111414150f0b100d0d11100c12121314100c121317150f0c12171e150f0c12131615100c120f0f13110c12121313110c13151815100c121c1c15100c12131515100c130f1013110c12101112100b13151616100b111313140f"),
        ("harvest", false, "14171c1e1d201916141616181b16101b26231d17111314152019111213142021222524252225282c292a23262c2d2929282b3f2b2a2a311f2f3d2d2f2f362c32393c212520263c332325282e3a2e2c2e2e2d2f2f2c312e2e2f302a2b2d2e2f302a2c2d2e2f302b2c2e2e2d2b2a2c2c2d2d2c2728272b2c2b2d30332e302d2f2f2a322d3429212c3f4449212137444643"),
        ("build", false, "15181a2128341b1d202a313d161419141515142f1613141519201c14151619171515161619252c2c2d2d231515171718252222232324261c1f202123271d2832443f281e3a413f3b281f224a3d44281f21333e36291f21222324221f21222323181f22222324181f21283b3a191f21222324181f21222323182220212122171c2225261a171d2627241a17181819191a"),
        ("options", false, "0d0f0c0d0e0f101817140d0e0d1835120f0f0e1613171011100e101112121110101213141211121314151312131415161413151b18191513151817201514151817211615161e1a1b1615171e1a1b17161619182517161619181e17161824212117161a2e272817161929263c1716182b26271715192924251615161b18221615161918261514161e1a1b1514161c191a"),
    ]

    /// Those cells as a frame's pixels, each `scale` square, with padding at the end of a row.
    private func seen(_ cells: String, scale: Int = 5, dim: Double = 1) -> Bool {
        let v = SceneMark(aspect: 1, width: 1, height: 1, columns: 6, cells: cells).values!
        let w = 6 * scale, h = v.count / 6 * scale, row = w * 4 + 16
        var bytes = [UInt8](repeating: 0, count: row * h)
        for y in 0..<h { for x in 0..<w { for c in 0..<3 { bytes[y * row + x * 4 + c] = UInt8(v[y / scale * 6 + x / scale] * dim) } } }
        return bytes.withUnsafeBytes { Self.mark.matches($0, width: w, height: h, rowBytes: row) }
    }

    func testOnlyTheBaseMatches() {
        XCTAssertTrue(Self.mark.usable)
        for s in Self.screens {
            XCTAssertEqual(seen(s.cells), s.base, s.name)
            XCTAssertEqual(seen(s.cells, dim: 0.5), s.base, s.name)
        }
        XCTAssertFalse(seen(String(repeating: "40", count: 144)))   // one flat colour, a loading screen
        let few = [UInt8](repeating: 9, count: 8)
        XCTAssertFalse(few.withUnsafeBytes { Self.mark.matches($0, width: 60, height: 240, rowBytes: 240) })
    }

    /// The crosshair: found where it is drawn, a little off too, at two sizes; not a disc, a bare floor or a cut square.
    func testTheCrosshairIsARing() throws {
        func seen(_ h: Int, off: Double = 0, light: UInt8 = 120, _ drawn: (Double) -> Bool) throws -> Bool {
            let w = h * 1023 / 720
            let part = try XCTUnwrap(CrosshairMark.part(x: 0.5, y: 0.93, width: w, height: h))
            let row = part.side * 4 + 12, scale = Double(h) / 720
            var bytes = [UInt8](repeating: 40, count: row * part.side)
            for y in 0..<part.side {
                for x in 0..<part.side {
                    let dx = Double(x - part.side / 2) / scale - off, dy = Double(y - part.side / 2) / scale
                    if drawn((dx * dx + dy * dy).squareRoot()) { for c in 0..<3 { bytes[y * row + x * 4 + c] = light } }
                }
            }
            return bytes.withUnsafeBytes { CrosshairMark.matches($0, side: part.side, height: h, rowBytes: row) }
        }
        for h in [720, 1440] {
            XCTAssertTrue(try seen(h) { abs($0 - 22) < 2 })
            XCTAssertTrue(try seen(h, off: 4) { abs($0 - 22) < 2 })
            XCTAssertFalse(try seen(h, light: 50) { abs($0 - 22) < 2 })
            XCTAssertFalse(try seen(h) { $0 < 24 })
            XCTAssertFalse(try seen(h) { abs($0 - 14) < 2 })
            XCTAssertFalse(try seen(h) { _ in false })
        }
        XCTAssertNil(CrosshairMark.part(x: 0.01, y: 0.5, width: 1023, height: 720))
        XCTAssertNil(CrosshairMark.part(x: 0.5, y: 0.99, width: 1023, height: 720))
    }

    func testOnlyAPictureOfItsShapeIsJudged() {
        XCTAssertTrue(Self.mark.judges(width: 2880, height: 2028))
        XCTAssertFalse(Self.mark.judges(width: 2622, height: 1206))
        XCTAssertFalse(Self.mark.judges(width: 100, height: 0))
        XCTAssertEqual(Self.mark.pixels(height: 1000).width, 180)
        XCTAssertFalse(SceneMark(aspect: 1.4, width: 0.2, height: 0.7, columns: 6, cells: "0g").usable)
    }

    func testOneMissedFrameHidesNothing() {
        var w = SceneWatch()
        XCTAssertNil(w.on)
        let readings: [(Bool?, Bool?)] = [(false, nil), (false, nil), (true, true), (false, true), (true, true), (false, true),
                                          (false, false), (nil, false), (true, true), (nil, true), (nil, true), (nil, true), (nil, true),
                                          (nil, nil), (false, nil)]
        for (seen, on) in readings {
            w.observe(seen)
            XCTAssertEqual(w.on, on)
        }
    }

    /// Dismantle clicks once, as the finger lifts, where a building was just touched.
    func testASpotButtonClicksOnlyWhatWasTouched() {
        func at(_ x: Double, _ y: Double) -> TouchPoint { TouchPoint(x: x, y: y) }
        let view = TouchRect(x: 0, y: 0, width: 800, height: 400), stay = TouchRect(x: 700, y: 300, width: 80, height: 40)
        var t = TouchControls(), mixer = InputMixer(), time = 0.0
        let right = [MixerOutput.pointer(flags: Pointer.rightDown, data: 0), .pointer(flags: Pointer.rightUp, data: 0)]
        /// What reaches the game's buttons and keys while `body` runs and the clock goes on for a second.
        func sent(_ body: () -> Void = {}) -> [MixerOutput] {
            var out: [MixerOutput] = []
            func take() {
                out += mixer.touch(t.takeOutput()).outputs.filter {
                    switch $0 {
                    case .key, .pointer(flags: Pointer.leftDown, _), .pointer(flags: Pointer.leftUp, _), .pointer(flags: Pointer.rightDown, _),
                         .pointer(flags: Pointer.rightUp, _): true
                    default: false
                    }
                }
            }
            body(); take()
            for _ in 0..<20 { time += 0.05; t.tick(time: time); take() }
            return out
        }
        func placed(_ x: Double, _ y: Double) -> [TouchPointerEvent] {
            Pointer.clientFraction(x: x, y: y, width: view.width, height: view.height).map { [.place(x: $0.0, y: $0.1)] } ?? []
        }
        func start() {
            t = TouchControls(targets: [
                TouchTarget(id: "dismantle", kind: .button(.mouse(.right), .hold), frame: stay, forSpot: true),
                TouchTarget(id: "pointer", kind: .pointer(view: view), frame: view)])
            t.aimAhead = 0.91
            t.harvestButton = TouchRect(x: 0, y: 0.6, width: 0.1, height: 0.2)
            t.inBase = true
            _ = mixer.touch(t.takeOutput())
        }
        func touch(_ p: TouchPoint = TouchPoint(x: 300, y: 200)) { t.began(1, at: p, time: time); t.ended(1, time: time + 0.1) }
        func press() -> [MixerOutput] {
            sent { t.began(9, at: at(740, 320), time: time); t.ended(9, time: time + 0.1) }
        }
        start()
        XCTAssertEqual(press(), [])                      // nothing touched yet
        _ = sent { touch() }
        XCTAssertTrue(t.onSpot)
        XCTAssertEqual(sent { t.began(9, at: at(740, 320), time: time) }, [])   // not as it lands
        XCTAssertEqual(sent { t.ended(9, time: time) }, right)
        XCTAssertEqual(press(), [])                      // once
        // Slid off it, taken back, or one of the menu's three fingers.
        _ = sent { touch() }
        XCTAssertEqual(sent { t.began(9, at: at(740, 320), time: time); t.moved(9, at: at(740, 380), time: time); t.ended(9, time: time) }, [])
        XCTAssertEqual(sent { t.began(9, at: at(740, 320), time: time); t.cancelled(9, time: time) }, [])
        XCTAssertEqual(sent {
            for (n, x) in [(9, 740.0), (2, 400), (3, 500)] { t.began(n, at: at(x, 320), time: time) }
            for n in [9, 2, 3] { t.ended(n, time: time + 0.1) }
        }, [])
        // The picture zoomed or was flicked: another building may be under the pointer.
        _ = sent { touch() }
        _ = sent { t.began(1, at: at(300, 200), time: time); t.moved(1, at: at(300, 100), time: time + 0.05); t.ended(1, time: time + 0.1) }
        XCTAssertEqual(press(), [])
        _ = sent { touch() }
        _ = sent {
            t.began(1, at: at(300, 200), time: time); t.began(2, at: at(400, 200), time: time)
            t.moved(2, at: at(500, 200), time: time + 0.1); t.ended(1, time: time + 0.2); t.ended(2, time: time + 0.2)
        }
        XCTAssertEqual(press(), [])
        // The greyed harvest button, then a hold: in the base the next touch still moves the pointer.
        start()
        _ = sent { touch(at(40, 280)) }
        _ = sent { t.began(1, at: at(300, 200), time: time) }
        _ = sent { t.ended(1, time: time) }
        t.began(1, at: at(500, 100), time: time)
        XCTAssertEqual(t.takeOutput().events, placed(500, 100))
        t.ended(1, time: time)
        _ = sent()
        // Low in the picture the pointer stays under the finger in the base, and a new base wants a new touch.
        t.began(1, at: at(300, 396), time: time)
        XCTAssertEqual(t.takeOutput().events, placed(300, 396))
        t.ended(1, time: time)
        _ = sent()
        t.inBase = false; t.inBase = true
        XCTAssertEqual(press(), [])
    }

    /// The base coming back under a hold that sped a harvest up lets the right button go.
    func testTheBaseEndsAHold() {
        let view = TouchRect(x: 0, y: 0, width: 800, height: 400)
        var t = TouchControls(targets: [TouchTarget(id: "pointer", kind: .pointer(view: view), frame: view)])
        t.aimAhead = 0.91
        t.harvestButton = TouchRect(x: 0, y: 0.6, width: 0.1, height: 0.2)
        for (time, x, y) in [(0.0, 40.0, 280.0), (1, 400, 200)] {
            t.began(1, at: TouchPoint(x: x, y: y), time: time)
            t.ended(1, time: time + 0.1)
            t.tick(time: time + 0.2)
            t.tick(time: time + 0.4)
        }
        t.began(1, at: TouchPoint(x: 400, y: 200), time: 2)
        t.tick(time: 3)
        XCTAssertEqual(t.takeOutput().mouse, [.right])
        t.inBase = true
        t.tick(time: 4)
        XCTAssertEqual(t.takeOutput().mouse, [])
    }

    func testAHiddenControlTakesNoTouch() {
        var t = TouchControls(targets: [TouchTarget(id: "r", kind: .button(.key(0x52, []), .hold), frame: TouchRect(x: 0, y: 0, width: 40, height: 40))])
        t.hidden = ["r"]
        XCTAssertFalse(t.began(1, at: TouchPoint(x: 20, y: 20), time: 0))
        t.hidden = []
        XCTAssertTrue(t.began(1, at: TouchPoint(x: 20, y: 20), time: 0))
    }
}
