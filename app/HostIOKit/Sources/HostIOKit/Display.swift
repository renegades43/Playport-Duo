// SPDX-License-Identifier: GPL-3.0-or-later
/// The title's screen: the display mode the guest is offered, and where its
/// swap chain lands on the phone. A title runs landscape; the guest gets one
/// mode with the panel's aspect (MADEIRA_SCREEN_W/H, which the runtime's
/// virtual monitor, metrics and mode list follow), and whatever size the game
/// then renders is aspect-fitted by default.
public enum Display {
    /// The guest's screen for a panel of `long` × `short` native pixels, from
    /// a screen spec: nil, "" or "native" gives the panel itself, "<rows>" (for
    /// example "720") the panel's aspect at that many rows, "4:3" the runtime's
    /// old 1024×768, "WxH" exactly that, and "A:B@level" a level ("native" or
    /// rows) in the A:B shape: native is the largest A:B rectangle inside the
    /// panel, rows that many rows at A:B (at most native's). Width and height
    /// are even. nil for a spec it cannot read.
    public static func guestSize(panelLong long: Int, panelShort short: Int, spec: String?) -> (Int, Int)? {
        guard long > 0, short > 0 else { return nil }
        let (w, h) = (max(long, short), min(long, short))
        switch spec?.lowercased() ?? "" {
        case "", "native":
            return (even(Double(w)), even(Double(h)))
        case let s where Int(s) != nil:
            guard let rows = Int(s), (200...h).contains(rows) else { return nil }
            return (even(Double(rows) * Double(w) / Double(h)), even(Double(rows)))
        case "4:3":
            return (1024, 768)
        case let s where s.contains("@"):
            let parts = s.split(separator: "@", omittingEmptySubsequences: false)
            let ratio = parts[0].split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, ratio.count == 2, let a = Int(ratio[0]), let b = Int(ratio[1]),
                  (1...100).contains(a), (1...100).contains(b) else { return nil }
            // The largest a:b rectangle inside the panel.
            let (fw, fh) = w * b > h * a ? (Double(h) * Double(a) / Double(b), Double(h))
                                         : (Double(w), Double(w) * Double(b) / Double(a))
            // Even numbers down, so it stays inside the panel.
            if parts[1] == "native" { return (Int(fw / 2) * 2, Int(fh / 2) * 2) }
            guard let rows = Int(parts[1]), rows >= 200, Double(rows) <= fh else { return nil }
            return (even(Double(rows) * Double(a) / Double(b)), even(Double(rows)))
        case let s:
            let parts = s.split(separator: "x")
            guard parts.count == 2, let sw = Int(parts[0]), let sh = Int(parts[1]),
                  (320...8192).contains(sw), (200...8192).contains(sh) else { return nil }
            return (sw, sh)
        }
    }

    /// A saved resolution may exceed a smaller window after resizing.
    /// Fit it at native size in the same aspect instead of falling back to 4:3.
    public static func launchSize(panelLong w: Int, panelShort h: Int, spec: String?) -> (Int, Int)? {
        if let exact = guestSize(panelLong: w, panelShort: h, spec: spec) { return exact }
        guard let spec else { return nil }
        let parts = spec.split(separator: "@", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let rows = Int(parts.last ?? ""), rows >= 200 else { return nil }
        let fallback = parts.count == 2 ? String(parts[0]) + "@native" : "native"
        return guestSize(panelLong: w, panelShort: h, spec: fallback)
    }

    public enum Scaling: String, CaseIterable, Sendable {
        case fit, fill, stretch
    }

    /// Placement of the entire guest texture, including cropped pixels. Both
    /// touch paths use this unclipped rectangle. Zoom also covers titles that
    /// draw their own black borders inside the texture.
    public struct Presentation: Equatable, Sendable {
        public let mode: Scaling
        public let percent: Int
        public let verticalPercent: Int
        public var verticalZoom: Double { Double(verticalPercent) / 100 }
        public var zoom: Double { Double(percent) / 100 }

        public init(mode: Scaling = .fit, percent: Int = 100, verticalPercent: Int? = nil) {
            self.mode = mode
            self.percent = min(200, max(100, percent))
            self.verticalPercent = mode == .stretch ? min(200, max(100, verticalPercent ?? percent)) : self.percent
        }

        public func picture(contentWidth cw: Double, contentHeight ch: Double,
                            width: Double, height: Double) -> TouchRect {
            var w = width, h = height
            if mode != .stretch, cw > 0, ch > 0, width > 0, height > 0 {
                let x = width / cw, y = height / ch
                let scale = mode == .fit ? min(x, y) : max(x, y)
                w = cw * scale
                h = ch * scale
            }
            w *= zoom
            h *= verticalZoom
            return TouchRect(x: (width - w) / 2, y: (height - h) / 2, width: w, height: h)
        }
    }

    public static func aspectFit(contentWidth cw: Double, contentHeight ch: Double,
                                 width: Double, height: Double) -> (Double, Double, Double, Double) {
        let r = Presentation().picture(contentWidth: cw, contentHeight: ch, width: width, height: height)
        return (r.x, r.y, r.width, r.height)
    }

    /// Unity's own screen switches, to append to a Unity title's arguments so
    /// it opens full screen at the guest's screen size instead of the window
    /// size it saved last time; none when the launch already sets any of them.
    public static func unityScreenArgs(existing: [String], width: Int, height: Int) -> [String] {
        let own = ["-screen-", "-window-mode", "-popupwindow"]
        if existing.contains(where: { a in own.contains { a.lowercased().hasPrefix($0) } }) { return [] }
        return ["-screen-fullscreen", "1", "-screen-width", String(width), "-screen-height", String(height)]
    }

    private static func even(_ v: Double) -> Int { Int((v / 2).rounded()) * 2 }
}
