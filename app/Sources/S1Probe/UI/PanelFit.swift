// SPDX-License-Identifier: GPL-3.0-or-later
// Let tall windows reflow. Fit fixed-width panels on either axis.
import PlayportKit
import SwiftUI

struct PanelFit<Content: View>: View {
    /// The usable width the UI was laid out for, in points.
    static var width: CGFloat { 640 }

    @ObservedObject private var nav = AppNavigation.shared
    @ObservedObject private var router = PadRouter.shared
    @ObservedObject private var modal = PadModal.shared

    init(@ViewBuilder content: () -> Content) { self.content = content() }
    let content: Content

    private var flexible: Bool {
        // Full-page sheets can reflow independently of the page underneath.
        if case .launchFailure = modal.content { return true }
        if case .picker = modal.content { return true }
        if modal.content == nil {
            if nav.settings && !nav.settingsControllerMap { return true }
            if nav.gamePanels.last == .options { return true }
        }
        guard !nav.settings && nav.gamePanels.isEmpty && router.controller == nil else { return false }
        if let sheet = modal.content {
            switch sheet {
            case .keyboard, .setupComplete: break
            default: return false
            }
        }
        return nav.setup || nav.signIn || nav.page == .home || nav.page == .library || nav.page == .downloads
    }

    var body: some View {
        GeometryReader { geo in
            let system = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + system.leading + system.trailing,
                              height: geo.size.height + system.top + system.bottom)
            // A side with no inset of its own (the cover panel's, away from its camera)
            // still keeps the page off the panel's rounded edge.
            let insets = EdgeInsets(top: system.top, leading: max(system.leading, Self.side),
                                    bottom: system.bottom, trailing: max(system.trailing, Self.side))
            let layout = WindowLayout(width: full.width - insets.leading - insets.trailing,
                                      height: full.height - insets.top - insets.bottom, flexible: flexible)
            // All three touch tabs can reflow even in a short cover window.
            let touchTab = router.controller == nil && !nav.onGamePage && !nav.settings && !nav.setup
                && !nav.signIn && modal.content == nil
            let usable = full.width - insets.leading - insets.trailing
            let scale = touchTab && usable >= 300 ? CGFloat(1) : layout.scale
            content
                .safeAreaPadding(EdgeInsets(top: insets.top / scale, leading: insets.leading / scale,
                                            bottom: insets.bottom / scale, trailing: insets.trailing / scale))
                .frame(width: full.width / scale, height: full.height / scale)
                .environment(\.panelSide, Self.side / scale)
                .environment(\.compactWindow, layout.compact)
                .scaleEffect(scale)
                .frame(width: full.width, height: full.height)
                .ignoresSafeArea()
                .onAppear { Self.log(full: full, insets: system, scale: scale) }
                // Another panel or a turn, not the frames of an animation (the home
                // indicator's inset going away under a game's launch screen, say).
                .onChange(of: PanelShape(full)) { _, _ in
                    Self.log(full: full, insets: system, scale: scale)
                    AppDelegate.panelChanged()
                }
        }
    }

    /// The least inset at each side, in points.
    static var side: CGFloat { 20 }

    private static func log(full: CGSize, insets: EdgeInsets, scale: CGFloat) {
        WineHostRuntime.appendLog("ui: panel \(Int(full.width))x\(Int(full.height)) pt, safe area "
            + "\(Int(insets.leading))/\(Int(insets.trailing)) at the sides, \(Int(insets.bottom)) below; "
            + "drawn at \(Int((scale * 100).rounded()))% (laid out for \(Int(width)) pt)")
    }
}

/// PanelFit's least inset at each side, in the content's points; 0 outside it.
/// A plain key, not @Entry: the app's build loads no SwiftUI macro plugin (AGENTS.md).
private struct PanelSideKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

/// A panel's shape to 50 points and which way it is turned: what changes when the app
/// moves to another panel or turns, and stays put while an inset animates.
private struct PanelShape: Equatable {
    let width: Int
    let landscape: Bool

    init(_ size: CGSize) {
        width = Int((size.width / 50).rounded())
        landscape = size.width > size.height
    }
}

private struct CompactWindowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var compactWindow: Bool {
        get { self[CompactWindowKey.self] }
        set { self[CompactWindowKey.self] = newValue }
    }

    var panelSide: CGFloat {
        get { self[PanelSideKey.self] }
        set { self[PanelSideKey.self] = newValue }
    }
}

extension View {
    /// The least side inset for a page inside a NavigationStack: the stack is UIKit's,
    /// which hands its pages the window's own safe area and not PanelFit's, so a side
    /// with no inset of its own (an iPhone Duo's panels, away from the camera) would
    /// put the page's edge on the panel's edge.
    func panelSides() -> some View { modifier(PanelSides()) }
}

private struct PanelSides: ViewModifier {
    @Environment(\.panelSide) private var side

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .safeAreaPadding(.leading, max(0, side - geo.safeAreaInsets.leading))
                .safeAreaPadding(.trailing, max(0, side - geo.safeAreaInsets.trailing))
        }
    }
}
