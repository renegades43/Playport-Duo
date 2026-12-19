// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import HostIOKit

final class DuoViewportTests: XCTestCase {
    func testSavedModeFitsSmallerGameArea() {
        let native = Display.launchSize(panelLong: 1407, panelShort: 1005, spec: "1080")
        XCTAssertEqual(native?.0, 1408)
        XCTAssertEqual(native?.1, 1006)
        let wide = Display.launchSize(panelLong: 1407, panelShort: 1005, spec: "16:9@1080")
        XCTAssertEqual(wide?.0, 1406)
        XCTAssertEqual(wide?.1, 790)
        let fixed = Display.launchSize(panelLong: 1407, panelShort: 1005, spec: "1280x720")
        XCTAssertEqual(fixed?.0, 1280)
        XCTAssertEqual(fixed?.1, 720)
    }

    func testClickAndDragAcrossFrameChange() {
        let frame = TouchRect(x: 0, y: 0, width: 468, height: 668)
        var touches = TouchControls(targets: [TouchTarget(id: "mouse", kind: .pointer(view: frame), frame: frame)])
        let fit = Display.aspectFit(contentWidth: 1280, contentHeight: 720, width: 468, height: 668)
        touches.setPicture(TouchRect(x: fit.0, y: fit.1, width: fit.2, height: fit.3))
        XCTAssertFalse(touches.began(1, at: TouchPoint(x: 234, y: 10), time: 0))
        XCTAssertTrue(touches.takeOutput().mouse.isEmpty)
        XCTAssertTrue(touches.began(2, at: frame.center, time: 0.1))
        XCTAssertEqual(touches.takeOutput().events, [.place(x: 32768, y: 32768)])
        touches.setPicture(TouchRect(x: 0, y: 158.5, width: 468, height: 351))
        touches.moved(2, at: TouchPoint(x: 117, y: 246.25), time: 0.2)
        XCTAssertEqual(touches.takeOutput().events, [.place(x: 16384, y: 16384)])
        touches.ended(2, time: 0.3)
        XCTAssertTrue(touches.takeOutput().mouse.isEmpty)
    }

    func testPresentationOnUnfoldedDisplay() {
        func rect(_ mode: Display.Scaling, _ zoom: Int = 100) -> TouchRect {
            Display.Presentation(mode: mode, percent: zoom)
                .picture(contentWidth: 1280, contentHeight: 720, width: 1536, height: 1080)
        }
        XCTAssertEqual(rect(.fit), TouchRect(x: 0, y: 108, width: 1536, height: 864))
        XCTAssertEqual(rect(.fill), TouchRect(x: -192, y: 0, width: 1920, height: 1080))
        XCTAssertEqual(rect(.stretch), TouchRect(x: 0, y: 0, width: 1536, height: 1080))
        XCTAssertEqual(rect(.fit, 125), rect(.fill))
        XCTAssertEqual(rect(.fit, 0), rect(.fit))
        XCTAssertEqual(rect(.stretch, 300), rect(.stretch, 200))
    }

    func testInternalBordersCanBeRemovedIndependently() {
        let zoom = Display.Presentation(mode: .stretch, percent: 135, verticalPercent: 168)
        let r = zoom.picture(contentWidth: 1536, contentHeight: 1080, width: 1536, height: 1080)
        XCTAssertEqual(r.center.x, 768, accuracy: 0.001)
        XCTAssertEqual(r.center.y, 540, accuracy: 0.001)
        XCTAssertLessThanOrEqual(r.x + 196 * zoom.zoom, 0)
        XCTAssertLessThanOrEqual(r.y + 218 * zoom.verticalZoom, 0)
        XCTAssertEqual(Display.Presentation(mode: .fit, percent: 135, verticalPercent: 168).verticalPercent, 135)
        let rotated = Display.Presentation(mode: .fill)
            .picture(contentWidth: 1280, contentHeight: 720, width: 468, height: 668)
        XCTAssertEqual(rotated.height, 668, accuracy: 0.001)
        XCTAssertLessThan(rotated.x, 0)
    }

    func testCroppedPointerAccountsForInvisibleEdges() {
        let frame = TouchRect(x: 0, y: 0, width: 480, height: 640)
        let crop = Display.Presentation(mode: .stretch, percent: 200)
            .picture(contentWidth: 1280, contentHeight: 720, width: frame.width, height: frame.height)
        var touches = TouchControls(targets: [TouchTarget(id: "mouse", kind: .pointer(view: frame), frame: frame)])
        touches.setPicture(crop)
        XCTAssertTrue(touches.began(1, at: TouchPoint(x: 0, y: 0), time: 0))
        XCTAssertEqual(touches.takeOutput().events, [.place(x: 16384, y: 16384)])
        touches.moved(1, at: frame.center, time: 0.1)
        XCTAssertEqual(touches.takeOutput().events, [.place(x: 32768, y: 32768)])
    }
}

extension DuoViewportTests {
    private func sample(_ w: Int, _ h: Int, x: Int, y: Int, oneSided: Bool = false) -> Display.Borders? {
        Display.Borders.measure(width: w, height: h) { horizontal, line, pixel in
            let px = horizontal ? pixel : Display.Borders.line(line, across: w)
            let py = horizontal ? Display.Borders.line(line, across: h) : pixel
            let right = oneSided ? w : w - x
            return px >= x && px < right && py >= y && py < h - y ? 64 : 0
        }
    }

    func testAutoRemovesOnlyInnerBorders() throws {
        // Measured 1144 x 644 game in the center of a 1536 x 1080 window.
        // Some games put the side bars in the texture and leave the rest to Metal.
        for (h, y) in [(644, 0), (1080, 218)] {
            let edges = try XCTUnwrap(sample(1536, h, x: 196, y: y))
            XCTAssertEqual(edges.x, 196)
            XCTAssertEqual(edges.y, y)
            let factor = edges.magnification(contentWidth: 1536, contentHeight: Double(h), width: 1536, height: 1080)
            let rect = Display.Presentation().picture(contentWidth: 1536, contentHeight: Double(h),
                                                      width: 1536, height: 1080, autoZoom: factor)
            XCTAssertEqual(rect.x + 196 * factor, 0, accuracy: 0.001)
            XCTAssertEqual(rect.y + Double(y) * factor, 107.66, accuracy: 0.1)
            XCTAssertEqual(rect.center, TouchPoint(x: 768, y: 540))
            XCTAssertEqual(rect.width / rect.height, 1536 / Double(h), accuracy: 0.001)
            XCTAssertEqual(edges.magnification(contentWidth: 1280, contentHeight: 720, width: 1536, height: 1080), 1)
            let rotated = edges.magnification(contentWidth: 1536, contentHeight: Double(h), width: 540, height: 960)
            XCTAssertEqual(rotated, factor, accuracy: 0.001)
        }
    }

    func testAutoRetainsHUDAndRejectsFalseEdges() throws {
        let zoom = try XCTUnwrap(sample(1600, 800, x: 160, y: 0))
        var tracker = Display.BorderTracker()
        tracker.observe(zoom)
        XCTAssertNil(tracker.current)
        tracker.observe(zoom)
        XCTAssertEqual(tracker.current, zoom)
        let fade = Display.Borders.measure(width: 1600, height: 800) { _, _, _ in 0 }
        XCTAssertNil(fade)
        tracker.observe(fade)
        XCTAssertEqual(tracker.current, zoom)
        let single = try XCTUnwrap(sample(1600, 800, x: 160, y: 0, oneSided: true))
        XCTAssertEqual(single.x, 0)
        let hud = try XCTUnwrap(Display.Borders.measure(width: 1600, height: 800) { horizontal, line, pixel in
            if horizontal && line == 3 && pixel == 20 { return 250 }
            return !horizontal || (160..<1440).contains(pixel) ? 50 : 0
        })
        XCTAssertEqual(hud.x, 0)
        tracker.observe(hud)
        XCTAssertNil(tracker.current)
        let plain = try XCTUnwrap(sample(1280, 720, x: 0, y: 0))
        XCTAssertEqual(plain.magnification(contentWidth: 1280, contentHeight: 720, width: 1536, height: 1080), 1)
        XCTAssertEqual(Display.Presentation(mode: .auto, percent: 175).percent, 100)
    }

    func testAutoZoomMapsPointerThroughOriginalTexture() throws {
        let frame = TouchRect(x: 0, y: 0, width: 1280, height: 900)
        let edges = try XCTUnwrap(sample(1600, 720, x: 160, y: 0))
        let z = edges.magnification(contentWidth: 1600, contentHeight: 720, width: frame.width, height: frame.height)
        let r = Display.Presentation().picture(contentWidth: 1600, contentHeight: 720,
                                                width: frame.width, height: frame.height, autoZoom: z)
        XCTAssertEqual(r, TouchRect(x: -160, y: 90, width: 1600, height: 720))
        var touches = TouchControls(targets: [TouchTarget(id: "mouse", kind: .pointer(view: frame), frame: frame)])
        touches.setPicture(r)
        XCTAssertFalse(touches.began(1, at: TouchPoint(x: 100, y: 5), time: 0))
        XCTAssertTrue(touches.began(2, at: TouchPoint(x: 240, y: 270), time: 0.1))
        XCTAssertEqual(touches.takeOutput().events, [.place(x: 16384, y: 16384)])
    }
}
