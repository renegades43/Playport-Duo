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
