// SPDX-License-Identifier: GPL-3.0-or-later
import HostIOKit
import XCTest
@testable import PlayportKit

/// Phase 4's presets and control kinds (PLA-13;
/// TouchKeyboardMouse.dc.html, TouchPointer.dc.html).
final class TouchLayoutsTests: XCTestCase {
    func testThePresetsRoundTripAndAreUsable() throws {
        for l in [ControlLayout.keyboardMouse(), .pointClick(), .moveAim()] {
            XCTAssertNil(l.problem)
            XCTAssertEqual(l.version, ControlLayout.currentVersion)
            let data = try JSONEncoder().encode(l)
            XCTAssertEqual(try JSONDecoder().decode(ControlLayout.self, from: data), l)
            XCTAssertFalse(l.controls.contains { $0.actions.contains(.playport(.menu)) })   // the menu is a three-finger tap
            XCTAssertEqual(l.controls.filter { $0.actions == [.playport(.keyboard)] }.map(\.id), ["keyboard"])
        }
        let kbm = ControlLayout.keyboardMouse()
        XCTAssertEqual(kbm.controls.map(\.id), ["look", "esc", "tab", "keyboard", "1", "2", "3", "4", "move", "use", "reload", "jump", "fire"])
        func actions(_ id: String, in l: ControlLayout) -> [InputAction]? { l.control(id)?.actions }
        XCTAssertEqual(actions("move", in: kbm), [.key(0x57, []), .key(0x53, []), .key(0x41, []), .key(0x44, [])])
        XCTAssertEqual(kbm.control("move")?.kind, .stick)
        XCTAssertNotNil(kbm.control("move")?.floatingZone)
        XCTAssertEqual(kbm.control("look")?.kind, .lookArea)
        XCTAssertEqual(actions("look", in: kbm), [.mouse(.move)])
        XCTAssertEqual(actions("fire", in: kbm), [.mouse(.left)])
        XCTAssertEqual(actions("jump", in: kbm), [.key(0x20, [])])
        XCTAssertEqual(actions("reload", in: kbm), [.key(0x52, [])])
        XCTAssertEqual(actions("use", in: kbm), [.key(0x45, [])])
        XCTAssertEqual(actions("esc", in: kbm), [.key(0x1B, [])])
        XCTAssertEqual(actions("tab", in: kbm), [.key(0x09, [])])
        XCTAssertEqual(["1", "2", "3", "4"].compactMap { actions($0, in: kbm) }, [[.key(0x31, [])], [.key(0x32, [])], [.key(0x33, [])], [.key(0x34, [])]])
        XCTAssertFalse(kbm.controls.contains { $0.actions.contains(.mouse(.right)) })   // no Aim: gyro aims by itself

        let pc = ControlLayout.pointClick()
        XCTAssertEqual(pc.controls.map(\.id), ["pointer", "mode", "rightClick", "hover", "scroll", "keyboard", "esc"])
        XCTAssertEqual(pc.control("pointer")?.kind, .pointer)
        XCTAssertEqual(actions("pointer", in: pc), [.mouse(.left)])
        XCTAssertEqual(["mode", "rightClick", "hover", "scroll"].map { pc.control($0)?.tool }, [.trackpad, .rightClick, .hover, .scroll])
        XCTAssertEqual(actions("esc", in: pc), [.key(0x1B, [])])

        let ma = ControlLayout.moveAim()
        XCTAssertEqual(ma.controls.map(\.id), ["pointer", "move", "keyboard", "pause"])
        XCTAssertEqual(actions("move", in: ma), [.key(0x57, []), .key(0x53, []), .key(0x41, []), .key(0x44, [])])
        XCTAssertNotNil(ma.control("move")?.floatingZone)
        XCTAssertEqual(actions("pause", in: ma), [.key(0x1B, [])])
        XCTAssertNil(ma.controls.first { $0.tool != nil })   // always tap to click: no switch, no side bar
        XCTAssertNil(ma.control("pointer")?.aimAhead)        // a title's own (BALL x PIT's), not every game's

        XCTAssertEqual(OnScreenLayout.allCases, [.off, .gamepad, .keyboardMouse, .pointClick, .moveAim])
        XCTAssertEqual(OnScreenLayout.moveAim.title, "Move & aim")
        XCTAssertEqual(OnScreenLayout.moveAim.layout(dpad: .on, rightStick: .below), ma)
        XCTAssertEqual(OnScreenLayout.allCases.filter { ControlsState(layout: $0, visible: true, opacity: 1).aimsByTouch }, [.moveAim])
        XCTAssertEqual(OnScreenLayout.keyboardMouse.title, "Keyboard & mouse")
        XCTAssertEqual(OnScreenLayout.pointClick.title, "Point & click")
        XCTAssertEqual(OnScreenLayout.keyboardMouse.layout(dpad: .on, rightStick: .below), kbm)   // the Gamepad options do not apply
        XCTAssertEqual(OnScreenLayout.pointClick.layout(dpad: .on, rightStick: .below), pc)
        XCTAssertEqual(try JSONDecoder().decode(GameControls.self, from: Data(#"{"layout":"pointClick"}"#.utf8)).layout, .pointClick)
    }

    /// On every iPhone: the surfaces fill the safe area, every other control is inside it, none overlap,
    /// and the WASD zone keeps its gap to them.
    func testThePresetsFitEveryScreen() throws {
        let shipped = try CompatDefaults.load(directory: CompatDefaultsTests.shipped)
        let ballXPit = try XCTUnwrap(shipped.entry(for: "app-2062430")?.layouts[.moveAim])
        XCTAssertEqual(ballXPit.control("pointer")?.aimAhead, 0.91)
        func inside(_ r: TouchRect, _ a: TouchRect) -> Bool {
            r.x >= a.x - 1e-9 && r.y >= a.y - 1e-9 && r.x + r.width <= a.x + a.width + 1e-9 && r.y + r.height <= a.y + a.height + 1e-9
        }
        // And a foldable's: the inner screen, half of it, and the cover (WindowLayoutTests' sizes).
        let foldable = [("inner", 951.0, 669.0), ("half", 469, 669), ("cover", 610, 426)]
            .map { (name: $0.0, width: $0.1, height: $0.2, insets: ControlInsets(bottom: 34)) }
        for s in ControlLayoutTests.screens + foldable {
            for (name, layout) in [("Keyboard & mouse", ControlLayout.keyboardMouse()), ("Point & click", .pointClick()),
                                   ("Move & aim", .moveAim()), ("BALL x PIT", ballXPit)] {
                let what = "\(name), \(s.name)"
                let area = s.insets.area(width: s.width, height: s.height)
                let targets = layout.targets(width: s.width, height: s.height, insets: s.insets)
                var zones: [TouchRect] = [], fixed: [TouchTarget] = []
                for t in targets {
                    switch t.kind {
                    case .look:
                        XCTAssertEqual(t.frame, area, what)
                    case .pointer(let view):
                        XCTAssertEqual(t.frame, area, what)
                        XCTAssertEqual(view, TouchRect(x: 0, y: 0, width: s.width, height: s.height), what)
                    case .keyStick(_, let zone?):
                        XCTAssertTrue(inside(zone, area), "\(what): \(t.id)'s zone")
                        XCTAssertTrue(zone.contains(t.frame.center), "\(what): \(t.id) rests in its zone")
                        zones.append(zone)
                    default:
                        XCTAssertTrue(inside(t.frame, area), "\(what): \(t.id) \(t.frame) is outside \(area)")
                        fixed.append(t)
                    }
                }
                // Whole and out of an iPhone Duo's rounded corners: BALL x PIT's at the side edge, the preset's off it.
                if layout.control("move")?.label == "Move", layout.control("pause") != nil {
                    let own = layout == ballXPit
                    for t in fixed {
                        if own, ["slower", "rearrange", "dismantle"].contains(t.id) { continue }   // beside another
                        if own {
                            XCTAssertEqual(area.maxX - t.frame.maxX, 12, accuracy: 1e-9, "\(what): \(t.id) is not at the side")
                        } else {
                            XCTAssertGreaterThanOrEqual(min(t.frame.x, s.width - t.frame.x - t.frame.width), 40, "\(what): \(t.id) is at the side")
                        }
                        XCTAssertGreaterThanOrEqual(t.frame.y, own ? 60 : 20, "\(what): \(t.id) is at the top")
                    }
                }
                if let rotate = fixed.first(where: { $0.id == "rotate" }), let auto = fixed.first(where: { $0.id == "auto" }) {
                    XCTAssertGreaterThanOrEqual(auto.frame.y - rotate.frame.maxY, 20, "\(what): a thumb on Auto can press R")
                }
                if let dismantle = fixed.first(where: { $0.id == "dismantle" }) {
                    for t in fixed where t.id != "dismantle" {
                        XCTAssertGreaterThanOrEqual(ControlLayoutTests.gap(t.frame, dismantle.frame), 16, "\(what): a finger on \(t.id) can dismantle")
                    }
                }
                for (i, t) in fixed.enumerated() {
                    for z in zones { XCTAssertGreaterThanOrEqual(ControlLayoutTests.gap(t.frame, z), 12, "\(what): \(t.id) is near the zone") }
                    for u in fixed[(i + 1)...] { XCTAssertFalse(ControlLayoutTests.overlap(t.frame, u.frame), "\(what): \(t.id) and \(u.id) overlap") }
                }
            }
        }
    }

    /// The Keyboard & mouse layout played through TouchControls: WASD in its zone, the look area anywhere
    /// free, Fire on its button; Point & click's tools over its surface.
    func testThePresetsPlayThroughTheTouchMachines() {
        let insets = ControlInsets(left: 62, bottom: 21, right: 62)
        let targets = ControlLayout.keyboardMouse().targets(width: 874, height: 402, insets: insets)
        var t = TouchControls(targets: targets)
        func owner(_ x: Double, _ y: Double) -> String? { t.target(at: TouchPoint(x: x, y: y)).map { targets[$0].id } }
        XCTAssertEqual(owner(100, 350), "move")
        XCTAssertEqual(owner(437, 200), "look")
        XCTAssertNil(owner(30, 200))   // under the island
        let fire = targets.first { $0.id == "fire" }!.frame.center
        XCTAssertEqual(owner(fire.x, fire.y), "fire")
        XCTAssertTrue(t.began(1, at: TouchPoint(x: 150, y: 330), time: 0))
        t.moved(1, at: TouchPoint(x: 150, y: 270), time: 0.1)
        XCTAssertTrue(t.began(2, at: TouchPoint(x: 437, y: 200), time: 0))
        t.moved(2, at: TouchPoint(x: 447, y: 200), time: 0.1)
        XCTAssertTrue(t.began(3, at: fire, time: 0.1))
        let out = t.takeOutput()
        XCTAssertEqual(out.keys, [.key(0x57, [])])
        XCTAssertEqual(out.mouse, [.left])
        XCTAssertEqual(out.events, [.move(dx: 30, dy: 0)])

        let pc = ControlLayout.pointClick().targets(width: 874, height: 402, insets: insets)
        var u = TouchControls(targets: pc)
        let hover = pc.first { $0.id == "hover" }!.frame.center
        XCTAssertTrue(u.began(1, at: hover, time: 0))
        u.ended(1, time: 0.05)
        XCTAssertEqual(u.tool, .hover)
        XCTAssertEqual(u.held, ["hover"])
        XCTAssertEqual(pc[u.target(at: TouchPoint(x: 437, y: 201))!].id, "pointer")
    }

    func testTheNewKindsAreCheckedAsTheyAreRead() {
        func decode(_ controls: String, version: Int = ControlLayout.currentVersion) -> ControlLayout? {
            try? JSONDecoder().decode(ControlLayout.self, from: Data(#"{"version":\#(version),"controls":[\#(controls)]}"#.utf8))
        }
        let place = #""anchor":"center","x":0,"y":0,"width":50,"height":50"#
        XCTAssertEqual(decode(#"{"id":"l","kind":"lookArea","actions":["mouse:move"],\#(place)}"#)?.controls.first?.kind, .lookArea)
        XCTAssertEqual(decode(#"{"id":"p","kind":"pointer","actions":["mouse:left"],\#(place)}"#)?.controls.first?.kind, .pointer)
        XCTAssertEqual(decode(#"{"id":"t","kind":"tool","tool":"hover","actions":[],\#(place)}"#)?.controls.first?.tool, .hover)
        XCTAssertEqual(decode(#"{"id":"w","kind":"stick","actions":["key:0x57","key:0x53","key:0x41","key:0x44"],\#(place)}"#)?
            .controls.first?.actions.count, 4)
        XCTAssertNil(decode(#"{"id":"l","kind":"lookArea","actions":["mouse:left"],\#(place)}"#))
        XCTAssertNil(decode(#"{"id":"p","kind":"pointer","actions":["mouse:move"],\#(place)}"#))
        XCTAssertEqual(decode(#"{"id":"p","kind":"pointer","actions":["mouse:left"],"aimAhead":0.9,\#(place)}"#)?.controls.first?.aimAhead, 0.9)
        XCTAssertNil(decode(#"{"id":"p","kind":"pointer","actions":["mouse:left"],"aimAhead":1,\#(place)}"#))
        XCTAssertNil(decode(#"{"id":"b","actions":["key:0x20"],"aimAhead":0.9,\#(place)}"#))
        let harvest = #""harvestButton":{"x":0,"y":0.6,"width":0.1,"height":0.2}"#
        XCTAssertEqual(decode(#"{"id":"p","kind":"pointer","actions":["mouse:left"],"aimAhead":0.9,\#(harvest),\#(place)}"#)?.controls.first?.harvestButton,
                       TouchRect(x: 0, y: 0.6, width: 0.1, height: 0.2))
        XCTAssertNil(decode(#"{"id":"p","kind":"pointer","actions":["mouse:left"],\#(harvest),\#(place)}"#))
        let done = #""harvestDone":{"x":0.4,"y":0.6,"width":0.2,"height":0.2}"#
        XCTAssertNotNil(decode(#"{"id":"p","kind":"pointer","actions":["mouse:left"],"aimAhead":0.9,\#(harvest),\#(done),\#(place)}"#))
        XCTAssertNil(decode(#"{"id":"p","kind":"pointer","actions":["mouse:left"],"aimAhead":0.9,\#(done),\#(place)}"#))
        XCTAssertNil(decode(#"{"id":"t","kind":"tool","actions":[],\#(place)}"#))                    // which tool
        XCTAssertNil(decode(#"{"id":"t","kind":"tool","tool":"scroll","actions":["key:0x20"],\#(place)}"#))
        XCTAssertNil(decode(#"{"id":"b","tool":"scroll","actions":["key:0x20"],\#(place)}"#))         // a tool on a button
        XCTAssertNil(decode(#"{"id":"t","kind":"tool","tool":"zoom","actions":[],\#(place)}"#))
        XCTAssertNil(decode(#"{"id":"w","kind":"stick","actions":["pad:leftStick","key:0x53","key:0x41","key:0x44"],\#(place)}"#))
        XCTAssertNil(decode(#"{"id":"w","kind":"stick","actions":["key:0x57","key:0x53"],\#(place)}"#))
        // The format grew: a version 2 layout is refused, so the preset is used.
        XCTAssertNil(decode(#"{"id":"j","actions":["key:0x20"],\#(place)}"#, version: 2))
    }

    /// A surface's size larger than the safe area is cut to it (any control's is).
    func testAControlLargerThanTheSafeAreaIsCutToIt() {
        let c = Control(id: "look", kind: .lookArea, actions: [.mouse(.move)], label: "Look", anchor: .center, x: 0, y: 0,
                        width: 4000, height: 4000)
        let insets = ControlInsets(left: 62, bottom: 21, right: 62)
        XCTAssertEqual(c.frame(width: 874, height: 402, insets: insets), TouchRect(x: 62, y: 0, width: 750, height: 381))
    }
}
