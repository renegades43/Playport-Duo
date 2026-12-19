// SPDX-License-Identifier: GPL-3.0-or-later
// Why built-in JIT's readiness check failed, in a player's words. The helper
// and StikJIT report free text; this sorts it into the classes a player can
// act on (docs/DEVICE.md, "JIT activation"). The raw reason always goes to the log.

import Foundation

public enum JitFailureReason: Equatable, Sendable {
    /// The helper extension never ran: removed by a re-signer, or not started.
    case helperMissing
    /// Lockdown refused the pairing file.
    case pairingRejected
    case connectionReset
    case downloadFailed
    case developerMode
    case mountFailed
    case other(String)

    /// `helperDidNotRun`: the app could not start the helper or reach it (no extension,
    /// the start was refused, no connection, it went away). `raw` is the reason text.
    public init(raw: String?, helperDidNotRun: Bool) {
        let text = (raw ?? "").lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        if helperDidNotRun {
            self = .helperMissing
        } else if has("invalidhostid", "pairingdialog", "invalidpairrecord", "invalid pair record", "read pairing file") {
            self = .pairingRejected
        } else if has("download") {
            self = .downloadFailed
        } else if has("developer mode", "developermode") {
            self = .developerMode
        } else if has("mount") {
            self = .mountFailed
        } else if has("connection reset by peer", "connectionreset", "econnreset") {
            self = .connectionReset
        } else {
            self = .other(Self.shortened(raw))
        }
    }

    /// The first line of the raw reason, at most 100 characters.
    static func shortened(_ raw: String?) -> String {
        let line = (raw ?? "").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count > 100 ? String(trimmed.prefix(100)) + "…" : trimmed
    }

    /// The short class name for the log line.
    public var logName: String {
        switch self {
        case .helperMissing: "helper-missing"
        case .pairingRejected: "pairing-rejected"
        case .connectionReset: "connection-reset"
        case .downloadFailed: "download-failed"
        case .developerMode: "developer-mode"
        case .mountFailed: "mount-failed"
        case .other: "other"
        }
    }

    public var message: String {
        switch self {
        case .helperMissing: Self.helperMissingMessage
        case .pairingRejected: "This pairing file is not accepted: make a new one."
        case .connectionReset:
            "The phone’s debugging connection was reset (54). Join Wi-Fi or another phone’s hotspot, reconnect the VPN and tap Check JIT."
        case .downloadFailed: "Could not download the disk image: check the connection."
        case .developerMode: "Turn on Developer Mode."
        case .mountFailed: "The disk image did not mount: turn on Developer Mode, or download the disk image again."
        case .other(let short):
            short.isEmpty ? "Game debugging could not be prepared." : "Game debugging could not be prepared (\(short))."
        }
    }

    public static let helperMissingMessage = "The JIT helper is missing: reinstall Playport and keep its app extensions."
}

/// A route through a VPN alone cannot establish that the helper reached
/// the phone's debugging service. Only retry its pre-attach reachability check.
public enum JitConnection {
    public static let defaultPort: UInt16 = 49152

    /// A successful socket probe can be followed by a reset during device preparation.
    /// Keep this separate from ordinary timeouts so setup does not repeat its retry loop.
    public static let resetStatus = "connection reset"

    public static func preparationStatus(_ status: String, reason: String?) -> String {
        guard status == "not ready" || status == "unreachable",
              JitFailureReason(raw: reason, helperDidNotRun: false) == .connectionReset else { return status }
        return resetStatus
    }

    public static func connectionFailed(_ status: String) -> Bool {
        status == "unreachable" || status == resetStatus
    }

    /// Only retry a pre-attach reachability failure. Use a locally advertised
    /// dynamic service or fall back to the default after a stale cached port.
    public static func alternatePort(status: String, current: UInt16, local: UInt16, attempt: Int = 0) -> UInt16? {
        guard attempt == 0 else { return nil }
        // A reset merits one fresh session even if the service has not changed ports.
        if status == resetStatus { return local >= defaultPort ? local : current }
        guard status == "unreachable" else { return nil }
        if local >= defaultPort && local != current { return local }
        return current == defaultPort ? nil : defaultPort
    }

    public static func canLaunch(status: String, age: TimeInterval?, routed: Bool) -> Bool {
        guard let age else { return false }
        return routed && status == "ready" && (0...20).contains(age)
    }

    public static func retryDelay(status: String, retries: Int, routed: Bool) -> Int? {
        guard status == "unreachable", routed, (0..<2).contains(retries) else { return nil }
        return retries + 1
    }

    public static func advice(routed: Bool, reason: String?) -> String {
        if JitFailureReason(raw: reason, helperDidNotRun: false) == .connectionReset {
            return JitFailureReason.connectionReset.message
        }
        guard routed else { return "There’s no VPN route to the phone. Connect LocalDevVPN or Duo Loop and try again." }
        let text = (reason ?? "").lowercased()
        if text.contains("permission denied") || text.contains("not permitted") || text.contains("policy denied") {
            return "Access to the phone was denied. Allow Local Network for Playport in iOS Settings and try again."
        }
        let problem = text.contains("timed out") ? "The debugging service timed out." :
            text.contains("refused") ? "The debugging service refused the connection." :
            "The debugging service did not answer."
        return "A VPN route is active. " + problem + " Check Local Network for Playport. Use the default tunnel (10.7.1.1 → 10.7.0.1) and retry."
    }
}
