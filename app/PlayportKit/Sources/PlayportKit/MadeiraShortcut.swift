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

    public enum Step: Int, Sendable {
        case install, editLoop, test

        public func previous(loop: Bool) -> Step? {
            switch self {
            case .install: return nil
            case .editLoop: return .install
            case .test: return loop ? .editLoop : .install
            }
        }

        public func number(loop: Bool) -> Int {
            self == .test && !loop ? 2 : rawValue + 1
        }
    }

    public enum TestState: Equatable, Sendable {
        case pairing, checking, disconnectWiFi, turnOnData, ready

        public static func current(paired: Bool, checking: Bool, wifi: Bool, cellular: Bool) -> Self {
            if !paired { return .pairing }
            if checking { return .checking }
            if wifi { return .disconnectWiFi }
            return cellular ? .ready : .turnOnData
        }
    }

    // Only suggest a change when the selected app cannot be opened and the
    // other one can. A scheme match does not prove VPN configuration or consent.
    public static func suggestSwitch(loop: Bool, hasLoop: Bool, hasLocal: Bool) -> Bool {
        loop ? !hasLoop && hasLocal : !hasLocal && hasLoop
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

    // A VPN that routes all traffic can also route the debug address. Only
    // reuse a route in the companion subnet. Never disconnect an existing VPN.
    public enum LoopStart: Equatable, Sendable {
        case connect, keep, blocked

        public static func plan(loopRoute: Bool, tunnel: Bool, other: Bool) -> Self {
            if loopRoute { return .keep }
            return tunnel || other ? .blocked : .connect
        }
    }

    public static let start = "start cellular"
    public enum Restore: String, Sendable {
        case data = "done cellular"
        case disconnect = "done cellular vpn-off"
        case previous = "done cellular vpn-restore"
        // Internal recovery markers, never sent to Shortcuts.
        case dataThenStopLoop = "duo.restore-data-then-stop"
        case stopLoop = "duo.stop"

        public var shortcutInput: String? {
            switch self {
            case .dataThenStopLoop: return Self.data.rawValue
            case .stopLoop: return nil
            default: return rawValue
            }
        }

        public var afterData: Self? {
            self == .dataThenStopLoop ? .stopLoop : nil
        }

        public static func beforeStart(manageLoop: Bool, openedHere: Bool) -> Self {
            guard openedHere else { return .data }
            return manageLoop ? .dataThenStopLoop : .disconnect
        }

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
            guard input == start || Restore(rawValue: input)?.shortcutInput == input else { return nil }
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
