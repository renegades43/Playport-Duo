// SPDX-License-Identifier: GPL-3.0-or-later
// Network handoff for the user's Madeira JIT shortcut. No game or account
// information leaves the app. A successful shortcut still needs a real JIT check.
import Foundation
import Network
import os
import PlayportKit
import SwiftUI
import UIKit

@MainActor
final class MadeiraJIT: ObservableObject {
    static let shared = MadeiraJIT()
    private static let pendingKey = "duo.madeira.restore"
    private let monitor = NWPathMonitor()
    private let defaults = UserDefaults.standard
    private var request: MadeiraShortcut.Request?
    private var reply: CheckedContinuation<MadeiraShortcut.Reply, Never>?
    private var expiry: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var checking: OSAllocatedUnfairLock<Bool>?
    private var coldStart = true
    private var preparing = false
    private var holding = false
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    @Published private(set) var pending: MadeiraShortcut.Restore? {
        didSet { defaults.set(pending?.rawValue, forKey: Self.pendingKey) }
    }
    @Published var enabled = UserDefaults.standard.bool(forKey: "duo.madeira.enabled") {
        didSet { defaults.set(enabled, forKey: "duo.madeira.enabled") }
    }

    private init() {
        pending = UserDefaults.standard.string(forKey: Self.pendingKey).flatMap(MadeiraShortcut.Restore.init(rawValue:))
        monitor.pathUpdateHandler = { _ in }
        monitor.start(queue: DispatchQueue(label: "playport.network.path"))
    }

    var automatic: Bool {
        guard #available(iOS 27, *), BuiltInJitStatus.shared.pairingFile else { return false }
        let path = monitor.currentPath
        return MadeiraShortcut.shouldRun(enabled: enabled, builtIn: JitProvider.method == .builtIn,
            satisfied: path.status == .satisfied, cellular: path.usesInterfaceType(.cellular),
            wifi: path.usesInterfaceType(.wifi), wired: path.usesInterfaceType(.wiredEthernet))
    }

    func received(_ url: URL) {
        guard let value = request?.parse(url) else { return }
        finish(value)
    }

    private func finish(_ value: MadeiraShortcut.Reply) {
        let waiter = reply
        reply = nil
        request = nil
        expiry?.cancel()
        expiry = nil
        waiter?.resume(returning: value)
    }

    private func foreground() async -> Bool {
        for _ in 0..<50 {
            if UIApplication.shared.applicationState == .active { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return UIApplication.shared.applicationState == .active
    }

    private func run(_ input: String) async -> MadeiraShortcut.Reply {
        let call = MadeiraShortcut.Request()
        guard reply == nil, let url = call.url(input: input), await foreground() else { return .unavailable }
        let outcome: MadeiraShortcut.Reply = await withCheckedContinuation { continuation in
            request = call
            reply = continuation
            expiry = Task {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                finish(.timeout)
            }
            UIApplication.shared.open(url, options: [:]) { [weak self] opened in
                Task { @MainActor in
                    if !opened, self?.request?.url(input: input) == url { self?.finish(.unavailable) }
                }
            }
        }
        _ = await foreground()
        return outcome
    }

    // Make the actual VPN connection while data is still available. A cold VPN
    // started for the first time with both radios offline can fail indefinitely.
    private func connect() async -> Bool {
        await withCheckedContinuation { continuation in
            LocalDevVPN.connect { outcome in continuation.resume(returning: outcome == .connected) }
        }
    }

    private func prepare() async -> Bool {
        let status = BuiltInJitStatus.shared
        for _ in 0..<60 {
            if !status.busy && LocalDevVPN.tunnelUp { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard !status.busy, LocalDevVPN.tunnelUp, !Task.isCancelled else { return false }
        status.invalidateReadiness()
        let stop = OSAllocatedUnfairLock(initialState: false)
        checking = stop
        defer { checking = nil }
        let ready: Bool = await withCheckedContinuation { continuation in
            status.check(cancelled: stop, then: { result in continuation.resume(returning: result == "ready") })
        }
        return ready && status.recentlyVerified
    }

    // No default VPN is opened for Wi-Fi or an external JIT provider by this path.
    func begin(test: Bool) async -> Bool {
        guard !busy, !preparing, pending == nil, !TitleLaunch.shared.running, !JitSetup.shared.isActive else { return false }
        guard automatic else {
            message = "For this test, enable the shortcut and built-in JIT, finish pairing and use cellular with Wi-Fi disconnected."
            return false
        }
        busy = true
        preparing = true
        defer {
            preparing = false
            if !holding && !restoring { busy = false }
        }
        message = "Connecting the VPN…"
        // If another tunnel is active, let Shortcuts capture it before any change.
        let openedHere = !LocalDevVPN.tunnelUp && !monitor.currentPath.usesInterfaceType(.other)
        if openedHere {
            guard await connect() else {
                message = "Connect \(LocalDevVPN.name) while data is on, then try again."
                return false
            }
        }
        guard await foreground(), automatic, !Task.isCancelled, !TitleLaunch.shared.running else {
            message = "The connection changed. Check your VPN and try again."
            return false
        }
        message = "Waiting for Madeira JIT…"
        // Persist the minimum recovery before leaving Playport. Never store VPN names.
        pending = openedHere ? .disconnect : .data
        LocalDevVPN.log("Madeira JIT requested on cellular")
        let result = await run(MadeiraShortcut.start)
        guard case .success(let previous) = result else {
            let reason: String
            switch result {
            case .cancelled: reason = "Shortcut cancelled."
            case .timeout: reason = "No shortcut reply after 60 seconds."
            default: reason = "Check the shortcut name and its VPN actions in Shortcuts."
            }
            await putBack(reason)
            return false
        }
        pending = .plan(connectedByApp: openedHere, previous: previous, companion: LocalDevVPN.name)
        message = "Checking game debugging…"
        armWatchdog()
        let ok = await prepare()
        guard pending != nil, !restoring, !expired else { return false }
        guard ok, !Task.isCancelled, await foreground(), !expired, !TitleLaunch.shared.running else {
            let reset = BuiltInJitStatus.shared.status == JitConnection.resetStatus
            await putBack(reset ? "Reset (54). Try Wi-Fi or another phone’s hotspot." : "Check JIT failed. See the JIT status in Setup check.")
            return false
        }
        if test {
            await putBack("JIT readiness passed.")
        } else {
            holding = true
        }
        return true
    }

    private var expired = false
    private var restoring = false

    private func armWatchdog() {
        expired = false
        watchdog?.cancel()
        watchdog = Task {
            do { try await Task.sleep(for: .seconds(90)) } catch { return }
            expired = true
            checking?.withLock { $0 = true }
            watchdog = nil
            await putBack("JIT setup exceeded 90 seconds.")
        }
    }

    private func putBack(_ note: String) async {
        guard let plan = pending, !restoring else { return }
        restoring = true
        busy = true
        holding = false
        watchdog?.cancel()
        watchdog = nil
        message = "Restoring cellular data and VPN…"
        let result = await run(plan.rawValue)
        if case .success = result {
            pending = nil
            message = note + " Shortcut completed."
        } else {
            message = "Restore was not confirmed. Check Cellular Data and your VPN manually, or tap Restore network."
        }
        LocalDevVPN.log(pending == nil ? "Madeira JIT restore acknowledged" : "Madeira JIT restore pending")
        BuiltInJitStatus.shared.invalidateReadiness()
        restoring = false
        busy = preparing
    }

    func launchFinished() {
        guard holding else { return }
        Task { await putBack("JIT handoff finished.") }
    }

    func restore() {
        guard pending != nil, !busy else { return }
        Task { await putBack("Recovery finished.") }
    }

    func active() {
        guard coldStart, UIApplication.shared.applicationState == .active else { return }
        coldStart = false
        restore()
    }

    func beforeLaunch() async -> Bool {
        guard !busy, pending == nil else {
            if !busy { TitleLaunch.shared.message = .init(title: "Restore network", text: "Open Settings → Setup check and finish restoring cellular data and the VPN first.") }
            return false
        }
        guard automatic else { return await JitSetup.shared.ensureReady() }
        let ok = await begin(test: false)
        if !ok && !TitleLaunch.shared.running {
            TitleLaunch.shared.message = .init(title: "Madeira JIT", text: message)
        }
        return ok
    }

    func clearAfterManualRestore() {
        guard !busy else { return }
        pending = nil
        message = "Manual restoration confirmed."
    }
}

struct MadeiraRows: View {
    @ObservedObject private var flow = MadeiraJIT.shared
    @ObservedObject private var jit = BuiltInJitStatus.shared
    let loop: Bool

    var body: some View {
        PadSectionHeader(text: "Cellular JIT")
        PadRow(id: "set:setup:madeiraAdd", title: "Add Madeira JIT",
               subtitle: loop
                 ? "Keep the name Madeira JIT. In Shortcuts, replace LocalDevVPN’s Connect and Disconnect actions with Set VPN for Duo Loop. Keep the action that restores the previous VPN."
                 : "Add the shortcut in Shortcuts and keep the name Madeira JIT. Check that Connect and Disconnect use LocalDevVPN.",
               subtitleLines: nil, accessory: .chevron, hint: "Add") {
            UIApplication.shared.open(MadeiraShortcut.install, options: [:], completionHandler: nil)
        }
        PadRow(id: "set:setup:madeiraAuto", title: "Automatic Madeira JIT",
               subtitle: "On cellular, opens Shortcuts to pause data during built-in JIT setup, then restore it. Wi-Fi launches stay unchanged.",
               subtitleLines: nil, accessory: .toggle(flow.enabled), hint: "Switch") {
            guard !flow.busy, flow.pending == nil else { return }
            flow.enabled.toggle()
        }.disabled(flow.busy || flow.pending != nil)
        if flow.pending != nil && !flow.busy {
            PadRow(id: "set:setup:madeiraRestore", title: "Restore network", subtitle: flow.message,
                   subtitleLines: nil, hint: "Restore") { flow.restore() }
            PadRow(id: "set:setup:madeiraClear", title: "I restored data and VPN manually",
                   subtitle: "Clear the pending recovery without running Shortcuts.", subtitleLines: nil) {
                flow.clearAfterManualRestore()
            }
        } else if flow.enabled {
            PadRow(id: "set:setup:madeiraTest", title: "Test Madeira JIT",
                   subtitle: flow.message.isEmpty ? "Use cellular with Wi-Fi disconnected. Tests JIT readiness and restores the network without starting a game." : flow.message,
                   subtitleLines: nil, hint: "Test") {
                guard !flow.busy, !jit.busy else { return }
                Task { _ = await flow.begin(test: true) }
            }.disabled(flow.busy || jit.busy)
        }
    }
}
