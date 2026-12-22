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

    public enum LaunchPath: Equatable, Sendable {
        case ordinary, guided, shortcut, recovery

        public static func choose(pending: Bool, eligible: Bool, enabled: Bool) -> Self {
            if pending { return .recovery }
            if !eligible { return .ordinary }
            return enabled ? .shortcut : .guided
        }
    }

    /// A setup check never runs the user's shortcut or starts a game. A VPN
    /// restart can briefly hide the path, so remember the network before it.
    public enum SetupRoute: Equatable, Sendable {
        case ordinary, cellular, restore

        public static func choose(builtIn: Bool, hasPairing: Bool, pending: Bool,
                                  cellular: Bool, wasCellular: Bool, wifiOrWired: Bool) -> Self {
            if pending { return .restore }
            guard builtIn, hasPairing, !wifiOrWired else { return .ordinary }
            return cellular || wasCellular ? .cellular : .ordinary
        }
    }

    public static func mobilePath(satisfied: Bool, mobile: Bool, wifi: Bool, wired: Bool,
                                  vpn: Bool, cellularAvailable: Bool) -> Bool {
        satisfied && !wifi && !wired && (mobile || (vpn && cellularAvailable))
    }

    public static func dataRestored(plan: Restore?, onCellular: Bool) -> Bool {
        // A mobile path alone cannot confirm a pending VPN change.
        plan == .data && onCellular
    }

    public enum DataPause: Equatable, Sendable {
        case guided, automatic
    }

    /// relaunch.c only sends launchapplication at step 5. A reply or a failure
    /// at that step could already have launched the app. Never send it twice.
    public enum RestartRetry {
        public enum Pause: Equatable, Sendable {
            case ready(UInt16)
            case stopped(String)
        }

        // No shortcut output or network names belong in a restart report.
        public static func shortcutIssue(_ reply: Reply) -> String? {
            switch reply {
            case .success: return nil
            case .cancelled: return "You canceled the shortcut."
            case .unavailable: return "Playport couldn’t open Shortcuts."
            case .timeout: return "Shortcuts didn’t reply within 60 seconds."
            case .failed: return "The Madeira JIT shortcut reported an error."
            }
        }

        public static func canOffer(step: Int32, continuing: Bool, retried: Bool,
                                    path: LaunchPath, vpn: LoopStart) -> Bool {
            // A dropped companion can be reconnected first. Never displace another VPN.
            (step == 3 || step == 4) && !continuing && !retried && path == .shortcut && vpn != .blocked
        }

        /// The failed step and its numeric codes from relaunch.c's
        /// "<name> failed: [code/sub-code] <message>". Never the message.
        public static func failure(step: Int32, line: String?) -> String {
            guard let match = line?.firstMatch(of: #/failed: \[(-?[0-9]+)/(-?[0-9]+)\]/#) else { return "step \(step)" }
            return "step \(step) [\(match.1)/\(match.2)]"
        }

        /// The VPN was up before the retry. Only restore data, and never
        /// overwrite a previous obligation to restore somebody's VPN.
        public static func recovery(pending: Restore?, handedOff: Bool) -> Restore? {
            pending ?? (handedOff ? .data : nil)
        }
    }

    /// Never let a path update alone start a game under Control Center.
    public struct ResumeGate: Sendable {
        private var stable = 0
        public init() {}
        public mutating func ready(active: Bool, cellular: Bool, offlineChosen: Bool,
                                   restoring: Bool = false, pending: Restore? = nil) -> Bool {
            guard !restoring, pending == nil, active && (cellular || offlineChosen) else {
                stable = 0
                return false
            }
            stable += 1
            return stable >= 3
        }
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

    // The default path can hide a cellular connection behind a VPN. Require a
    // separate cellular observation, then three consecutive quiet samples.
    public enum PauseState: Equatable, Sendable {
        case waitingForData, otherNetwork, waitingForLoop, settling, paused
        public static let requiredSamples = 3

        public static func sample(cellularUnavailable: Bool, defaultUsesCellular: Bool,
                                  wifiOrWired: Bool, loop: Bool, active: Bool,
                                  count: inout Int) -> Self {
            if wifiOrWired { count = 0; return .otherNetwork }
            if !cellularUnavailable || defaultUsesCellular { count = 0; return .waitingForData }
            if !loop { count = 0; return .waitingForLoop }
            if !active { count = 0; return .settling }
            count += 1
            return count >= requiredSamples ? .paused : .settling
        }
    }

    public static func pairingPorts(local: UInt16, cached: UInt16) -> [UInt16] {
        var result: [UInt16] = []
        for port in [local, cached, JitConnection.defaultPort] where
            port >= JitConnection.defaultPort && port != 62078 && !result.contains(port) {
            result.append(port)
        }
        return result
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
