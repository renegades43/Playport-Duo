// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import SteamClientKit

/// Offline snapshot of Playport's public reports. A related title can be a
/// suggestion, but never supplies another copy's rating.
public struct GameCompatibility: Sendable {
    public enum Rating: String, Sendable {
        case runs = "Runs", maybe = "Maybe", broken = "Broken"
    }

    public struct Verdict: Sendable {
        public let rating: Rating
        public let alternative: String?
        public let updated: String?
        public let blocked: Bool
    }

    public enum Filter: String, CaseIterable, Sendable {
        case all = "All ratings", runs = "Runs", maybe = "Maybe", broken = "Broken", alternative = "Has an alternative"

        public func includes(_ verdict: Verdict) -> Bool {
            switch self {
            case .all: true
            case .runs: verdict.rating == .runs
            case .maybe: verdict.rating == .maybe
            case .broken: verdict.rating == .broken
            case .alternative: verdict.alternative != nil
            }
        }
    }

    private struct Snapshot: Decodable {
        let updated: String
        let games: [Report]
    }

    private struct Report: Decodable, Sendable {
        let name: String
        let store: String
        let id: String?
        let status: String
    }

    private var byID: [StoreGameKey: Report] = [:]
    private var byName: [Store: [String: Report]] = [:]
    private var playable: [String: [Report]] = [:]
    private var updated: String?

    public init() {}

    public init(data: Data) throws {
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        updated = snapshot.updated
        for report in snapshot.games {
            guard let store = Store(rawValue: report.store), store != .local,
                  report.status == "runs" || report.status == "broken" else { continue }
            let title = Self.normalize(report.name)
            if let id = report.id, !id.isEmpty {
                byID[StoreGameKey(store: store, id: id)] = report
            } else {
                // Epic and Battle.net reports can have only a store and title.
                byName[store, default: [:]][title] = report
            }
            if report.status == "runs" {
                playable[Self.family(title), default: []].append(report)
            }
        }
    }

    public func lookup(_ key: StoreGameKey, name: String, blocked: Bool = false) -> Verdict {
        let report = byID[key] ?? byName[key.store]?[Self.normalize(name)]
        if !blocked, report?.status == "runs" {
            return Verdict(rating: .runs, alternative: nil, updated: updated, blocked: blocked)
        }
        let title = Self.normalize(report?.name ?? name)
        let other = playable[Self.family(title)]?.first {
            $0.store != key.store.rawValue || Self.normalize($0.name) != title
        }
        let alternative = other.flatMap { copy in
            Store(rawValue: copy.store).map { "\(copy.name) on \($0.label)" }
        }
        return Verdict(rating: !blocked && report == nil ? .maybe : .broken, alternative: alternative, updated: updated, blocked: blocked)
    }

    private static func normalize(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "™", with: "").replacingOccurrences(of: "®", with: "")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Only known editions. Never strip sequel numbers, demo or remake suffixes.
    private static func family(_ name: String) -> String {
        switch name {
        case "bioshock remastered", "bioshock: legacy edition", "bioshock legacy edition": "bioshock"
        case "tomb raider: definitive edition", "tomb raider definitive edition": "tomb raider"
        case "neverwinter nights diamond", "neverwinter nights: enhanced edition": "neverwinter nights"
        default: name
        }
    }
}
