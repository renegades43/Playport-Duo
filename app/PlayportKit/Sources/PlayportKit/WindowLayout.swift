// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The usable window, independently of the underlying display or orientation.
public struct WindowLayout: Sendable {
    public let compact: Bool
    public let scale: CGFloat

    public init(width: CGFloat, height: CGFloat, flexible: Bool) {
        compact = flexible && width < 640 && (height >= 460 || (height >= 365 && height > width))
        let minimum: CGFloat = compact ? 300 : 640
        scale = width > 0 && height > 0 ? min(1, width / minimum, height / 320) : 1
    }

    public static func allowsRotation(model: String, largePanel: Bool) -> Bool {
        model == "iPhone19,4" || largePanel
    }

    public static func gameSize(_ size: CGSize, split: Bool) -> CGSize {
        CGSize(width: size.width, height: split ? (size.height * 0.5).rounded() : size.height)
    }

    public static func splitPad(enabled: Bool, connected: Bool, size: CGSize) -> Bool {
        enabled && !connected && size.height > size.width && size.width >= 400 && size.height >= 600
    }
}

extension LaunchSettings {
    public mutating func applyPerformancePreset(_ id: String) {
        switch id {
        case "light": screen = "540"; frameLimit = 30
        case "smooth": screen = "540"; frameLimit = 60
        case "balanced": screen = "720"; frameLimit = 60
        case "inherit": screen = nil; frameLimit = nil
        default: break
        }
    }
}
