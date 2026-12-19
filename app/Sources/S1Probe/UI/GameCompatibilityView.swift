// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import PlayportKit
import SteamClientKit
import SwiftUI

@MainActor
enum CompatibilityGuide {
    private static let catalog: GameCompatibility = {
        guard let url = Bundle.main.url(forResource: "games", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let reports = try? GameCompatibility(data: data) else { return GameCompatibility() }
        return reports
    }()

    static func check(_ key: StoreGameKey, name: String) -> GameCompatibility.Verdict {
        let blocked = key.store == .epic && EpicAccount.shared.refusal(key.id) != nil
        return catalog.lookup(key, name: name, blocked: blocked)
    }
}

struct CompatibilityBadge: View {
    @Environment(\.usesGamepad) private var pad
    let verdict: GameCompatibility.Verdict

    private var style: (symbol: String, tint: Color) {
        switch verdict.rating {
        case .runs: ("checkmark.circle.fill", PP.ok)
        case .maybe: ("questionmark.circle.fill", PP.accent)
        case .broken: ("xmark.circle.fill", Color(hex: 0xFF9286))
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: style.symbol)
            Text(verdict.rating.rawValue)
            if verdict.alternative != nil { Image(systemName: "arrow.left.arrow.right") }
        }
        .font(.system(size: pad ? 10 : 13, weight: .bold))
        .lineLimit(1).minimumScaleFactor(0.8)
        .foregroundStyle(style.tint)
        .padding(.horizontal, pad ? 6 : 8).padding(.vertical, pad ? 3 : 5)
        .background(.black.opacity(0.84), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Compatibility: \(verdict.rating.rawValue)" + (verdict.alternative == nil ? "" : ", alternative available"))
        .allowsHitTesting(false)
    }
}

struct CompatibilitySummary: View {
    @Environment(\.usesGamepad) private var pad
    let verdict: GameCompatibility.Verdict

    private var explanation: String {
        if verdict.blocked { return "Playport can’t install this copy." }
        guard let date = verdict.updated else { return "Compatibility list unavailable." }
        switch verdict.rating {
        case .runs: return "Reported playable, possibly with issues · \(date)"
        case .maybe: return "No Playport report for this copy."
        case .broken: return "Reported broken · \(date)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                CompatibilityBadge(verdict: verdict).fixedSize()
                Text(explanation).foregroundStyle(PP.soft)
            }
            if let alternative = verdict.alternative {
                Text("Reported to run: \(alternative)").foregroundStyle(PP.ok).fontWeight(.semibold)
            }
        }
        .font(.system(size: pad ? 12 : 16))
        .fixedSize(horizontal: false, vertical: true)
    }
}
