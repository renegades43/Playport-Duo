// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import SteamClientKit
import XCTest
import PlayportKit

final class GameCompatibilityTests: XCTestCase {
    private func catalog() throws -> GameCompatibility {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("site/compatibility/games.json"))
        return try GameCompatibility(data: data)
    }

    func testDifferentEditionsAndStores() throws {
        let reports = try catalog()
        let steam = reports.lookup(.steam(409710), name: "BioShock: Legacy Edition")
        XCTAssertEqual(steam.rating, .broken)
        XCTAssertNotNil(steam.updated)
        XCTAssertEqual(steam.alternative, "BioShock on GOG")
        let gog = reports.lookup(StoreGameKey(store: .gog, id: "2022341186"), name: "Localized")
        XCTAssertEqual(gog.rating, .runs)
        XCTAssertNil(gog.alternative)
        let original = reports.lookup(.steam(7670), name: "BioShock")
        XCTAssertEqual(original.rating, .maybe)
        XCTAssertEqual(original.alternative, "BioShock on GOG")
        XCTAssertNil(reports.lookup(.steam(8870), name: "BioShock Infinite").alternative)
        XCTAssertNil(reports.lookup(.steam(8850), name: "BioShock 2: Legacy Edition").alternative)
    }

    func testNameOnlyFallbackIsStoreSpecific() throws {
        let reports = try catalog()
        let key = StoreGameKey(store: .epic, id: "sample")
        XCTAssertEqual(reports.lookup(key, name: " DEATH’S   DOOR™ ").rating, .runs)
        let denied = reports.lookup(key, name: "Death's Door", blocked: true)
        XCTAssertEqual(denied.rating, .broken)
        XCTAssertTrue(denied.blocked)
        XCTAssertNil(denied.alternative)
        XCTAssertEqual(reports.lookup(.steam(1), name: "Death's Door").rating, .maybe)
        let different = reports.lookup(.steam(1), name: "Tomb Raider")
        XCTAssertEqual(different.rating, .maybe)
        XCTAssertNil(different.alternative)
        let epic = reports.lookup(key, name: "Tomb Raider: Definitive Edition")
        XCTAssertEqual(epic.rating, .broken)
        XCTAssertEqual(epic.alternative, "Tomb Raider on Steam")
    }

    func testFiltersAndMissingData() throws {
        let reports = try catalog()
        let result = reports.lookup(.steam(409710), name: "")
        typealias Filter = GameCompatibility.Filter
        XCTAssertEqual(Filter.allCases.filter { $0.includes(result) }, [.all, .broken, .alternative])
        let unknown = GameCompatibility().lookup(.steam(409710), name: "BioShock Remastered")
        XCTAssertEqual(Filter.allCases.filter { $0.includes(unknown) }, [.all, .maybe])
        XCTAssertNil(unknown.updated)
        XCTAssertThrowsError(try GameCompatibility(data: Data()))
    }
}

extension GameCompatibilityTests {
    func testBioShock2SteamSinglePlayerLaunch() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let json = #"{"appID":8850,"name":"BioShock 2","installDir":"BioShock 2","buildID":7,"depots":[{"depotID":8851,"gid":42}],"files":2,"bytes":1234,"skippedDepots":[],"skippedSymlinks":0,"installedAt":"2026-09-24T00:00:00Z"}"#
        var receipt = try JSONDecoder().decode(InstallReceipt.self, from: Data(json.utf8))
        receipt.executable = "sp/builds/binaries/bioshock2launcher.exe"
        let cohort = Cohort(titles: [])
        func scan(_ previous: Catalog = Catalog()) -> Catalog {
            Adoption.scan(games: root, cohort: cohort, receipts: [receipt], previous: previous)
        }

        let launcher = #"SP\Builds\Binaries\Bioshock2Launcher.exe"#
        let sp = root.appendingPathComponent("BioShock 2/SP/Builds/Binaries")
        let mp = root.appendingPathComponent("BioShock 2/MP/Builds/Binaries")
        var pe = Data(repeating: 0, count: 0x40)
        pe[0] = 0x4d
        pe[1] = 0x5a
        pe[0x3c] = 0x40
        pe.append(contentsOf: [0x50, 0x45, 0, 0, 0x4c, 0x01])
        for dir in [sp, mp] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try pe.write(to: dir.appendingPathComponent("Bioshock2Launcher.exe"))
        }
        try pe.write(to: mp.appendingPathComponent("BioShock2.exe"))
        let first = scan()
        XCTAssertEqual(first.title(id: "app-8850")?.executable, launcher)
        let game = sp.appendingPathComponent("BioShock2.exe")
        try Data("incomplete".utf8).write(to: game)
        XCTAssertEqual(scan().title(id: "app-8850")?.executable, launcher)
        try pe.write(to: game)

        var direct = scan(first)
        let title = try XCTUnwrap(direct.title(id: "app-8850"))
        XCTAssertEqual(title.singlePlayerLauncher, launcher)
        XCTAssertEqual(title.executableMachine, 0x14c)
        XCTAssertEqual(try title.launchPlan(cohort: cohort).exe, #"Games\BioShock 2\SP\Builds\Binaries\BioShock2.exe"#)
        direct.update("app-8850") { $0.chosenExecutable = launcher; $0.playSeconds = 31 }
        var restored = scan(try JSONDecoder().decode(Catalog.self, from: JSONEncoder().encode(direct)))
        XCTAssertEqual(restored.title(id: "app-8850")?.executable, launcher)
        XCTAssertEqual(restored.title(id: "app-8850")?.playSeconds, 31)
        restored.update("app-8850") { $0.chosenExecutable = nil }
        XCTAssertEqual(scan(restored).title(id: "app-8850")?.executable, title.executable)

        receipt.arguments = "-special"
        XCTAssertEqual(scan().title(id: "app-8850")?.executable, launcher)
        receipt.arguments = nil
        receipt.appID = 409720
        XCTAssertEqual(scan().title(id: "app-409720")?.executable, launcher)
        receipt.appID = 8850
        receipt.executable = "MP/Builds/Binaries/Bioshock2Launcher.exe"
        XCTAssertEqual(scan().title(id: "app-8850")?.executable, #"MP\Builds\Binaries\Bioshock2Launcher.exe"#)
    }

    func testWitcherGuestAndOverrides() {
        let game = WitcherDisplay.defaults.settings
        let global = LaunchSettings(screen: "720", aspect: "phone", frameLimit: 60)
        let choice = LaunchSettings.resolve(game: game, global: global)
        XCTAssertEqual(choice.guestScreen, "16:9@540")
        XCTAssertEqual(choice.frameLimit, 30)
        let own = LaunchSettings(screen: "900", frameLimit: 45).over(game)
        XCTAssertEqual(LaunchSettings.resolve(game: own, global: global).guestScreen, "16:9@900")
        XCTAssertEqual(LaunchSettings.resolve(game: own, global: global).frameLimit, 45)
        XCTAssertTrue(WitcherDisplay.applies(appID: 292030, exe: #"C:\Games\The Witcher 3\bin\x64\Witcher3.exe"#))
        XCTAssertFalse(WitcherDisplay.applies(appID: 292030, exe: "bin/x64_dx12/witcher3.exe"))
        XCTAssertFalse(WitcherDisplay.applies(appID: 8850, exe: "bin/x64/witcher3.exe"))
    }

    private func withWitcherFolder(_ test: (WitcherDisplay, URL, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = root.appendingPathComponent("The Witcher 3/user.settings")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try test(WitcherDisplay(documents: root, state: root.appendingPathComponent("state")), file, root)
    }

    func testWitcherRestoresExactPCSettingsAfterInterruption() throws {
        try withWitcherFolder { display, file, root in
            let original = Data("\u{feff}[Viewport]\r\nResolution=\"3440x1440\"\r\nOther=5\r\nfullscreenmode = 2\r\nVSync=true\r\n[Video]\r\nResolution=7\r\n".utf8)
            try original.write(to: file)
            XCTAssertTrue(try display.begin())
            XCTAssertTrue(display.pending)
            XCTAssertThrowsError(try display.begin())
            let active = try String(contentsOf: file, encoding: .utf8)
            XCTAssertTrue(active.contains("Resolution=\"-1x-1\"\r\nFullScreenMode=1\r\nVSync=false\r\nOther=5"))
            XCTAssertFalse(active.contains("3440"))
            XCTAssertTrue(active.contains("[Video]\r\nResolution=7"))
            try WitcherDisplay(documents: root, state: root.appendingPathComponent("state")).restore()
            XCTAssertFalse(display.pending)
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }

    func testWitcherRestoresOnlyManagedKeys() throws {
        try withWitcherFolder { display, file, _ in
            try Data("[Viewport]\nResolution=\"3440x1440\"\nGamma=1\n[Input]\nPad=0".utf8).write(to: file)
            XCTAssertTrue(try display.begin())
            try Data("[Viewport]\nVsync=false\nResolution=\"960x540\"\nGamma=2\n[Input]\nPad=1".utf8).write(to: file)
            try display.restore()
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8),
                           "[Viewport]\nResolution=\"3440x1440\"\nGamma=2\n[Input]\nPad=1")
        }
    }

    func testWitcherSkipsMissingAndRejectsUnsafeSettings() throws {
        try withWitcherFolder { display, file, root in
            XCTAssertFalse(try display.begin())
            let target = root.appendingPathComponent("other")
            let contents = Data("[Video]\nName=X".utf8)
            try contents.write(to: target)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
            XCTAssertThrowsError(try display.begin())
            XCTAssertEqual(try Data(contentsOf: target), contents)
            try FileManager.default.removeItem(at: file)
            try Data("[Viewport]\n[Viewport]".utf8).write(to: file)
            XCTAssertThrowsError(try display.begin())
            XCTAssertFalse(display.pending)
        }
    }

    func testWitcherPutsBackSettingsRemovedDuringPlay() throws {
        try withWitcherFolder { display, file, _ in
            let original = Data("[Viewport]\nResolution=\"3440x1440\"".utf8)
            try original.write(to: file)
            XCTAssertTrue(try display.begin())
            try FileManager.default.removeItem(at: file)
            try display.restore()
            XCTAssertEqual(try Data(contentsOf: file), original)
            XCTAssertFalse(display.pending)
        }
    }

    func testWitcherRestoresOverDamagedOrMissingSettings() throws {
        let original = Data("[Viewport]\nResolution=\"3440x1440\"\n[Video]\nVolume=4".utf8)
        let damaged: [Data?] = [nil, Data(), Data([0]), Data("no sections".utf8)]
        for contents in damaged {
            try withWitcherFolder { display, file, _ in
                try original.write(to: file)
                XCTAssertTrue(try display.begin())
                if let contents { try contents.write(to: file) } else {
                    try FileManager.default.removeItem(at: file.deletingLastPathComponent())
                }
                try display.restore()
                XCTAssertEqual(try Data(contentsOf: file), original)
                XCTAssertFalse(display.pending)
            }
        }
    }

    func testWitcherKeepsJournalIfSettingsBecomeALink() throws {
        try withWitcherFolder { display, file, root in
            try Data("[Video]\nVolume=4".utf8).write(to: file)
            XCTAssertTrue(try display.begin())
            let target = root.appendingPathComponent("other")
            try Data("[Video]\nName=X".utf8).write(to: target)
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
            XCTAssertThrowsError(try display.restore())
            XCTAssertTrue(display.pending)
        }
    }
}
