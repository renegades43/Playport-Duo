// SPDX-License-Identifier: GPL-3.0-or-later
// LocalDevVPN (App Store) carries the loopback tunnel to 10.7.0.1 that every
// JIT attach and the restart after a game use (docs/DEVICE.md, "JIT
// activation"). Playport cannot carry that tunnel itself: a packet tunnel
// needs the Network Extension entitlement, which a free team cannot have. It
// turns LocalDevVPN on for the player instead, when a Play, a restart or
// Settings finds the tunnel down.
//
// - LocalDevVPN's `localdevvpn://enable?scheme=playport` starts its tunnel and,
//   about a second later, opens `playport://`, which brings Playport back.
//   Playport's scheme (Info.plist CFBundleURLTypes) is that way back only: the
//   app ignores what a URL carries (RootView; decision 0012).
// - Try the preferred provider first. If iOS cannot open it, an enable
//   request may use the other installed companion. No store redirect or
//   installed-app query is needed.
// - The first enable may stop at LocalDevVPN's own "Add VPN Configurations"
//   prompt; the caller then hears `.notConnected` and says so.
// - `tunnelUp` reads the route only: the source address the phone picks for
//   10.7.0.1 is on a utun interface. Another VPN that routes 10.7.0.1 reads as
//   up; the JIT step then fails with its own message, as before.

import Darwin
import PlayportKit
import SwiftUI
import UIKit

@MainActor
enum LocalDevVPN {
    enum Outcome: Equatable {
        /// Back within a minute, with the tunnel up.
        case connected
        /// Back within a minute, the tunnel still down after a bounded wait.
        case notConnected
        /// iOS could not open the requested companion.
        case notInstalled
        /// Back after more than a minute: the player did something else meanwhile.
        case late
    }

    static let openFailure = "Couldn’t open a VPN app. Open Duo Loop or LocalDevVPN manually, connect, then return to Playport."
    static let preference = "duoLoopVPN"
    static var usesLoop: Bool { UserDefaults.standard.bool(forKey: preference) }
    static var name: String { usesLoop ? "Duo Loop" : "LocalDevVPN" }
    private static let lateAfter: TimeInterval = 60

    private struct Pending: Sendable {
        let id = UUID()
        let asked = Date()
        let stopping: Bool
        var leftFront = false
        let then: @MainActor (Outcome) -> Void
    }
    private static var pending: Pending?
    private static var settling: Task<Void, Never>?

    nonisolated static func log(_ line: String) { WineHostRuntime.appendLog("vpn: " + line) }

    static func connect(then: @escaping @MainActor (Outcome) -> Void) {
        request(stopping: false, then: then)
    }

    // Madeira owns only the tunnel it started. No provider fallback, no
    // restart on disable. Wait for the route and Playport's foreground return.
    static func setLoop(connected: Bool) async -> Bool {
        guard pending == nil else { return false }
        // If a route appeared between planning and opening, don't claim it.
        if connected && companionRoute { return false }
        if !connected && !companionRoute { return true }
        let opened = await VPNCompanion.duoLoop.open(stopping: !connected, allowFallback: false) { url in
            await UIApplication.shared.open(url, options: [:])
        }
        guard opened == .duoLoop else { return false }
        for _ in 0..<120 {
            if UIApplication.shared.applicationState == .active, companionRoute == connected { return true }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return false }
        }
        return false
    }

    /// Only called by the explicit Restart button. Enabling an already
    /// connected LocalDevVPN is a no-op even when its tunnel has gone stale.
    static func restart(then: @escaping @MainActor (Outcome) -> Void) {
        request(stopping: tunnelUp, then: then)
    }

    private static func request(stopping: Bool, then: @escaping @MainActor (Outcome) -> Void) {
        guard pending == nil else { then(.notConnected); return }
        let request = Pending(stopping: stopping, then: then)
        pending = request
        let preferred: VPNCompanion = usesLoop ? .duoLoop : .localDevVPN
        Task {
            let opened = await preferred.open(stopping: stopping) { url in
                guard pending?.id == request.id else { return false }
                return await UIApplication.shared.open(url, options: [:])
            }
            guard pending?.id == request.id else { return }
            guard let opened else {
                settling?.cancel()
                settling = nil
                pending = nil
                then(.notInstalled)
                return
            }
            if opened != preferred {
                UserDefaults.standard.set(opened == .duoLoop, forKey: preference)
            }
            // A split window may stay active throughout the switch.
            try? await Task.sleep(for: .seconds(2))
            guard pending?.id == request.id else { return }
            settle()
        }
    }

    static func scenePhaseChanged(_ phase: ScenePhase) {
        guard pending != nil else { return }
        switch phase {
        case .background, .inactive:
            pending?.leftFront = true
            settling?.cancel()
            settling = nil
        case .active where pending?.leftFront == true: settle()
        default: break
        }
    }

    private static func settle() {
        guard let request = pending, settling == nil,
              UIApplication.shared.applicationState == .active else { return }
        settling = Task {
            for _ in 0..<60 {
                guard !Task.isCancelled, pending?.id == request.id else { return }
                if tunnelUp != request.stopping { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard !Task.isCancelled, pending?.id == request.id else { return }
            settling = nil
            guard UIApplication.shared.applicationState == .active else { return }
            pending = nil
            if Date().timeIntervalSince(request.asked) > lateAfter {
                request.then(.late)
            } else if request.stopping && tunnelUp {
                // Another VPN may still own this route. Do not claim a restart.
                request.then(.notConnected)
            } else if request.stopping {
                connect(then: request.then)
            } else {
                request.then(tunnelUp ? .connected : .notConnected)
            }
        }
    }

    /// Whether the phone routes 10.7.0.1 through a tunnel interface now. A
    /// connected UDP socket sends nothing; its local address is the route's.
    nonisolated static var tunnelUp: Bool { routeInterface(requireCompanion: false) != nil }
    nonisolated static var companionRoute: Bool { companionInterface != nil }
    nonisolated static var companionInterface: String? { routeInterface(requireCompanion: true) }

    // Duo Loop normally routes 10.7.0.1 through 10.7.1.1. Other VPNs
    // sometimes route that destination too, so check the source subnet.
    private nonisolated static func routeInterface(requireCompanion: Bool) -> String? {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var peer = sockaddr_in()
        peer.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        peer.sin_family = sa_family_t(AF_INET)
        peer.sin_port = in_port_t(49152).bigEndian
        guard inet_pton(AF_INET, AppRestart.host, &peer.sin_addr) == 1 else { return nil }
        let connected = withUnsafePointer(to: &peer) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else { return nil }
        var local = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        guard named == 0 else { return nil }
        if requireCompanion, (UInt32(bigEndian: local.sin_addr.s_addr) >> 16) != 0x0A07 { return nil }

        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for ifa in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let a = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            if a == local.sin_addr.s_addr {
                let name = String(cString: ifa.pointee.ifa_name)
                return name.hasPrefix("utun") ? name : nil
            }
        }
        return nil
    }
}
