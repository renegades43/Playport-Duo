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
}
