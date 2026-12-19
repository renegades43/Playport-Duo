// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
import PlayportKit

final class WindowLayoutTests: XCTestCase {
    func testCoverTurnsWithThePhoneAndReflows() {
        XCTAssertTrue(WindowLayout.allowsRotation(model: "iPhone19,4", largePanel: false))
        XCTAssertTrue(WindowLayout.allowsRotation(model: "iPhone19,4", largePanel: true))
        XCTAssertFalse(WindowLayout.allowsRotation(model: "iPhone15,5", largePanel: false))
        XCTAssertTrue(WindowLayout.allowsRotation(model: "unknown", largePanel: true))
        XCTAssertTrue(WindowLayout(width: 426, height: 610, flexible: true).compact)
        XCTAssertFalse(WindowLayout(width: 610, height: 426, flexible: true).compact)
    }

    func testFoldedPortraitKeepsTextAtNativeSize() {
        for (w, h) in [(312.0, 412.0), (312, 459), (352, 512), (429, 635)] {
            let cover = WindowLayout(width: w, height: h, flexible: true)
            XCTAssertTrue(cover.compact)
            XCTAssertEqual(cover.scale, 1)
        }
        XCTAssertFalse(WindowLayout(width: 512, height: 352, flexible: true).compact)
        XCTAssertFalse(WindowLayout(width: 312, height: 412, flexible: false).compact)
    }

    func testHalfDuoReflowsAtNativeSize() {
        let half = WindowLayout(width: 429, height: 635, flexible: true)
        XCTAssertTrue(half.compact)
        XCTAssertEqual(half.scale, 1)
        XCTAssertFalse(WindowLayout(width: 911, height: 635, flexible: true).compact)
    }

    func testFixedPanelsFitPortraitAndShortWindows() {
        for (w, h) in [(429.0, 635.0), (280, 500), (710, 240), (920, 640)] {
            let fit = WindowLayout(width: w, height: h, flexible: false)
            XCTAssertFalse(fit.compact)
            XCTAssertLessThanOrEqual(fit.scale * 640, w + 0.01)
            XCTAssertLessThanOrEqual(fit.scale * 320, h + 0.01)
        }
    }

    func testControllerTakesOverTheSplit() {
        let tall = CGSize(width: 469, height: 669)
        XCTAssertEqual(WindowLayout.gameSize(tall, split: true), CGSize(width: 469, height: 335))
        XCTAssertEqual(WindowLayout.gameSize(tall, split: false), tall)
        XCTAssertTrue(WindowLayout.splitPad(enabled: true, connected: false, size: tall))
        XCTAssertFalse(WindowLayout.splitPad(enabled: true, connected: true, size: tall))
        XCTAssertFalse(WindowLayout.splitPad(enabled: false, connected: false, size: tall))
        XCTAssertFalse(WindowLayout.splitPad(enabled: true, connected: false, size: CGSize(width: 320, height: 650)))
        XCTAssertFalse(WindowLayout.splitPad(enabled: true, connected: false, size: CGSize(width: 951, height: 669)))
    }

    func testPerformanceChangesStayLocal() {
        var settings = LaunchSettings()
        settings.virtualPad = true
        let original = settings
        settings.applyPerformancePreset("light")
        XCTAssertEqual(settings.screen, "540")
        XCTAssertEqual(settings.frameLimit, 30)
        settings.applyPerformancePreset("smooth")
        XCTAssertEqual(settings.frameLimit, 60)
        settings.applyPerformancePreset("balanced")
        XCTAssertEqual(settings.screen, "720")
        settings.applyPerformancePreset("inherit")
        XCTAssertEqual(settings, original)
    }
}

extension WindowLayoutTests {
    func testTouchLibraryAdaptsToWindow() {
        for (width, expected) in [(312, 1), (395, 1), (396, 2), (429, 2), (629, 2), (780, 3), (911, 3), (1100, 4)] {
            let layout = TouchLayout(width: CGFloat(width), height: 588)
            XCTAssertEqual(layout.columns, expected)
            XCTAssertEqual(CGFloat(expected) * layout.tileWidth + CGFloat(expected - 1) * TouchLayout.gap,
                           CGFloat(width), accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(layout.artHeight, 88)
        }
    }

    func testUnfoldedTouchHomeUsesHeightAndBiggerCovers() {
        let open = TouchLayout(width: 911, height: 565)
        XCTAssertTrue(open.wide)
        XCTAssertEqual(open.homeColumns, 4)
        XCTAssertGreaterThan(open.heroHeight, 270)
        XCTAssertGreaterThan(open.tileWidth, 280)
        XCTAssertGreaterThan(open.artHeight, 125)
        let folded = TouchLayout(width: 312, height: 410)
        XCTAssertFalse(folded.wide)
        XCTAssertEqual(folded.homeColumns, 1)
        XCTAssertEqual(TouchLayout(width: 429, height: 560).homeColumns, 2)
        XCTAssertGreaterThan(TouchLayout(width: 0, height: 0).tileWidth, 0)
    }
}
