// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import HostIOKit

/// Phase 4's touch machines (PLA-13): the
/// Keyboard & mouse layout's look area and WASD stick, and Point & click's
/// pointer surface and its side-bar tools.
final class TouchPointerTests: XCTestCase {
    func p(_ x: Double, _ y: Double) -> TouchPoint { TouchPoint(x: x, y: y) }

    let fire = TouchTarget(id: "fire", kind: .button(.mouse(.left), .hold), frame: TouchRect(x: 700, y: 300, width: 60, height: 60))
    let look = TouchTarget(id: "look", kind: .look, frame: TouchRect(x: 0, y: 0, width: 800, height: 400))

    func testDraggingTheLookAreaMovesTheMouse() {
        var t = TouchControls(targets: [look, fire])
        t.lookScale = 3
        // A control on the look area is hit first; the rest of it is the look area's.
        XCTAssertEqual(t.target(at: p(710, 310)), 1)
        XCTAssertEqual(t.target(at: p(300, 200)), 0)
        XCTAssertTrue(t.began(1, at: p(300, 200), time: 0))
        XCTAssertEqual(t.takeOutput().events, [])
        t.moved(1, at: p(310, 195), time: 0.016)
        XCTAssertEqual(t.takeOutput().events, [.move(dx: 30, dy: -15)])
        XCTAssertEqual(t.takeOutput().events, [])   // taken once
        // Under a count is carried to the next move, not lost.
        t.moved(1, at: p(310.2, 195), time: 0.032)
        XCTAssertEqual(t.takeOutput().events, [])
        t.moved(1, at: p(310.4, 195), time: 0.048)
        XCTAssertEqual(t.takeOutput().events, [.move(dx: 1, dy: 0)])
        // It holds nothing: the output's state is empty, the look area drawn as held.
        XCTAssertEqual(t.output, TouchOutput())
        XCTAssertEqual(t.held, ["look"])
        // Fire with the other thumb while looking.
        XCTAssertTrue(t.began(2, at: p(710, 310), time: 0.05))
        t.moved(1, at: p(300.4, 205), time: 0.06)
        let out = t.takeOutput()
        XCTAssertEqual(out.mouse, [.left])
        XCTAssertEqual(out.events, [.move(dx: -29, dy: 30)])   // -30 + the 0.2 carried: -29, -0.8 carried
        // Two fingers on the look area both look.
        XCTAssertTrue(t.began(3, at: p(100, 100), time: 0.07))
        t.moved(3, at: p(100, 110), time: 0.08)
        t.moved(1, at: p(310.4, 205), time: 0.08)
        XCTAssertEqual(t.takeOutput().events, [.move(dx: 0, dy: 30), .move(dx: 29, dy: 0)])   // 30 - 0.8
        // Where the fingers looking are now, in the order they went down (the view rings each).
        XCTAssertEqual(t.points(on: "look"), [p(310.4, 205), p(100, 110)])
        XCTAssertEqual(t.points(on: "fire"), [p(710, 310)])
        t.ended(2, time: 0.09)
        XCTAssertEqual(t.points(on: "fire"), [])
        t.ended(1, time: 0.1)
        t.ended(3, time: 0.1)
        t.moved(1, at: p(0, 0), time: 0.2)   // a lifted finger moves nothing
        XCTAssertEqual(t.takeOutput().events, [])
        XCTAssertEqual(t.points(on: "look"), [])
    }
}

extension TouchPointerTests {
    static let wasd: [InputAction] = [.key(0x57, []), .key(0x53, []), .key(0x41, []), .key(0x44, [])]
    var stick: TouchTarget {
        TouchTarget(id: "move", kind: .keyStick(Self.wasd, zone: TouchRect(x: 0, y: 200, width: 210, height: 126)),
                    frame: TouchRect(x: 53, y: 211, width: 104, height: 104))
    }

    /// W A S D from a floating stick: a direction holds its key from half the radius until under 0.4 of it.
    func testTheWasdStickHoldsKeysWithHysteresis() {
        var t = TouchControls(targets: [look, stick])
        // Its zone is taken before the look area under it.
        XCTAssertEqual(t.target(at: p(100, 300)), 1)
        XCTAssertTrue(t.began(1, at: p(100, 300), time: 0))
        XCTAssertEqual(t.output.keys, [])
        t.moved(1, at: p(100, 275), time: 0.05)   // 25 of 52 up: under half
        XCTAssertEqual(t.output.keys, [])
        t.moved(1, at: p(100, 274), time: 0.06)   // 26: half
        XCTAssertEqual(t.output.keys, [.key(0x57, [])])
        t.moved(1, at: p(100, 280), time: 0.07)   // 20 (0.38): under the release point
        XCTAssertEqual(t.output.keys, [])
        t.moved(1, at: p(100, 274), time: 0.08)
        t.moved(1, at: p(100, 279), time: 0.09)   // 21 (0.40): still held
        XCTAssertEqual(t.output.keys, [.key(0x57, [])])
        XCTAssertEqual(t.stick("move")?.origin, p(100, 300))
        // Down and right at once, past the edge: S and D.
        t.moved(1, at: p(200, 400), time: 0.1)
        XCTAssertEqual(t.output.keys, [.key(0x53, []), .key(0x44, [])])
        t.moved(1, at: p(40, 300), time: 0.11)
        XCTAssertEqual(t.output.keys, [.key(0x41, [])])
        XCTAssertEqual(t.output.pad, PadInput())   // no pad stick
        XCTAssertEqual(t.held, ["move"])
        t.ended(1, time: 0.2)
        XCTAssertEqual(t.output.keys, [])
        // A double tap is no thumb button: a key stick has none.
        t.began(2, at: p(100, 300), time: 0.25)
        XCTAssertEqual(t.output, TouchOutput())
    }
}

/// Point & click: the pointer surface over the safe area of an 874 × 402 view, and the side bar's tools.
extension TouchPointerTests {
    var pointerTargets: [TouchTarget] {
        let view = TouchRect(x: 0, y: 0, width: 874, height: 402)
        return [
            TouchTarget(id: "pointer", kind: .pointer(view: view), frame: TouchRect(x: 62, y: 0, width: 750, height: 381)),
            TouchTarget(id: "right", kind: .tool(.rightClick), frame: TouchRect(x: 70, y: 70, width: 44, height: 44)),
            TouchTarget(id: "hover", kind: .tool(.hover), frame: TouchRect(x: 70, y: 122, width: 44, height: 44)),
            TouchTarget(id: "scroll", kind: .tool(.scroll), frame: TouchRect(x: 70, y: 174, width: 44, height: 44)),
            TouchTarget(id: "mode", kind: .tool(.trackpad), frame: TouchRect(x: 600, y: 8, width: 200, height: 36)),
        ]
    }

    func tap(_ t: inout TouchControls, _ touch: Int, _ x: Double, _ y: Double, at time: Double) {
        XCTAssertTrue(t.began(touch, at: p(x, y), time: time))
        t.ended(touch, time: time + 0.05)
    }

    /// Tap to click: the left button goes down where the finger lands, follows it and comes up as it lifts;
    /// the magnifier shows the point under the finger while it is down.
    func testATapClicksWhereTheFingerIs() {
        var t = TouchControls(targets: pointerTargets)
        XCTAssertEqual(t.target(at: p(92, 92)), 1)   // a tool on the surface is hit first
        XCTAssertEqual(t.target(at: p(437, 201)), 0)
        XCTAssertNil(t.target(at: p(30, 201)))        // under the island: no control's
        XCTAssertFalse(t.trackpad)
        XCTAssertTrue(t.began(1, at: p(437, 201), time: 0))
        XCTAssertEqual(t.magnifier, p(437, 201))
        var out = t.takeOutput()
        XCTAssertEqual(out.events, [.place(x: 32768, y: 32768)])   // the middle of the client area
        XCTAssertEqual(out.mouse, [.left])
        t.moved(1, at: p(218.5, 100.5), time: 0.1)                  // dragged to a quarter
        out = t.takeOutput()
        XCTAssertEqual(out.events, [.place(x: 16384, y: 16384)])
        XCTAssertEqual(out.mouse, [.left])
        XCTAssertEqual(t.magnifier, p(218.5, 100.5))
        t.ended(1, time: 0.2)
        out = t.takeOutput()
        XCTAssertEqual(out.events, [])
        XCTAssertEqual(out.mouse, [])
        XCTAssertNil(t.magnifier)
        // Only the first finger on the surface points; a second one does nothing.
        XCTAssertTrue(t.began(2, at: p(437, 201), time: 1))
        XCTAssertTrue(t.began(3, at: p(600, 300), time: 1))
        t.moved(3, at: p(610, 300), time: 1.1)
        XCTAssertEqual(t.takeOutput().events, [.place(x: 32768, y: 32768)])
        XCTAssertEqual(t.magnifier, p(437, 201))
        t.ended(2, time: 1.2)
        XCTAssertEqual(t.output.mouse, [])
        XCTAssertNil(t.magnifier)
    }

    /// Hover moves the pointer without a button until it is tapped off; right click is for one click;
    /// the three take turns.
    func testHoverAndRightClickTools() {
        var t = TouchControls(targets: pointerTargets)
        tap(&t, 1, 92, 144, at: 0)
        XCTAssertEqual(t.tool, .hover)
        XCTAssertEqual(t.held, ["hover"])
        XCTAssertTrue(t.began(2, at: p(437, 201), time: 1))
        t.moved(2, at: p(218.5, 100.5), time: 1.1)
        var out = t.takeOutput()
        XCTAssertEqual(out.events, [.place(x: 32768, y: 32768), .place(x: 16384, y: 16384)])
        XCTAssertEqual(out.mouse, [])
        XCTAssertEqual(t.magnifier, p(218.5, 100.5))
        t.ended(2, time: 1.2)
        XCTAssertEqual(t.tool, .hover)   // it stays on
        // Right click takes over from hover, for one press.
        tap(&t, 3, 92, 92, at: 2)
        XCTAssertEqual(t.tool, .rightClick)
        XCTAssertEqual(t.held, ["right"])
        XCTAssertTrue(t.began(4, at: p(437, 201), time: 3))
        out = t.takeOutput()
        XCTAssertEqual(out.events, [.place(x: 32768, y: 32768)])
        XCTAssertEqual(out.mouse, [.right])
        t.ended(4, time: 3.1)
        XCTAssertEqual(t.output.mouse, [])
        XCTAssertNil(t.tool)
        XCTAssertTrue(t.began(5, at: p(437, 201), time: 4))
        XCTAssertEqual(t.output.mouse, [.left])
        t.ended(5, time: 4.1)
        // A tool tapped again is off.
        tap(&t, 6, 92, 144, at: 5)
        tap(&t, 7, 92, 144, at: 6)
        XCTAssertNil(t.tool)
        XCTAssertEqual(t.held, [])
    }

    /// Scroll: a drag turns the wheel a notch each `scrollStep` points, the content following the finger
    /// (down: the wheel toward the top, +); the pointer goes where it landed first, and nothing clicks.
    func testScrollTurnsTheWheel() {
        var t = TouchControls(targets: pointerTargets)
        t.scrollStep = 20
        tap(&t, 1, 92, 196, at: 0)
        XCTAssertEqual(t.tool, .scroll)
        XCTAssertTrue(t.began(2, at: p(437, 201), time: 1))
        XCTAssertEqual(t.takeOutput().events, [.place(x: 32768, y: 32768)])
        XCTAssertNil(t.magnifier)
        t.moved(2, at: p(437, 246), time: 1.1)   // 45 down: two notches, 5 carried
        XCTAssertEqual(t.takeOutput().events, [.wheel(2)])
        t.moved(2, at: p(440, 216), time: 1.2)   // 30 up: -25, one notch back
        var out = t.takeOutput()
        XCTAssertEqual(out.events, [.wheel(-1)])
        XCTAssertEqual(out.mouse, [])
        t.ended(2, time: 1.3)
        out = t.takeOutput()
        XCTAssertEqual(out, TouchOutput())
        XCTAssertEqual(t.tool, .scroll)
    }

    /// Trackpad: a drag moves the pointer by `trackpadScale` counts a point, a short still tap clicks
    /// where it is (right with the right-click tool), and there is no magnifier.
    func testTrackpadMovesAndTapsClick() {
        var t = TouchControls(targets: pointerTargets)
        t.trackpadScale = 2
        tap(&t, 1, 700, 20, at: 0)
        XCTAssertTrue(t.trackpad)
        XCTAssertEqual(t.held, ["mode"])
        XCTAssertTrue(t.began(2, at: p(400, 200), time: 1))
        t.moved(2, at: p(420, 190), time: 1.1)
        var out = t.takeOutput()
        XCTAssertEqual(out.events, [.move(dx: 40, dy: -20)])
        XCTAssertEqual(out.mouse, [])
        XCTAssertNil(t.magnifier)
        t.ended(2, time: 1.2)
        XCTAssertEqual(t.takeOutput().events, [])   // a drag is no tap
        // A short tap that barely moves clicks once, as one event.
        XCTAssertTrue(t.began(3, at: p(400, 200), time: 2))
        t.moved(3, at: p(403, 200), time: 2.05)
        t.ended(3, time: 2.1)
        XCTAssertEqual(t.takeOutput().events, [.move(dx: 6, dy: 0), .click(.left)])
        // Too long a press is no tap.
        XCTAssertTrue(t.began(4, at: p(400, 200), time: 3))
        t.ended(4, time: 3.5)
        XCTAssertEqual(t.takeOutput().events, [])
        // Right click: the next tap is the right button, then it is off.
        tap(&t, 5, 92, 92, at: 4)
        tap(&t, 6, 400, 200, at: 5)
        XCTAssertEqual(t.takeOutput().events, [.click(.right)])
        XCTAssertNil(t.tool)
        // Hover: taps do not click.
        tap(&t, 7, 92, 144, at: 6)
        tap(&t, 8, 400, 200, at: 7)
        XCTAssertEqual(t.takeOutput().events, [])
        // Scroll on the trackpad turns the wheel and moves nothing.
        tap(&t, 9, 92, 196, at: 8)
        XCTAssertTrue(t.began(10, at: p(400, 200), time: 9))
        t.moved(10, at: p(410, 160), time: 9.1)
        XCTAssertEqual(t.takeOutput().events, [.wheel(-2)])
        t.ended(10, time: 9.2)
        // The mode tool back: tap to click.
        tap(&t, 11, 700, 20, at: 10)
        XCTAssertFalse(t.trackpad)
    }

    /// A cancelled finger (the three-finger tap) clicks nothing and flips no tool; release-all lets go
    /// of the button and turns the tools off, keeping the trackpad mode, a preference.
    func testCancelAndReleaseAllCoverThePointer() {
        var t = TouchControls(targets: pointerTargets)
        XCTAssertTrue(t.began(1, at: p(92, 92), time: 0))
        t.cancelled(1, time: 0.05)
        XCTAssertNil(t.tool)
        XCTAssertTrue(t.began(2, at: p(700, 20), time: 0.1))
        t.cancelled(2, time: 0.15)
        XCTAssertFalse(t.trackpad)
        // Right armed; a press with it taken back leaves it armed and the button up.
        tap(&t, 3, 92, 92, at: 1)
        XCTAssertTrue(t.began(4, at: p(437, 201), time: 2))
        XCTAssertEqual(t.output.mouse, [.right])
        t.cancelled(4, time: 2.05)
        let out = t.takeOutput()
        XCTAssertEqual(out.events, [.place(x: 32768, y: 32768)])
        XCTAssertEqual(out.mouse, [])
        XCTAssertEqual(t.tool, .rightClick)
        // On the trackpad a cancelled tap clicks nothing.
        tap(&t, 5, 700, 20, at: 3)
        XCTAssertTrue(t.began(6, at: p(437, 201), time: 4))
        t.cancelled(6, time: 4.05)
        XCTAssertEqual(t.takeOutput().events, [])
        XCTAssertEqual(t.tool, .rightClick)
        // Release-all with a finger down and a tool on.
        tap(&t, 7, 700, 20, at: 5)   // back to tap to click
        tap(&t, 8, 92, 144, at: 6)   // hover
        tap(&t, 9, 92, 144, at: 7)   // off
        XCTAssertTrue(t.began(10, at: p(437, 201), time: 8))
        t.moved(10, at: p(440, 201), time: 8.1)
        t.releaseAll()
        XCTAssertEqual(t.takeOutput(), TouchOutput())
        XCTAssertNil(t.magnifier)
        tap(&t, 11, 700, 20, at: 9)
        tap(&t, 12, 92, 196, at: 10)
        t.releaseAll()
        XCTAssertNil(t.tool)
        XCTAssertTrue(t.trackpad)
        XCTAssertEqual(t.held, ["mode"])
    }
}

/// The surfaces' events through InputMixer, and release-all of the new holds.
extension TouchPointerTests {
    func testTheMixerSendsTheEventsInOrderBeforeTheHolds() {
        var mixer = InputMixer()
        var t = TouchControls(targets: pointerTargets)
        _ = mixer.touch(t.takeOutput())
        // Tap to click: the pointer goes there, then the button goes down; it comes up after the last place.
        t.began(1, at: p(437, 201), time: 0)
        XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, [.place(x: 32768, y: 32768), .pointer(flags: Pointer.leftDown, data: 0)])
        t.moved(1, at: p(218.5, 100.5), time: 0.1)
        t.ended(1, time: 0.2)
        XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, [.place(x: 16384, y: 16384), .pointer(flags: Pointer.leftUp, data: 0)])
        // A trackpad tap is a click, down and up at once; motion is a move.
        var e = TouchOutput()
        e.events = [.move(dx: 4, dy: -2), .click(.left), .click(.right), .wheel(2), .wheel(-1)]
        XCTAssertEqual(mixer.touch(e).outputs, [
            .move(dx: 4, dy: -2),
            .pointer(flags: Pointer.leftDown, data: 0), .pointer(flags: Pointer.leftUp, data: 0),
            .pointer(flags: Pointer.rightDown, data: 0), .pointer(flags: Pointer.rightUp, data: 0),
            .pointer(flags: Pointer.wheel, data: 240), .pointer(flags: Pointer.wheel, data: UInt32(bitPattern: -120)),
        ])
        XCTAssertEqual(mixer.touch(TouchOutput()).outputs, [])
        // A click on a button already held by the controls leaves it held.
        var held = TouchOutput()
        held.mouse = [.left]
        XCTAssertEqual(mixer.touch(held).outputs, [.pointer(flags: Pointer.leftDown, data: 0)])
        held.events = [.click(.left)]
        XCTAssertEqual(mixer.touch(held).outputs, [])
    }

    /// The in-game menu opens with a finger on the pointer, one on the WASD stick and one looking:
    /// the button and the key come up, and nothing moves after.
    func testReleaseAllLetsGoOfTheNewHolds() {
        var t = TouchControls(targets: [look, stick])
        var mixer = InputMixer()
        _ = mixer.touch(t.takeOutput())
        t.began(1, at: p(100, 300), time: 0)
        t.moved(1, at: p(100, 240), time: 0.1)
        t.began(2, at: p(400, 100), time: 0)
        t.moved(2, at: p(410, 100), time: 0.1)
        XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, [.move(dx: 30, dy: 0), .key(0x57, down: true)])
        t.moved(2, at: p(420, 100), time: 0.2)
        t.releaseAll()
        XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, [.key(0x57, down: false)])
        t.moved(2, at: p(430, 100), time: 0.3)
        t.moved(1, at: p(100, 200), time: 0.3)
        XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, [])

        var u = TouchControls(targets: pointerTargets)
        u.began(1, at: p(437, 201), time: 0)
        _ = mixer.touch(u.takeOutput())
        u.releaseAll()
        XCTAssertEqual(mixer.touch(u.takeOutput()).outputs, [.pointer(flags: Pointer.leftUp, data: 0)])
    }
}

/// The game's picture inside the view: the pointer surface maps a point to the client area as
/// GameSurfaceView.route maps a game touch, through the aspect-fitted picture, not the whole view.
extension TouchPointerTests {
    func testThePointerPlacesInTheGamePicture() {
        var t = TouchControls(targets: pointerTargets)
        // A 3:2 picture pillarboxed in the middle of the 874 × 402 view.
        t.setPicture(TouchRect(x: 137, y: 1, width: 600, height: 400))
        XCTAssertTrue(t.began(1, at: p(437, 201), time: 0))
        XCTAssertEqual(t.takeOutput().events, [.place(x: 32768, y: 32768)])
        t.moved(1, at: p(287, 101), time: 0.1)   // a quarter of the picture each way
        XCTAssertEqual(t.takeOutput().events, [.place(x: 16384, y: 16384)])
        t.moved(1, at: p(100, 201), time: 0.2)   // in the black bar: the picture's left edge
        XCTAssertEqual(t.takeOutput().events, [.place(x: 0, y: 32768)])
        // The swap chain changes size under a held finger: nothing is let go, it maps to the new picture.
        t.setPicture(TouchRect(x: 0, y: 0, width: 874, height: 402))
        t.moved(1, at: p(437, 201), time: 0.3)
        let out = t.takeOutput()
        XCTAssertEqual(out.events, [.place(x: 32768, y: 32768)])
        XCTAssertEqual(out.mouse, [.left])
        // Only the pointer surface changes.
        t.setPicture(TouchRect(x: 137, y: 1, width: 600, height: 400))
        t.ended(1, time: 0.4)
        XCTAssertEqual(t.targets[0].kind, .pointer(view: TouchRect(x: 137, y: 1, width: 600, height: 400)))
        XCTAssertEqual(t.targets[1].kind, .tool(.rightClick))
    }
}

/// Move & aim: a W A S D stick floating over the tap-to-click surface, and a button.
extension TouchPointerTests {
    var moveAimTargets: [TouchTarget] {
        let view = TouchRect(x: 0, y: 0, width: 800, height: 400)
        return [
            TouchTarget(id: "pointer", kind: .pointer(view: view), frame: view),
            stick,
            TouchTarget(id: "auto", kind: .button(.key(0x46, []), .hold), frame: TouchRect(x: 720, y: 280, width: 64, height: 64)),
        ]
    }

    /// Three fingers at once: one moves, one aims with the left button held, one presses; the aim stays when its finger lifts.
    func testMovingAimingAndAButtonWorkTogether() {
        var t = TouchControls(targets: moveAimTargets)
        t.began(1, at: p(100, 300), time: 0)
        t.moved(1, at: p(100, 250), time: 0.1)
        XCTAssertEqual(t.takeOutput().events, [])                      // the stick's finger never points
        t.began(2, at: p(400, 200), time: 0.2)
        t.began(3, at: p(750, 310), time: 0.3)
        var out = t.takeOutput()
        XCTAssertEqual(out.keys, [.key(0x57, []), .key(0x46, [])])
        XCTAssertEqual(out.mouse, [.left])
        XCTAssertEqual(out.events, [.place(x: 32768, y: 32768)])
        t.moved(2, at: p(600, 100), time: 0.4)
        out = t.takeOutput()
        XCTAssertEqual(out.keys, [.key(0x57, []), .key(0x46, [])])
        XCTAssertEqual(out.events, [.place(x: 49152, y: 16384)])
        t.ended(2, time: 0.9)
        out = t.takeOutput()
        XCTAssertEqual(out.events, [])                                 // nothing moves the pointer: the aim stays
        XCTAssertEqual(out.mouse, [])
        XCTAssertEqual(out.keys, [.key(0x57, []), .key(0x46, [])])
        t.releaseAll()                                                 // the menu, or the app leaving the front
        XCTAssertEqual(t.takeOutput(), TouchOutput())
        XCTAssertFalse(t.touching)
    }

    /// A short tap in the stick's zone clicks there; a drag, a long press and a cancelled finger only move or do nothing.
    func testATapInTheSticksZoneClicksAndADragDoesNot() {
        var t = TouchControls(targets: moveAimTargets)
        tap(&t, 1, 200, 300, at: 0)
        var mixer = InputMixer()
        XCTAssertEqual(mixer.touch(t.takeOutput()).outputs,
                       [.place(x: 16384, y: 49152), .pointer(flags: Pointer.leftDown, data: 0), .pointer(flags: Pointer.leftUp, data: 0)])
        // A drag, even one that comes back to where it began.
        t.began(2, at: p(100, 300), time: 1)
        t.moved(2, at: p(100, 270), time: 1.05)
        t.moved(2, at: p(100, 300), time: 1.1)
        t.ended(2, time: 1.15)
        XCTAssertEqual(t.takeOutput(), TouchOutput())
        // A thumb resting on it.
        t.began(3, at: p(100, 300), time: 2)
        t.ended(3, time: 2.3)
        XCTAssertEqual(t.takeOutput(), TouchOutput())
        // The three-finger tap takes its fingers back.
        for (i, at) in [p(100, 300), p(400, 200), p(750, 310)].enumerated() { t.began(10 + i, at: at, time: 3) }
        _ = t.takeOutput()
        for i in 0..<3 { t.cancelled(10 + i, time: 3.1) }
        XCTAssertEqual(t.takeOutput(), TouchOutput())
        // While another finger aims, a tap on the stick leaves the aim alone.
        t.began(4, at: p(400, 200), time: 4)
        _ = t.takeOutput()
        tap(&t, 5, 100, 300, at: 4.1)
        XCTAssertEqual(t.takeOutput().events, [])
        t.ended(4, time: 4.5)
        // In a bar beside the picture, under a trackpad and over a look area there is nothing to click.
        t.setPicture(TouchRect(x: 150, y: 0, width: 500, height: 400))
        tap(&t, 6, 100, 300, at: 5)
        XCTAssertEqual(t.takeOutput().events, [])
        t.trackpad = true
        tap(&t, 7, 200, 300, at: 6)
        XCTAssertEqual(t.takeOutput().events, [])
        var look = TouchControls(targets: [self.look, stick])
        tap(&look, 8, 100, 300, at: 7)
        XCTAssertEqual(look.takeOutput().events, [])
    }
}

/// A finger that aims, and a tap that presses (`aimAhead`): BALL x PIT's Move & aim.
extension TouchPointerTests {
    var aimFirst: TouchControls {
        var t = TouchControls(targets: moveAimTargets)
        t.aimAhead = 0.91
        return t
    }

    /// One tap picks: the pointer is there first, then a press the game's frames can see, even when the lift is told late.
    func testATapPicksOnce() {
        let press = [MixerOutput.pointer(flags: Pointer.leftDown, data: 0)], lift = [MixerOutput.pointer(flags: Pointer.leftUp, data: 0)]
        for (x, y) in [(400.0, 200.0), (180.0, 300.0)] {   // on the surface, and under the stick
            var t = aimFirst, mixer = InputMixer()
            for round in 0..<2 {
                let at = Double(round) * 10
                t.began(1, at: p(x, y), time: at)
                var out = mixer.touch(t.takeOutput()).outputs
                XCTAssertFalse(out.contains(press[0]))
                t.ended(1, time: at + 0.2)
                out += mixer.touch(t.takeOutput()).outputs
                guard case .place? = out.first else { return XCTFail("the pointer is there before the button") }
                XCTAssertEqual(out.last, press[0])
                XCTAssertTrue(t.needsClock)
                t.tick(time: at + 1)
                XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, [])
                t.tick(time: at + 1.06)
                XCTAssertEqual(mixer.touch(t.takeOutput()).outputs, lift)
                XCTAssertFalse(t.needsClock)
            }
        }
    }

    /// A hold, a drag, a finger the system took and controls that went away pick nothing; a hold's pointer stays on what it shows.
    func testOnlyATapPicks() {
        func picks(_ act: (inout TouchControls) -> Void) -> Bool {
            var t = aimFirst
            act(&t)
            return t.output.mouse == [.left]
        }
        XCTAssertTrue(picks { self.tap(&$0, 1, 400, 200, at: 0) })
        XCTAssertFalse(picks { $0.began(1, at: self.p(400, 200), time: 0) })
        XCTAssertFalse(picks { $0.began(1, at: self.p(400, 200), time: 0); $0.ended(1, time: 0.5) })
        XCTAssertFalse(picks { $0.began(1, at: self.p(300, 100), time: 0); $0.moved(1, at: self.p(400, 200), time: 0.1); $0.ended(1, time: 0.2) })
        XCTAssertFalse(picks { $0.began(1, at: self.p(400, 200), time: 0); $0.cancelled(1, time: 0.1) })
        XCTAssertFalse(picks { self.tap(&$0, 1, 400, 200, at: 0); $0.releaseAll() })
        var t = aimFirst
        t.began(1, at: p(400, 200), time: 0)
        XCTAssertEqual(t.takeOutput().events.count, 1)
        t.ended(1, time: 0.5)
        XCTAssertEqual(t.takeOutput().events, [])
    }

    /// Aiming holds no button. Under the character the aim is up the field above the finger, never to one side; above the
    /// strip it is the finger.
    func testAFingerUnderTheCharacterAimsUpTheField() {
        var t = aimFirst
        func y(_ e: TouchPointerEvent?) -> Double { if case .place(_, let y)? = e { Double(y) / 65535 } else { -1 } }
        t.began(1, at: p(400, 384), time: 0)
        var out = t.takeOutput()
        XCTAssertEqual(out.mouse, [])
        XCTAssertEqual(out.events, [.place(x: 32768, y: 32768)])          // straight above it, halfway up
        t.moved(1, at: p(200, 390), time: 0.1)
        XCTAssertEqual(t.takeOutput().events, [.place(x: 16384, y: 32768)])   // steered by the side it goes to
        // Sliding up out of the strip reaches the finger with no jump.
        var last = 0.5
        for step in 0...40 {
            t.moved(1, at: p(200, 384 - Double(step)), time: 0.2 + Double(step) / 60)
            let now = y(t.takeOutput().events.first)
            XCTAssertLessThan(abs(now - last), 0.04)
            last = now
        }
        XCTAssertEqual(last, 344.0 / 400, accuracy: 0.001)
        t.ended(1, time: 2)
        XCTAssertEqual(t.takeOutput().events, [])                         // the aim stays
        // A menu's button down there: a tap presses exactly it.
        tap(&t, 2, 400, 380, at: 3)
        out = t.takeOutput()
        XCTAssertEqual(y(out.events.last), 0.95, accuracy: 0.001)
        XCTAssertEqual(out.mouse, [.left])
        t.tick(time: 3.1)
        t.tick(time: 3.2)
        // While a thumb steers it is play: a quick touch there keeps the aim up the field.
        t.began(4, at: p(100, 300), time: 5)
        t.moved(4, at: p(100, 250), time: 5.1)
        _ = t.takeOutput()
        tap(&t, 5, 400, 384, at: 5.2)
        out = t.takeOutput()
        XCTAssertEqual(out.events, [.place(x: 32768, y: 16384)])
        XCTAssertEqual(out.mouse, [])
    }

    /// In a fight a finger in the lower half aims up from behind the character and flat from its side or after a slide.
    func testAFightIsAimedFromBelow() {
        func at(_ t: inout TouchControls) -> (x: Double, y: Double)? {
            if case .place(let x, let y)? = t.takeOutput().events.last { (Double(x) / 65536, Double(y) / 65536) } else { nil }
        }
        func check(_ got: (x: Double, y: Double)?, _ x: Double, _ y: Double, line: UInt = #line) {
            guard let got else { return XCTFail("nothing placed", line: line) }
            XCTAssertEqual(got.x, x, accuracy: 0.002, line: line)
            XCTAssertEqual(got.y, y, accuracy: 0.002, line: line)
        }
        var t = aimFirst
        t.inPlay = true
        t.began(1, at: p(400, 300), time: 0)
        check(at(&t), 0.5, 0.25)                        // behind: up
        t.moved(1, at: p(510, 300), time: 0.1)
        check(at(&t), 0.95, 0.93)                       // slid right: flat
        t.moved(1, at: p(600, 300), time: 0.2)
        _ = at(&t)
        t.moved(1, at: p(490, 300), time: 0.3)
        check(at(&t), 490.0 / 800, 0.25)                // back as far: up again
        t.moved(1, at: p(380, 300), time: 0.4)
        check(at(&t), 0.05, 0.93)                       // and flat to the other side
        t.moved(1, at: p(380, 150), time: 0.5)
        check(at(&t), 380.0 / 800, 150.0 / 400)         // the upper half is the finger
        t.ended(1, time: 1)
        // Beside the field it is flat at once.
        t.began(1, at: p(640, 300), time: 2)
        check(at(&t), 0.95, 0.93)
        t.ended(1, time: 3)
        // Across the line nothing jumps.
        t.began(1, at: p(450, 180), time: 4)
        var last = at(&t)!
        for step in 1...80 {
            t.moved(1, at: p(450, 180 + Double(step)), time: 4 + Double(step) / 60)
            guard let now = at(&t) else { return XCTFail("nothing placed") }
            XCTAssertLessThan(abs(now.x - last.x) + abs(now.y - last.y), 0.05)
            last = now
        }
        t.ended(1, time: 7)
        // A tap clicks where it is, and then the aim is back.
        tap(&t, 1, 400, 300, at: 8)
        let out = t.takeOutput()
        XCTAssertEqual(out.mouse, [.left])
        XCTAssertEqual(out.events.last, .place(x: 32768, y: 49152))
        for time in [8.2, 8.3, 8.35] { t.tick(time: time) }
        XCTAssertEqual(t.output.mouse, [])
        check(at(&t), 0.5, 0.25)
        XCTAssertFalse(t.needsClock)
        // A card comes under a resting finger: the pointer goes to it, so it shows its stats.
        t.began(1, at: p(400, 300), time: 9)
        _ = t.takeOutput()
        t.inPlay = false
        XCTAssertTrue(t.needsClock)
        t.tick(time: 9.1)
        check(at(&t), 0.5, 0.75)
        t.ended(1, time: 10)
        // No fight, or the base: the finger.
        t.began(1, at: p(400, 300), time: 11)
        check(at(&t), 0.5, 0.75)
        t.ended(1, time: 12)
        t.inPlay = true
        t.inBase = true
        t.began(1, at: p(400, 300), time: 13)
        check(at(&t), 0.5, 0.75)
        // A thumb that steers is a fight too, and letting go of the stick keeps the aim.
        t = aimFirst
        t.began(4, at: p(100, 300), time: 0)
        t.moved(4, at: p(100, 250), time: 0.1)
        t.began(1, at: p(400, 300), time: 1)
        check(at(&t), 0.5, 0.25)
        t.ended(4, time: 2)
        t.moved(1, at: p(401, 300), time: 2.1)
        check(at(&t), 0.505, 0.25)
    }

    /// The menu's three-finger tap picks nothing, whichever finger lifts first and wherever they are.
    func testThreeFingersPickNothing() {
        for spots in [[(100.0, 300.0), (400.0, 200.0), (500.0, 200.0)], [(300.0, 100.0), (400.0, 200.0), (500.0, 200.0)]] {
            for first in 0..<3 {
                var t = aimFirst
                for (n, s) in spots.enumerated() { t.began(n, at: p(s.0, s.1), time: Double(n) * 0.11) }
                _ = t.takeOutput()
                for n in 0..<3 { t.ended((first + n) % 3, time: 0.3) }
                XCTAssertEqual(t.takeOutput(), TouchOutput())
                tap(&t, 5, 400, 200, at: 1)               // the next tap does
                XCTAssertEqual(t.takeOutput().mouse, [.left])
            }
        }
    }

    /// A finger that lands during a pick's press moves the pointer only once the button is up: a click, not a drag.
    func testAPressIsNotDragged() {
        var t = aimFirst
        tap(&t, 1, 400, 200, at: 0)
        _ = t.takeOutput()
        t.tick(time: 0.2)
        t.began(2, at: p(500, 200), time: 0.21)
        t.moved(2, at: p(600, 200), time: 0.22)
        var out = t.takeOutput()
        XCTAssertEqual(out.events, [])
        XCTAssertEqual(out.mouse, [.left])
        t.tick(time: 0.26)
        out = t.takeOutput()
        XCTAssertEqual(out.events, [])
        XCTAssertEqual(out.mouse, [])
        XCTAssertTrue(t.needsClock)
        t.tick(time: 0.28)
        XCTAssertEqual(t.takeOutput().events, [.place(x: 49152, y: 32768)])
        XCTAssertFalse(t.needsClock)
    }

    /// Two fingers landing one after the other: a notch makes them a gesture, and the one it leaves behind does nothing more.
    func testALatePinchPicksNothing() {
        var t = aimFirst
        t.began(1, at: p(400, 200), time: 0)
        t.began(2, at: p(500, 200), time: 0.15)
        _ = t.takeOutput()
        t.moved(1, at: p(390.5, 200), time: 0.2)
        t.moved(2, at: p(509.5, 203), time: 0.2)      // each under a tap's slop, a notch together
        XCTAssertEqual(t.takeOutput().events, [.wheel(1)])
        t.ended(1, time: 0.25)
        t.ended(2, time: 0.26)
        XCTAssertEqual(t.takeOutput().mouse, [])
        // The first lifts and a new finger lands: it aims.
        t = aimFirst
        t.began(1, at: p(400, 200), time: 0)
        t.began(2, at: p(500, 200), time: 0.02)
        t.moved(1, at: p(340, 200), time: 0.1)
        t.ended(1, time: 0.2)
        t.began(3, at: p(300, 100), time: 0.4)
        _ = t.takeOutput()
        t.moved(3, at: p(400, 200), time: 0.5)
        t.moved(2, at: p(500, 100), time: 0.5)
        XCTAssertEqual(t.takeOutput().events, [.place(x: 32768, y: 32768)])
        // A cancelled finger hands over too, but not to one that landed beside the picture.
        for (x, points) in [(500.0, true), (20.0, false)] {
            t = TouchControls(targets: [TouchTarget(id: "p", kind: .pointer(view: TouchRect(x: 100, y: 0, width: 600, height: 400)),
                                                    frame: TouchRect(x: 0, y: 0, width: 800, height: 400))])
            t.aimAhead = 0.91
            t.began(1, at: p(400, 200), time: 0)
            t.began(2, at: p(x, 200), time: 0.2)
            t.cancelled(1, time: 0.3)
            _ = t.takeOutput()
            t.moved(2, at: p(x + 5, 200), time: 0.4)
            XCTAssertEqual(t.takeOutput().events.count, points ? 1 : 0)
        }
    }

    private func wheels(_ out: TouchOutput) -> [TouchPointerEvent] { out.events.filter { if case .wheel = $0 { true } else { false } } }

    /// Two fingers scroll when dragged and zoom when pinched, leave the pointer where it was, and pick nothing.
    func testTwoFingersScrollAndZoom() {
        func turned(_ t: inout TouchControls, _ to: [(Int, Double, Double)]) -> Int {
            for (n, x, y) in to { t.moved(n, at: p(x, y), time: 0.1) }
            let out = t.takeOutput()
            XCTAssertEqual(out.events, wheels(out))   // no place: a pinch is not an aim
            return out.events.reduce(0) { if case .wheel(let n) = $1 { $0 + n } else { $0 } }
        }
        func down() -> TouchControls {
            var t = aimFirst
            t.began(1, at: p(400, 200), time: 0)
            t.began(2, at: p(500, 200), time: 0.02)
            _ = t.takeOutput()
            return t
        }
        var t = down()
        var steps: [(Int, Double, Double)] = []
        for y in stride(from: 190.0, through: 140, by: -10) { steps += [(1, 400, y), (2, 500, y)] }
        XCTAssertEqual(turned(&t, steps), -3)
        t.ended(1, time: 0.2)
        t.ended(2, time: 0.2)
        XCTAssertEqual(t.takeOutput(), TouchOutput())
        t = down()
        XCTAssertEqual(turned(&t, [(1, 340, 200), (2, 560, 200)]), 6)
        t = down()
        XCTAssertEqual(turned(&t, [(1, 420, 200), (2, 480, 200)]), -2)
        // One above the other the wheel turns one way only.
        t = aimFirst
        t.began(1, at: p(400, 100), time: 0)
        t.began(2, at: p(400, 250), time: 0.02)
        _ = t.takeOutput()
        for step in 1...12 {
            for (n, y) in [(1, 100.0), (2, 250.0)] {
                t.moved(n, at: p(400, y + Double(step) * 10), time: 0.1)
                for e in t.takeOutput().events { if case .wheel(let n) = e { XCTAssertGreaterThan(n, 0) } else { XCTFail("\(e)") } }
            }
        }
        // The finger left after a pinch moves nothing.
        t.ended(2, time: 0.3)
        t.moved(1, at: p(300, 100), time: 0.4)
        XCTAssertEqual(t.takeOutput().events, [])
        // Resting beside each other they pick nothing either.
        t = down()
        t.ended(1, time: 0.2)
        t.ended(2, time: 0.2)
        XCTAssertEqual(t.takeOutput(), TouchOutput())
        // While a thumb steers, the first aims and nothing scrolls.
        t = aimFirst
        t.began(3, at: p(100, 300), time: 0)
        t.moved(3, at: p(100, 250), time: 0.1)
        t.began(1, at: p(400, 200), time: 0.2)
        t.began(2, at: p(500, 200), time: 0.2)
        _ = t.takeOutput()
        t.moved(2, at: p(500, 100), time: 0.3)
        t.moved(1, at: p(400, 100), time: 0.3)
        XCTAssertEqual(t.takeOutput().events, [.place(x: 32768, y: 16384)])
        // Without `aimAhead` a second finger does nothing.
        var plain = TouchControls(targets: moveAimTargets)
        plain.began(1, at: p(400, 200), time: 0)
        plain.began(2, at: p(500, 200), time: 0)
        _ = plain.takeOutput()
        plain.moved(2, at: p(500, 100), time: 0.1)
        XCTAssertEqual(plain.takeOutput().events, [])
    }

    /// An aim turns no wheel, however far it goes: the game zooms its base with it. A flick scrolls after the finger is gone.
    func testOnlyAFlickScrolls() {
        /// The notches a drag from (400, 200) that lifts at `end` turns.
        func notches(_ x: Double, _ y: Double, end: Double, steering: Bool = false, ahead: Double? = 0.91) -> Int {
            var t = TouchControls(targets: moveAimTargets)
            t.aimAhead = ahead
            if steering {
                t.began(9, at: p(100, 300), time: 0)
                t.moved(9, at: p(100, 250), time: 0)
            }
            t.began(1, at: p(400, 200), time: 0)
            t.moved(1, at: p(x, y), time: end / 2)
            XCTAssertEqual(wheels(t.takeOutput()), [])
            t.ended(1, time: end)
            XCTAssertEqual(t.takeOutput().mouse, [])
            var n = 0, time = end
            while t.needsClock, time < 5 {
                time += 1.0 / 60
                t.tick(time: time)
                for case .wheel(let d) in t.takeOutput().events { XCTAssertEqual(abs(d), 1); n += d }
            }
            return n
        }
        XCTAssertEqual(notches(405, 100, end: 0.15), -10)
        XCTAssertEqual(notches(400, 260, end: 0.15), 6)
        XCTAssertEqual(notches(400, 100, end: 0.6), 0)             // an aim
        XCTAssertEqual(notches(400, 180, end: 0.15), 0)            // too short
        XCTAssertEqual(notches(500, 100, end: 0.15), 0)            // sideways
        XCTAssertEqual(notches(400, 100, end: 0.15, steering: true), 0)
        XCTAssertEqual(notches(400, 100, end: 0.15, ahead: nil), 0)
        // A slow one at 120 Hz, under 2 pt a step, is one too.
        var slow = aimFirst
        slow.began(1, at: p(400, 200), time: 0)
        for step in 1...30 { slow.moved(1, at: p(400, 200 - Double(step) * 1.9), time: Double(step) / 120) }
        slow.ended(1, time: 0.26)
        XCTAssertTrue(slow.needsClock)
        // Something moved up, held there and let go is no flick.
        var t = aimFirst
        t.began(1, at: p(400, 200), time: 0)
        t.moved(1, at: p(400, 100), time: 0.1)
        t.ended(1, time: 0.3)
        XCTAssertFalse(t.needsClock)
        // The next finger stops it.
        t = aimFirst
        t.began(1, at: p(400, 200), time: 0)
        t.moved(1, at: p(400, 100), time: 0.1)
        t.ended(1, time: 0.15)
        XCTAssertTrue(t.needsClock)
        t.began(2, at: p(400, 200), time: 0.2)
        XCTAssertFalse(t.needsClock)
    }

    /// The right button speeds a harvest up and dismantles a building elsewhere: a hold presses it only after the
    /// harvest button and a launch, until the next menu.
    func testAHoldSpeedsUpOnlyAHarvest() {
        let harvest = (50.0, 280.0), rearrange = (50.0, 160.0), cool = (400.0, 256.0), field = (400.0, 200.0)
        var t = TouchControls()
        func start() {
            t = TouchControls(targets: moveAimTargets + [
                TouchTarget(id: "pause", kind: .button(.key(0x1B, []), .hold), frame: TouchRect(x: 740, y: 40, width: 44, height: 30))])
            t.aimAhead = 0.91
            t.harvestButton = TouchRect(x: 0, y: 0.635, width: 0.135, height: 0.15)
            t.harvestDone = TouchRect(x: 0.38, y: 0.58, width: 0.24, height: 0.3)
        }
        func pick(_ at: (Double, Double), _ time: Double) {
            tap(&t, 1, at.0, at.1, at: time)
            XCTAssertEqual(t.takeOutput().mouse, [.left])
            t.tick(time: time + 0.5)
            t.tick(time: time + 0.6)
            XCTAssertEqual(t.takeOutput().mouse, [])
        }
        /// What a finger held a second at `time` presses, with nothing left when it lifts.
        func held(_ time: Double) -> Set<MouseAction> {
            t.began(2, at: p(field.0, field.1), time: time)
            t.tick(time: time + 0.2)
            XCTAssertEqual(t.takeOutput().mouse, [])
            t.tick(time: time + 1)
            let mouse = t.takeOutput().mouse
            t.ended(2, time: time + 1.1)
            XCTAssertEqual(t.takeOutput().mouse, [])
            XCTAssertFalse(t.needsClock)
            return mouse
        }
        start()
        XCTAssertEqual(held(0), [])
        // The harvest button greyed out: the picture still shows the base, where the right button dismantles.
        start(); pick(harvest, 0)
        pick(field, 1)
        t.inBase = true
        XCTAssertEqual(held(2), [])
        t.inBase = false
        XCTAssertEqual(held(4), [])              // the base ended it
        start()
        pick(field, 2)
        XCTAssertEqual(held(3), [])
        pick(harvest, 5)
        XCTAssertEqual(held(6), [])              // still aiming
        pick(field, 8)
        XCTAssertEqual(held(9), [.right])
        pick(field, 10.2)                        // a hold let go too soon
        XCTAssertEqual(held(11), [.right])
        XCTAssertEqual(held(13), [.right])
        pick(field, 15)                          // so late in a long harvest too
        XCTAssertEqual(held(16), [.right])
        pick(cool, 18)                           // the harvest's result
        XCTAssertEqual(held(19), [])
        // It ends there however soon, and a drag is no hold: it moves a building.
        start(); pick(harvest, 0); pick(field, 1); pick(cool, 2)
        XCTAssertEqual(held(3), [])
        start(); pick(harvest, 0); pick(field, 1)
        t.began(1, at: p(400, 200), time: 2)
        t.moved(1, at: p(430, 200), time: 2.1)
        t.tick(time: 3)
        XCTAssertEqual(t.takeOutput().mouse, [])
        t.ended(1, time: 3.1)
        // A second finger that only touches down leaves the hold.
        t.began(1, at: p(400, 200), time: 4)
        t.began(2, at: p(500, 200), time: 4.2)
        t.ended(2, time: 4.3)
        t.tick(time: 5)
        XCTAssertEqual(t.takeOutput().mouse, [.right])
        t.ended(1, time: 5.1)
        // Nor does one beside a thumb that rolled; while both are down nothing holds, and a held button turns no wheel.
        t.began(1, at: p(400, 200), time: 6)
        t.moved(1, at: p(412, 200), time: 6.05)
        t.began(2, at: p(500, 200), time: 6.2)
        t.moved(1, at: p(413, 200), time: 6.25)
        t.tick(time: 7)
        XCTAssertEqual(t.takeOutput().mouse, [])
        t.ended(2, time: 7.1)
        t.tick(time: 7.2)
        XCTAssertEqual(t.takeOutput().mouse, [.right])
        t.began(2, at: p(500, 200), time: 7.5)
        t.moved(2, at: p(500, 100), time: 7.6)
        XCTAssertEqual(wheels(t.takeOutput()), [])
        t.ended(1, time: 7.7)
        t.ended(2, time: 7.8)
        _ = t.takeOutput()
        // The hold may land before the launch's finger lifts.
        start(); pick(harvest, 0)
        t.began(1, at: p(400, 200), time: 1)
        t.began(2, at: p(500, 200), time: 1.2)
        t.ended(1, time: 1.25)
        XCTAssertEqual(t.takeOutput().mouse, [.left])
        t.tick(time: 1.3)
        t.tick(time: 2)
        XCTAssertEqual(t.takeOutput().mouse, [.right])
        t.ended(2, time: 2.1)
        // An aim dragged first is where the launch goes; a tap with no drag aims and launches.
        start(); pick(harvest, 0)
        t.began(1, at: p(400, 200), time: 1)
        t.moved(1, at: p(600, 100), time: 1.5)
        t.ended(1, time: 2)
        XCTAssertEqual(t.takeOutput().events.last, .place(x: 49152, y: 16384))
        tap(&t, 1, 300, 150, at: 3)
        var out = t.takeOutput()
        XCTAssertEqual(out.events, [])
        XCTAssertEqual(out.mouse, [.left])
        t.tick(time: 3.2); t.tick(time: 3.3)
        XCTAssertEqual(held(4), [.right])
        // A finger held on the target aims too.
        start(); pick(harvest, 0)
        t.began(1, at: p(600, 100), time: 1)
        t.ended(1, time: 2)
        _ = t.takeOutput()
        tap(&t, 1, 300, 150, at: 3)
        out = t.takeOutput()
        XCTAssertEqual(out.events, [])
        XCTAssertEqual(out.mouse, [.left])
        start(); pick(harvest, 0)
        tap(&t, 1, 600, 100, at: 1)
        out = t.takeOutput()
        XCTAssertEqual(out.events.last, .place(x: 49152, y: 16384))
        XCTAssertEqual(out.mouse, [.left])
        // Any other menu button, Esc or the menu ends it.
        start(); pick(harvest, 0); pick(rearrange, 1); pick(field, 2)
        XCTAssertEqual(held(3), [])
        start(); pick(harvest, 0); pick(field, 1); pick(rearrange, 2); pick(field, 3)
        XCTAssertEqual(held(4), [])
        start(); pick(harvest, 0); pick(field, 1); tap(&t, 3, 760, 50, at: 2)
        XCTAssertEqual(held(3), [])
        start(); pick(harvest, 0); pick(field, 1); t.releaseAll()
        XCTAssertEqual(held(3), [])
        // An aim in a harvest never zooms, not even a quick one.
        start(); pick(harvest, 0)
        t.began(1, at: p(400, 200), time: 1)
        t.moved(1, at: p(400, 100), time: 1.1)
        t.ended(1, time: 1.15)
        XCTAssertFalse(t.needsClock)
    }
}
