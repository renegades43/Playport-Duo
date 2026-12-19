// SPDX-License-Identifier: GPL-3.0-or-later
// Shortcuts protocol documented in willfaust/Madeira, docs/JIT.md.
// Keep callback handling independent of UIKit so it can be exercised on the host.
import Foundation

public enum MadeiraShortcut {
    public static let install = URL(string: "https://www.icloud.com/shortcuts/0cd955d14dd240e3aa3fed5fa9248a37")!
    public static let name = "Madeira JIT"
    public static var editor: URL? {
        var link = URLComponents()
        link.scheme = "shortcuts"
        link.host = "open-shortcut"
        link.queryItems = [URLQueryItem(name: "name", value: name)]
        return link.url
    }

    public enum Step: Equatable, Sendable {
        case install, editLoop, test
    }

    // Only explicit confirmations advance the guide. Opening a URL doesn't
    // tell us whether the person actually installed or edited the shortcut.
    public static func step(added: Bool, loop: Bool, edited: Bool) -> Step {
        if !added { return .install }
        return loop && !edited ? .editLoop : .test
    }

    public static func canEnable(ready: Bool, restoreAcknowledged: Bool,
                                 cellularReturned: Bool, sameProvider: Bool) -> Bool {
        ready && restoreAcknowledged && cellularReturned && sameProvider
    }

    public static let start = "start cellular"
    public enum Restore: String, Sendable {
        case data = "done cellular"
        case disconnect = "done cellular vpn-off"
        case previous = "done cellular vpn-restore"

        public static func plan(connectedByApp: Bool, previous: String, companion: String) -> Self {
            let old = previous.trimmingCharacters(in: .whitespacesAndNewlines)
            if old.isEmpty { return .disconnect }
            if old.caseInsensitiveCompare(companion) == .orderedSame {
                return connectedByApp ? .disconnect : .data
            }
            return .previous
        }
    }

    public static func shouldRun(enabled: Bool, builtIn: Bool, satisfied: Bool,
                                 cellular: Bool, wifi: Bool, wired: Bool) -> Bool {
        enabled && builtIn && cellularOnly(satisfied: satisfied, cellular: cellular, wifi: wifi, wired: wired)
    }

    public static func cellularOnly(satisfied: Bool, cellular: Bool, wifi: Bool, wired: Bool) -> Bool {
        satisfied && cellular && !wifi && !wired
    }

    public enum Reply: Equatable, Sendable {
        case success(String), cancelled, failed, timeout, unavailable
    }

    public struct Request: Sendable {
        private let id = UUID().uuidString
        public init() {}

        public func url(input: String) -> URL? {
            guard input == start || Restore(rawValue: input) != nil else { return nil }
            var link = URLComponents()
            link.scheme = "shortcuts"
            link.host = "x-callback-url"
            link.path = "/run-shortcut"
            link.queryItems = [
                URLQueryItem(name: "name", value: name),
                URLQueryItem(name: "input", value: "text"),
                URLQueryItem(name: "text", value: input)
            ] + ["success", "cancel", "error"].map {
                URLQueryItem(name: "x-" + $0, value: "playport://jit-network/\(id)/\($0)")
            }
            return link.url
        }

        // Only a reply to the current operation. Never interpret a callback as a command.
        public func parse(_ url: URL) -> Reply? {
            guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  parts.scheme == "playport", parts.host == "jit-network",
                  parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil else { return nil }
            switch parts.percentEncodedPath {
            case "/\(id)/success":
                return .success(parts.queryItems?.first { $0.name == "result" }?.value ?? "")
            case "/\(id)/cancel": return .cancelled
            case "/\(id)/error": return .failed
            default: return nil
            }
        }
    }
}
