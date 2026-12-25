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
                                          (false, false), (true, true), (nil, nil), (false, nil)]
        for (seen, on) in readings {
            w.observe(seen)
            XCTAssertEqual(w.on, on)
        }
    }

    /// Move is Shift held around a click where the pointer is, and a control that is not shown takes no touch.
    func testAButtonHoldsShiftAroundItsClick() {
        let move = TouchTarget(id: "move", kind: .button(.mouse(.left), .hold), frame: TouchRect(x: 0, y: 0, width: 40, height: 40),
                               with: .key(0x10, []))
        var t = TouchControls(targets: [move]), mixer = InputMixer()
        t.hidden = ["move"]
        XCTAssertFalse(t.began(1, at: TouchPoint(x: 20, y: 20), time: 0))
        t.hidden = []
        XCTAssertTrue(t.began(1, at: TouchPoint(x: 20, y: 20), time: 0))
        XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, [.key(0x10, down: true), .pointer(flags: Pointer.leftDown, data: 0)])
        t.hidden = ["move"]   // it goes under the finger: the lift still lets go
        t.ended(1, time: 0.1)
        XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, [.pointer(flags: Pointer.leftUp, data: 0), .key(0x10, down: false)])
    }
}
