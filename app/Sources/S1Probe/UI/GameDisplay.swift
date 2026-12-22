// SPDX-License-Identifier: GPL-3.0-or-later
import Combine
import HostIOKit
import PlayportKit
import SwiftUI

extension Display.Scaling {
    var label: String { rawValue.capitalized }

    var explanation: String {
        switch self {
        case .auto: "Trim black borders and keep the picture proportional."
        case .fit: "Keep the whole picture at 100%."
        case .fill: "Crop the edges to fill the screen."
        case .stretch: "Resize each side independently."
        }
    }
}

extension Display.Presentation {
    func selecting(_ newMode: Display.Scaling) -> Self {
        newMode == mode ? self : Self(mode: newMode)
    }

    func zoomed(to amount: Int, vertical: Bool) -> Self {
        Self(mode: mode, percent: vertical ? percent : amount,
             verticalPercent: vertical ? amount : verticalPercent)
    }

    var summary: String {
        if mode == .auto { return mode.label }
        let size = percent == verticalPercent ? "\(percent)%" : "\(percent)×\(verticalPercent)%"
        return "\(mode.label) · \(size)"
    }
}

/// Separate from the guest resolution. A title can change resolution on its own
/// and still use the same presentation for each frame and on either panel.
@MainActor
final class GameDisplay: ObservableObject {
    static let shared = GameDisplay()
    private let defaults = UserDefaults.standard
    @Published private var temporary = Display.Presentation()
    private func key(_ id: String) -> String { "duo.presentation." + id }

    func defaultValue(for id: String?) -> Display.Presentation {
        Display.Presentation(mode: id == WitcherDisplay.titleID ? .fit : .auto)
    }

    func value(for id: String?) -> Display.Presentation {
        guard let id else { return temporary }
        guard let data = defaults.dictionary(forKey: key(id)),
              let raw = data["mode"] as? String, let mode = Display.Scaling(rawValue: raw) else {
            return defaultValue(for: id)
        }
        return Display.Presentation(mode: mode, percent: data["zoom"] as? Int ?? 100,
                                    verticalPercent: data["height"] as? Int)
    }

    func save(_ value: Display.Presentation, for id: String?) {
        guard self.value(for: id) != value else { return }
        if let id {
            objectWillChange.send()
            if value == defaultValue(for: id) {
                defaults.removeObject(forKey: key(id))
            } else {
                let data: [String: Any] = ["mode": value.mode.rawValue, "zoom": value.percent,
                                           "height": value.verticalPercent]
                defaults.set(data, forKey: key(id))
            }
        } else {
            temporary = value
        }
        if TitleLaunch.shared.titleID == id { GameSurfaceView.current?.presentPicture(value) }
    }
}

struct GameDisplayRows: View {
    let titleID: String
    let context: String
    @ObservedObject private var store = GameDisplay.shared

    var body: some View {
        let value = store.value(for: titleID)
        let changed = value != store.defaultValue(for: titleID)
        PadRow(id: "opt:display", title: "Display mode", subtitle: "Adjust live with a three-finger tap in game",
               value: value.mode.label, accessory: .chevron, changed: changed, style: .plain,
               reset: changed ? { store.save(store.defaultValue(for: titleID), for: titleID) } : nil) {
            PadModal.shared.picker(
                title: "Display mode", context: context, note: "Auto checks the game for black borders. Fit shows the original frame.",
                options: Display.Scaling.allCases.map { PadOption(id: $0.rawValue, label: $0.label, detail: $0.explanation) },
                selected: value.mode.rawValue) { raw in
                    guard let mode = Display.Scaling(rawValue: raw) else { return }
                    store.save(value.selecting(mode), for: titleID)
                }
        }
        if value.mode != .auto { zoomRow(value, vertical: false) }
        if value.mode == .stretch { zoomRow(value, vertical: true) }
    }

    private func zoomRow(_ value: Display.Presentation, vertical: Bool) -> some View {
        let name = vertical ? "Height" : value.mode == .stretch ? "Width" : "Zoom"
        let current = vertical ? value.verticalPercent : value.percent
        let update: (Int) -> Void = { store.save(value.zoomed(to: $0, vertical: vertical), for: titleID) }
        let options = Set(stride(from: 100, through: 200, by: 5)).union([current, 168]).sorted()
        return PadRow(id: vertical ? "opt:height" : "opt:zoom", title: name, value: "\(current)%",
                      accessory: .chevron, changed: current != 100, style: .plain,
                      reset: current == 100 ? nil : { update(100) }, adjust: { update(current + $0) }) {
            PadModal.shared.picker(
                title: name, context: context, note: "Zooming in can hide game menus. Choose 100% to undo it.",
                options: options.map { PadOption(id: String($0), label: "\($0)%") },
                selected: String(current)) { if let amount = Int($0) { update(amount) } }
        }
    }
}

/// A small panel over the paused frame. The rest of the game stays visible.
struct LiveGameDisplay: View {
    @Environment(\.usesGamepad) private var gamepad
    @ObservedObject private var store = GameDisplay.shared
    @ObservedObject private var model = InGameMenu.shared
    private var id: String? { TitleLaunch.shared.titleID }
    private var value: Display.Presentation { store.value(for: id) }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { model.press(.b) }
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(Display.Scaling.allCases, id: \.rawValue) { mode in
                        Button {
                            model.displayRow = 0
                            store.save(value.selecting(mode), for: id)
                        } label: {
                            Text(mode.label).lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, minHeight: 48)
                                .foregroundStyle(mode == value.mode ? PP.background : PP.text)
                                .background(mode == value.mode ? PP.text : PP.background, in: Capsule())
                                .contentShape(Rectangle())
                        }
                    }
                }
                .padding(3).overlay { ring(0) }
                Text(value.mode.explanation).foregroundStyle(PP.soft).font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
                if value.mode != .auto { adjustment(vertical: false) }
                if value.mode == .stretch { adjustment(vertical: true) }
                HStack {
                    Button { model.press(.y) } label: { Text("Reset").frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle()) }
                    Button { model.press(.b) } label: { Text("Back").frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle()) }
                    Button { model.resume() } label: {
                        Text("Resume").frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(PP.onAccent).background(PP.accent, in: Capsule())
                    }
                }
                .frame(minHeight: 44).padding(.horizontal, 10)
            }
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(PP.text)
            .buttonStyle(.plain)
            .padding(12).frame(maxWidth: 480)
            .background(PP.surface.opacity(0.96), in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    private func ring(_ row: Int) -> some View {
        RoundedRectangle(cornerRadius: 14)
            .stroke(gamepad && model.displayRow == row ? PP.accent : Color.clear, lineWidth: 2)
            .allowsHitTesting(false)
    }

    private func adjustment(vertical: Bool) -> some View {
        let row = vertical ? 2 : 1
        let current = vertical ? value.verticalPercent : value.percent
        let title = vertical ? "Height" : value.mode == .stretch ? "Width" : "Zoom"
        return HStack(spacing: 6) {
            Text("\(title) \(current)%").monospacedDigit().font(.system(size: 13, weight: .medium))
                .frame(width: 90, alignment: .leading)
            Button { model.displayRow = row; model.press(.left) } label: {
                Image(systemName: "minus").frame(width: 40, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Decrease " + title)
            Slider(value: Binding(get: { Double(current) }, set: { amount in
                model.displayRow = row
                store.save(value.zoomed(to: Int(amount.rounded()), vertical: vertical), for: id)
            }), in: 100...200, step: 1).tint(PP.accent).accessibilityLabel(title)
            Button { model.displayRow = row; model.press(.right) } label: {
                Image(systemName: "plus").frame(width: 40, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Increase " + title)
        }
        .padding(.horizontal, 6).overlay { ring(row) }
    }
}
