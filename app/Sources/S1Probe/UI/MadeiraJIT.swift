// SPDX-License-Identifier: GPL-3.0-or-later
// Network handoff for the user's Madeira JIT shortcut. No game or account
// information leaves the app. A successful shortcut still needs a real JIT check.
import Foundation
import Network
import os
import PlayportKit
import Relaunch
import SwiftUI
import UIKit

@MainActor
final class MadeiraJIT: ObservableObject {
    static let shared = MadeiraJIT()
    private static let pendingKey = "duo.madeira.restore"
    nonisolated static let controlKey = "duo.madeira.directLoop"
    private let monitor = NWPathMonitor()
    private let cellMonitor = NWPathMonitor(requiredInterfaceType: .cellular)
    private var cellObserved = false
    private var cancelled = false
    private var manualTimeout = false
    @Published private(set) var manualTesting = false
    @Published private(set) var manualResult = ""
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
    @Published var guidePresented = false
    @Published private(set) var wifi = false
    @Published private(set) var cellular = false
    @Published private(set) var message = ""
    @Published private(set) var pending: MadeiraShortcut.Restore? {
        didSet { defaults.set(pending?.rawValue, forKey: Self.pendingKey) }
    }
    @Published var enabled = UserDefaults.standard.bool(forKey: "duo.madeira.enabled") {
        didSet { defaults.set(enabled, forKey: "duo.madeira.enabled") }
    }

    @Published private(set) var playing = false
    @Published private(set) var needsConfirmation = false
    // The launch worker consumes this once, before its first possible failure.
    private nonisolated static let dataPause = OSAllocatedUnfairLock<MadeiraShortcut.DataPause?>(initialState: nil)
    @Published private(set) var waitingForShortcut = false
    @Published private(set) var restoringForGame = false
    @Published private(set) var restartProgress: String?
    private var offlineChosen = false
    private var playCancelled = false

    var launchPath: MadeiraShortcut.LaunchPath {
        .choose(pending: pending != nil, eligible: eligible, enabled: enabled)
    }

    private func networkChanged() {
        cellObserved = true
        wifi = monitor.currentPath.usesInterfaceType(.wifi)
        cellular = onCellular
    }

    // Only a data-only obligation can be settled by seeing cellular service.
    // VPN ownership still requires the restore action or explicit confirmation.
    private func settleData() {
        guard !busy, !preparing, !restoring, !holding,
              MadeiraShortcut.dataRestored(plan: pending, onCellular: onCellular) else { return }
        pending = nil
        message = "Cellular data is back."
        BuiltInJitStatus.shared.invalidateReadiness()
    }

    func confirmRecovery() {
        guard needsConfirmation else { return }
        needsConfirmation = false
    }

    func cancelPlay() {
        playCancelled = true
        if manualTesting { cancelManual() }
    }

    // The phone's lockdownd port is just a loopback check. Never give this
    // port to the JIT helper as a remote pairing endpoint.
    private func loopbackAnswers() async -> Bool {
        guard let interface = LocalDevVPN.companionInterface else { return false }
        return await Task.detached(priority: .userInitiated) {
            playport_loop_accepts(interface, 62078) != 0 && LocalDevVPN.companionInterface == interface
        }.value
    }

    private func waitForLoopback() async -> Bool {
        let deadline = ContinuousClock.now + .seconds(15)
        repeat {
            guard !cancelled, !Task.isCancelled, !playCancelled else { return false }
            if await loopbackAnswers() { return true }
            try? await Task.sleep(for: .milliseconds(250))
        } while ContinuousClock.now < deadline
        return false
    }

    private init() {
        pending = UserDefaults.standard.string(forKey: Self.pendingKey).flatMap(MadeiraShortcut.Restore.init(rawValue:))
        monitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.wifi = self.monitor.currentPath.usesInterfaceType(.wifi)
                self.cellular = self.onCellular
            }
        }
        let queue = DispatchQueue(label: "playport.network.path")
        cellMonitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in self?.networkChanged() }
        }
        cellMonitor.start(queue: queue)
        monitor.start(queue: queue)
    }

    private var onCellular: Bool {
        let path = monitor.currentPath
        return MadeiraShortcut.mobilePath(
            satisfied: path.status == .satisfied, mobile: path.usesInterfaceType(.cellular),
            wifi: path.usesInterfaceType(.wifi), wired: path.usesInterfaceType(.wiredEthernet),
            vpn: path.usesInterfaceType(.other) && LocalDevVPN.companionRoute,
            cellularAvailable: cellObserved && cellMonitor.currentPath.status == .satisfied)
    }

    func setupRoute(candidate: Bool = false, wasCellular: Bool = false) -> MadeiraShortcut.SetupRoute {
        guard #available(iOS 27, *) else { return .ordinary }
        let path = monitor.currentPath
        let local = path.status == .satisfied &&
            (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
        return .choose(builtIn: JitProvider.method == .builtIn,
                       hasPairing: candidate || BuiltInJitStatus.shared.pairingFile,
                       pending: pending != nil, cellular: onCellular,
                       wasCellular: wasCellular, wifiOrWired: local)
    }

    private var eligible: Bool {
        guard #available(iOS 27, *) else { return false }
        return JitProvider.method == .builtIn && BuiltInJitStatus.shared.pairingFile && onCellular
    }

    var automatic: Bool { enabled && eligible }

    var canCheckInBackground: Bool {
        // Avoid racing the very first path observation with a long helper
        // request on a cellular-only launch. Play can always check explicitly.
        if #available(iOS 27, *) {
            let path = monitor.currentPath
            return !busy && pending == nil && path.status == .satisfied &&
                (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
        }
        return !busy && pending == nil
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
        // Keep callback URLs, shortcut output and VPN names out of reports.
        let stage = input == MadeiraShortcut.start ? "start" : "restore"
        let status: String
        switch outcome {
        case .success: status = "completed"
        case .failed: status = "reported an error"
        case .cancelled: status = "cancelled"
        case .timeout: status = "no callback"
        case .unavailable: status = "unavailable"
        }
        LocalDevVPN.log("Madeira JIT shortcut \(stage) \(status)")
        return outcome
    }

    // Make the actual VPN connection while data is still available. A cold VPN
    // started for the first time with both radios offline can fail indefinitely.
    private func connect() async -> Bool {
        await withCheckedContinuation { continuation in
            LocalDevVPN.connect { outcome in continuation.resume(returning: outcome == .connected) }
        }
    }

    private typealias Pause = MadeiraShortcut.PauseState

    private func samplePause(_ count: inout Int) -> Pause {
        let path = monitor.currentPath
        return Pause.sample(cellularUnavailable: cellObserved && cellMonitor.currentPath.status != .satisfied,
            defaultUsesCellular: path.status == .satisfied && path.usesInterfaceType(.cellular),
            wifiOrWired: path.status == .satisfied &&
                (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)),
            loop: LocalDevVPN.companionRoute,
            active: UIApplication.shared.applicationState == .active, count: &count)
    }

    private var pausedNow: Bool {
        // Recheck an already settled path without another half-second delay.
        var previous = Pause.requiredSamples - 1
        return samplePause(&previous) == .paused
    }

    // On the worker, try only the device's advertised, verified or default
    // pairing port through the same companion interface. No LAN discovery.
    private func respondingPort() async -> UInt16? {
        guard let interface = LocalDevVPN.companionInterface else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UInt16? in
            let ports = MadeiraShortcut.pairingPorts(local: playport_local_pairing_port(),
                                                      cached: BuiltInJit.pairingPort)
            for port in ports {
                guard LocalDevVPN.companionInterface == interface else { return nil }
                if playport_loop_accepts(interface, port) != 0 { return port }
            }
            return nil
        }.value
    }

    private func pauseFailure(_ state: Pause) -> String {
        switch state {
        case .waitingForData: return "Cellular data still appears active. Try Test with Control Center."
        case .waitingForLoop: return LocalDevVPN.name + " lost its route. Reconnect with data on, then try again."
        case .otherNetwork: return "Wi-Fi or Ethernet connected during the test. Disconnect it and try again."
        default: return "The connection changed. Close Control Center and try again."
        }
    }

    private func loopCheck(manual: Bool, pairingFile: Data? = nil) async -> String? {
        let provider = LocalDevVPN.name
        message = manual ? "Turn off Cellular Data in Control Center, then close it. Leave the VPN connected."
                         : "Waiting for cellular data to pause…"
        var count = 0
        var state = Pause.waitingForData
        for _ in 0..<(manual ? 180 : 60) {
            if cancelled || Task.isCancelled { return "Test cancelled." }
            let previous = state
            state = samplePause(&count)
            if state == .paused || state == .otherNetwork { break }
            if manual && previous != state && state == .waitingForLoop {
                message = "Waiting for the VPN to reconnect…"
            } else if manual && previous != state && state == .waitingForData {
                message = "Turn off Cellular Data in Control Center, then close it. Leave the VPN connected."
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        if manual && state == .waitingForData {
            return "Playport couldn’t confirm a cellular pause. Turn off Cellular Data, leave Wi-Fi off and close Control Center during the test."
        }
        guard state == .paused else { return pauseFailure(state) }
        message = "Checking the phone through " + provider + "…"
        let reachable = await waitForLoopback()
        if cancelled || Task.isCancelled { return "Cancelled." }
        guard pausedNow else { return pauseFailure(samplePause(&count)) }
        // A provider can carry RemotePairing even when lockdownd is closed.
        // Prefer Madeira's loopback test, then allow the older RSD check.
        let port: UInt16
        if reachable {
            let local = await Task.detached(priority: .userInitiated) { playport_local_pairing_port() }.value
            port = MadeiraShortcut.pairingPorts(local: local, cached: BuiltInJit.pairingPort)[0]
        } else if let fallback = await respondingPort() {
            port = fallback
        } else {
            return provider + " has a route but the phone didn’t answer. Turn data on, restart the VPN and check Playport’s Local Network permission."
        }
        guard !cancelled, !Task.isCancelled, pausedNow else { return "The connection changed or the check stopped." }
        message = "Checking game debugging…"
        let outcome = await prepare(port: port, pairingFile: pairingFile)
        if cancelled || Task.isCancelled { return "Test cancelled." }
        guard pausedNow else { return pauseFailure(samplePause(&count)) }
        guard let outcome else { return "The JIT check couldn’t start. Close any game and try again." }
        switch outcome {
        case "ready": return nil
        case JitConnection.resetStatus:
            return "Reset (54). The phone answered, but the debugging connection reset. Try Wi-Fi or a hotspot."
        case "unreachable":
            return "The phone answered, then the debugging service became unreachable. Reconnect the VPN."
        default:
            return "Game debugging wasn’t ready. Check Built-in JIT on Wi-Fi first, then try again."
        }
    }

    func cancelManual() {
        guard manualTesting else { return }
        cancelled = true
        checking?.withLock { $0 = true }
        message = "Stopping the test…"
    }

    // Guided Play never needs Shortcuts. Connect the selected companion
    // before the data pause and keep it connected through actual activation.
    @discardableResult
    func testWithControlCenter() async -> Bool {
        guard !JitSetup.shared.isActive else { return false }
        return await runGuidedCheck(pairingFile: nil)
    }

    // Only the root setup sheet can supply a candidate. Do not read a
    // different pairing from the Keychain when verifying a replacement.
    func testForSetup(pairingFile: Data?) async -> Bool {
        guard JitSetup.shared.presented, JitSetup.shared.phase == .testingCellular,
              !playing, !guidePresented else { return false }
        return await runGuidedCheck(pairingFile: pairingFile)
    }

    private func runGuidedCheck(pairingFile: Data?) async -> Bool {
        guard !busy, !preparing, pending == nil else { return false }
        manualResult = ""
        guard setupRoute(candidate: pairingFile != nil) == .cellular,
              !TitleLaunch.shared.running, !Task.isCancelled else {
            manualResult = "Start with Cellular Data on and Wi-Fi off. If the phone needs pairing, finish setup on Wi-Fi first."
            return false
        }
        busy = true
        defer { busy = false }
        let plan = MadeiraShortcut.LoopStart.plan(loopRoute: LocalDevVPN.companionRoute,
            tunnel: LocalDevVPN.tunnelUp, other: monitor.currentPath.usesInterfaceType(.other))
        guard plan != .blocked else {
            manualResult = "Disconnect the other VPN first, then try again."
            return false
        }
        if plan == .connect {
            message = "Connecting " + LocalDevVPN.name + "… Allow the VPN if asked."
            let connected: Bool
            if LocalDevVPN.usesLoop { connected = await LocalDevVPN.setLoop(connected: true) }
            else { connected = await connect() }
            guard connected, await foreground(), LocalDevVPN.companionRoute, !Task.isCancelled else {
                manualResult = "Open " + LocalDevVPN.name + ", approve the VPN and connect with data on. Then try again."
                return false
            }
        }
        guard !Task.isCancelled else { return false }
        manualTesting = true
        manualTimeout = false
        cancelled = false
        BuiltInJitStatus.shared.invalidateReadiness()
        let limit = Task {
            do { try await Task.sleep(for: .seconds(90)) } catch { return }
            manualTimeout = true
            cancelManual()
        }
        defer {
            limit.cancel()
            manualTesting = false
            cancelled = false
        }
        if let problem = await loopCheck(manual: true, pairingFile: pairingFile) {
            BuiltInJitStatus.shared.invalidateReadiness()
            let note = manualTimeout ? "The JIT test timed out after 90 seconds." : problem
            manualResult = note + " Turn Cellular Data back on in Control Center if it’s off."
            message = manualResult
            return false
        } else {
            manualResult = "JIT readiness passed. Turn Cellular Data back on, close this guide and tap Play. Leave data on until Playport asks you to pause it."
        }
        message = manualResult
        return true
    }

    private func prepare(port: UInt16? = nil, pairingFile: Data? = nil) async -> String? {
        let status = BuiltInJitStatus.shared
        for _ in 0..<60 {
            if cancelled || Task.isCancelled || (!manualTesting && expired) { return nil }
            if !status.busy && LocalDevVPN.tunnelUp { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard !status.busy, LocalDevVPN.tunnelUp, !Task.isCancelled else { return nil }
        if port != nil && !pausedNow { return nil }
        guard !cancelled, manualTesting || !expired else { return nil }
        status.invalidateReadiness()
        let stop = OSAllocatedUnfairLock(initialState: false)
        checking = stop
        defer { checking = nil }
        let result: String = await withCheckedContinuation { continuation in
            status.check(pairingFile: pairingFile, initialPort: port, cancelled: stop, then: { continuation.resume(returning: $0) })
        }
        if result == "ready" && !status.recentlyVerified { return nil }
        return result
    }

    // No default VPN is opened for Wi-Fi or an external JIT provider by this path.
    func begin(test: Bool) async -> Bool {
        guard !busy, !preparing, pending == nil, !TitleLaunch.shared.running, !JitSetup.shared.isActive else { return false }
        // A deliberate test is allowed before opting in to future launches.
        guard eligible, test || enabled else {
            message = "Finish built-in pairing, turn on cellular data and disconnect Wi-Fi."
            return false
        }
        manualResult = ""
        busy = true
        preparing = true
        defer {
            preparing = false
            if !holding && !restoring { busy = false }
        }
        let companion = LocalDevVPN.name
        message = "Connecting to " + companion + "…"
        let direct = LocalDevVPN.usesLoop && defaults.bool(forKey: Self.controlKey)
        let other = monitor.currentPath.usesInterfaceType(.other)
        let openedHere: Bool
        if direct {
            let plan = MadeiraShortcut.LoopStart.plan(loopRoute: LocalDevVPN.companionRoute,
                tunnel: LocalDevVPN.tunnelUp, other: other)
            guard plan != .blocked else {
                message = "Another VPN may be active. Disconnect it or connect Duo Loop, then try again."
                return false
            }
            openedHere = plan == .connect
            if openedHere {
                guard await LocalDevVPN.setLoop(connected: true) else {
                    message = "Open Duo Loop, approve its VPN connection and return here to try again."
                    return false
                }
                // No cellular change yet. If the launch stops here, just undo the VPN.
                pending = .stopLoop
            }
        } else {
            // Preserve previously configured shortcuts and LocalDevVPN.
            if !LocalDevVPN.companionRoute && (LocalDevVPN.tunnelUp || other) {
                message = "Disconnect the other VPN before using automatic JIT."
                return false
            }
            openedHere = !LocalDevVPN.tunnelUp && !other
            if openedHere {
                guard await connect() else {
                    message = "Connect \(LocalDevVPN.name) while data is on, then try again."
                    return false
                }
            }
        }
        guard LocalDevVPN.name == companion else {
            enabled = false
            message = "The VPN app changed. Review setup for " + LocalDevVPN.name + " and try again."
            if pending != nil { await putBack(message) }
            return false
        }
        guard await foreground(), eligible, test || enabled, !Task.isCancelled, !TitleLaunch.shared.running else {
            message = "The connection changed. Check your VPN and try again."
            if pending != nil { await putBack(message) }
            return false
        }
        message = "Waiting for Madeira JIT…"
        pending = .beforeStart(manageLoop: direct, openedHere: openedHere)
        LocalDevVPN.log("Madeira JIT requested on cellular")
        let result = await run(MadeiraShortcut.start)
        guard case .success(let previous) = result else {
            let reason: String
            switch result {
            case .cancelled: reason = "Shortcut cancelled."
            case .timeout: reason = "No shortcut reply after 60 seconds."
            case .unavailable:
                reason = "Playport couldn’t start Shortcuts. Return to Playport and try again with Shortcuts available."
            default:
                reason = direct
                    ? "Shortcuts reported an error. Check the name Madeira JIT and look for Unknown Action in the two locations shown under Check the shortcut."
                    : "Shortcuts reported an error. Check the name Madeira JIT and the VPN actions in Shortcuts."
            }
            await putBack(reason)
            if !test && pending == nil {
                enabled = false
                message = reason + " Tap Play again to use guided Play without Shortcuts."
            }
            return false
        }
        if !direct {
            // Like Madeira, leave an already connected companion alone even
            // when the shortcut returned an empty VPN name.
            pending = openedHere ? .plan(connectedByApp: true, previous: previous, companion: companion) : .data
        }
        armWatchdog()
        let problem = await loopCheck(manual: false)
        guard pending != nil, !restoring, !expired else { return false }
        let ok = problem == nil
        guard ok, !Task.isCancelled, await foreground(), !expired, !TitleLaunch.shared.running,
              pausedNow else {
            await putBack(problem ?? "The connection changed before game debugging was ready.")
            return false
        }
        if test {
            await putBack("JIT readiness passed.")
            guard pending == nil, !expired else { return false }
            message = "Checking that cellular data is back…"
            for _ in 0..<40 {
                if onCellular || Task.isCancelled { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard MadeiraShortcut.canEnable(ready: ok, restoreAcknowledged: pending == nil,
                cellularReturned: onCellular, sameProvider: companion == LocalDevVPN.name),
                !Task.isCancelled, eligible else {
                message = "JIT passed, but the connection changed. Check cellular data and your VPN, then test again."
                return false
            }
            message = "JIT check passed and cellular data is back. Try a downloaded game."
        } else {
            holding = true
        }
        return true
    }

    func selectOtherVPN() {
        guard !busy, pending == nil else { return }
        enabled = false
        resetGuide()
        if LocalDevVPN.usesLoop && defaults.bool(forKey: Self.controlKey) {
            // LocalDevVPN needs its original actions. Revisit the import step.
            defaults.removeObject(forKey: "duo.madeira.added")
        }
        defaults.set(!LocalDevVPN.usesLoop, forKey: LocalDevVPN.preference)
    }

    func resetGuide() {
        settleData()
        guard !busy, pending == nil else { return }
        message = ""
        manualResult = ""
    }

    func testAndEnable() async -> Bool {
        guard !busy, pending == nil, await begin(test: true) else { return false }
        enabled = true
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
        if MadeiraShortcut.dataRestored(plan: plan, onCellular: onCellular) {
            pending = nil
        } else if let input = plan.shortcutInput {
            if case .success = await run(input) {
                // Persist the remaining step before opening Duo Loop. A retry
                // after this point must not run the data shortcut a second time.
                pending = plan.afterData
            } else if MadeiraShortcut.dataRestored(plan: plan, onCellular: onCellular) {
                pending = nil
            }
        }
        if pending == .stopLoop {
            message = "Disconnecting Duo Loop…"
            if await LocalDevVPN.setLoop(connected: false) { pending = nil }
        }
        if pending == nil {
            message = note
        } else if pending == .stopLoop {
            message = "Check Duo Loop. Tap Restore network to finish disconnecting it."
        } else {
            message = "Restore was not confirmed. Check Cellular Data and your VPN manually, or tap Restore network."
        }
        LocalDevVPN.log(pending == nil ? "Madeira JIT restore acknowledged" : "Madeira JIT restore pending")
        BuiltInJitStatus.shared.invalidateReadiness()
        restoring = false
        busy = preparing
    }

    func continueOffline() {
        if restoringForGame { offlineChosen = true }
    }

    nonisolated static func takeDataPause() -> MadeiraShortcut.DataPause? {
        dataPause.withLock { pause in
            let requested = pause
            pause = nil
            return requested
        }
    }

    // The shortcut takes up to 60 seconds, plus foreground and Duo Loop
    // callbacks. Start the player's one-minute grace period after those.
    private func resumeGame(after pause: MadeiraShortcut.DataPause) async -> Bool {
        offlineChosen = false
        waitingForShortcut = pause == .automatic
        restoringForGame = true
        defer {
            restoringForGame = false
            waitingForShortcut = false
        }
        if pause == .automatic {
            if holding { await putBack("JIT ready. Checking cellular data…") }
            // The safety timer may already have taken responsibility for it.
            while restoring {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
            }
        }
        let began = ContinuousClock.now
        var gate = MadeiraShortcut.ResumeGate()
        while !Task.isCancelled && ContinuousClock.now < began + .seconds(60) {
            settleData()
            let active = UIApplication.shared.applicationState == .active
            let data = cellMonitor.currentPath.status == .satisfied
            if gate.ready(active: active, cellular: data, offlineChosen: offlineChosen,
                          restoring: restoring, pending: pending) {
                LocalDevVPN.log(data ? "Game ready with cellular service" : "Player chose offline play")
                return true
            }
            if waitingForShortcut && (pending != nil || ContinuousClock.now >= began + .seconds(4)) {
                waitingForShortcut = false
            }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
        }
        return false
    }

    // LaunchCoordinator.run blocks only its dedicated worker. Shortcuts,
    // Control Center and path changes continue on the main actor.
    nonisolated static func finishDataPause(_ pause: MadeiraShortcut.DataPause) -> Bool {
        precondition(!Thread.isMainThread)
        let done = DispatchSemaphore(value: 0)
        let accepted = OSAllocatedUnfairLock(initialState: false)
        let prompt = Task { @MainActor in
            defer { done.signal() }
            guard !Task.isCancelled else { return }
            let ok = await MadeiraJIT.shared.resumeGame(after: pause)
            accepted.withLock { $0 = ok }
        }
        if done.wait(timeout: .now() + .seconds(pause == .automatic ? 180 : 65)) == .timedOut {
            prompt.cancel()
            return false
        }
        return accepted.withLock { $0 }
    }

    func launchFinished() {
        Self.dataPause.withLock { $0 = nil }
        guard holding else { return }
        Task { await putBack("JIT handoff finished.") }
    }

    func restore() {
        guard pending != nil, !busy else { return }
        Task { await putBack("Recovery finished.") }
    }

    /// What a restart retry must do about the VPN. Another VPN stays in place.
    var restartVPN: MadeiraShortcut.LoopStart {
        .plan(loopRoute: LocalDevVPN.companionRoute, tunnel: LocalDevVPN.tunnelUp,
              other: monitor.currentPath.usesInterfaceType(.other))
    }

    // The VPN dropped before the retry. Reconnect it while data is still on.
    private func reconnectForRestart() async -> String? {
        guard restartVPN == .connect else { return "Another VPN may be active." }
        busy = true
        preparing = true
        defer {
            preparing = false
            busy = false
        }
        let companion = LocalDevVPN.name
        let connected = await connect()
        guard LocalDevVPN.name == companion else {
            // The shortcut was set up for the other app, as in begin().
            enabled = false
            return "The VPN app changed. Review the Madeira JIT setup."
        }
        guard connected, await foreground() else { return "The local VPN didn’t reconnect." }
        return nil
    }

    // A completed game has already used this process's JIT pool. Only the
    // network handoff is needed for a restart. Keep the existing VPN in place.
    private var canPauseForRestart: Bool {
        automatic && pending == nil && !busy && !playing && !preparing && !holding &&
            !restoring && !guidePresented && !JitSetup.shared.isActive && !TitleLaunch.shared.running &&
            LocalDevVPN.companionRoute && UIApplication.shared.applicationState == .active
    }

    /// Only called by the Retry button. The caller owns restoration on every
    /// failure, including a cancelled shortcut that may have paused data.
    func pauseForRestart() async -> MadeiraShortcut.RestartRetry.Pause {
        if !LocalDevVPN.companionRoute, automatic, pending == nil, !busy, !preparing,
           let issue = await reconnectForRestart() { return .stopped(issue) }
        guard canPauseForRestart else {
            return .stopped("The network or JIT settings changed before the retry.")
        }
        busy = true
        preparing = true
        restartProgress = "Pausing cellular data with Madeira…"
        pending = .data
        let reply = await run(MadeiraShortcut.start)
        if let issue = MadeiraShortcut.RestartRetry.shortcutIssue(reply) { return .stopped(issue) }
        restartProgress = "Checking the local connection…"
        var count = 0
        var checks = 0
        var state = Pause.waitingForData
        let deadline = ContinuousClock.now + .seconds(15)
        while !Task.isCancelled && ContinuousClock.now < deadline {
            state = samplePause(&count)
            switch state {
            case .otherNetwork: return .stopped("Wi-Fi or Ethernet connected during the retry.")
            case .paused:
                // Use the same local endpoints as Play. No second JIT attach.
                checks += 1
                if let interface = LocalDevVPN.companionInterface, let port = await respondingPort(),
                   interface == LocalDevVPN.companionInterface, pausedNow, !Task.isCancelled {
                    restartProgress = "Restarting Playport…"
                    return .ready(port)
                }
                if checks == 3 { return .stopped("The phone didn’t answer through the local VPN.") }
                try? await Task.sleep(for: .milliseconds(750))
            default: break
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        if state == .waitingForLoop { return .stopped("The local VPN disconnected.") }
        if state == .waitingForData { return .stopped("Cellular data stayed on.") }
        return .stopped("The network didn’t settle in time.")
    }

    // On failure the old process restores data. On success restart.json
    // carries the obligation even if iOS hadn't flushed UserDefaults yet.
    func finishRestartPause() async -> Bool {
        guard restartProgress != nil else { return true }
        defer {
            preparing = false
            busy = false
            restartProgress = nil
        }
        restartProgress = "Restoring cellular data…"
        // A cancelled shortcut can return before the path update arrives.
        try? await Task.sleep(for: .milliseconds(500))
        await putBack("Restart finished.")
        var gate = MadeiraShortcut.ResumeGate()
        for _ in 0..<40 {
            if gate.ready(active: UIApplication.shared.applicationState == .active,
                          cellular: cellObserved && cellMonitor.currentPath.status == .satisfied,
                          offlineChosen: false) {
                if pending == .data { pending = nil }
                return pending == nil
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        // A shortcut reply alone doesn't prove the phone is online.
        if pending == nil { pending = .data }
        return false
    }

    func active() {
        guard coldStart, UIApplication.shared.applicationState == .active else { return }
        coldStart = false
        if AppRestart.restoreCellular {
            pending = MadeiraShortcut.RestartRetry.recovery(pending: pending, handedOff: true)
            busy = true
            preparing = true
            restartProgress = "Restoring cellular data…"
            Task {
                try? await Task.sleep(for: .seconds(1))
                let restored = await finishRestartPause()
                AppRestart.shared.restartedOnCellular(restored: restored)
            }
            return
        }
        // Let the monitors settle before reopening a potentially missing shortcut.
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard !busy, !playing, !guidePresented else { return }
            settleData()
            if enabled && !onCellular { restore() }
        }
    }

    func beforeLaunch() async -> Bool {
        guard !playing, !busy, !guidePresented, !TitleLaunch.shared.running else { return false }
        settleData()
        playing = true
        playCancelled = false
        defer {
            playing = false
            needsConfirmation = false
            playCancelled = false
        }
        if pending != nil {
            message = "Turn Cellular Data back on and restore your preferred VPN. Confirm below to use guided Play instead of retrying the shortcut."
            busy = true
            needsConfirmation = true
            for _ in 0..<300 {
                if !needsConfirmation || playCancelled || Task.isCancelled { break }
                try? await Task.sleep(for: .milliseconds(200))
            }
            busy = false
            guard !needsConfirmation, !playCancelled, !Task.isCancelled else { return false }
            clearAfterManualRestore()
        }
        guard eligible else {
            playing = false
            return await JitSetup.shared.ensureReady()
        }
        // Try a working tunnel before asking for any data change. Only a
        // successful helper check can authorize launch. Keep this attempt short.
        message = "Checking the local connection…"
        busy = true
        if await loopbackAnswers(), !playCancelled, !BuiltInJitStatus.shared.busy {
            let stop = OSAllocatedUnfairLock(initialState: false)
            checking = stop
            let limit = Task {
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                stop.withLock { $0 = true }
            }
            let ready: Bool = await withCheckedContinuation { continuation in
                BuiltInJitStatus.shared.check(cancelled: stop) { result in
                    continuation.resume(returning: result == "ready")
                }
            }
            limit.cancel()
            checking = nil
            if ready && BuiltInJitStatus.shared.recentlyVerified {
                busy = false
                return !playCancelled && !Task.isCancelled
            }
        }
        busy = false
        guard !playCancelled, !Task.isCancelled else { return false }
        if !eligible {
            playing = false
            return await JitSetup.shared.ensureReady()
        }
        let ok: Bool
        if automatic {
            ok = await begin(test: false)
        } else {
            ok = await testWithControlCenter()
            if !ok { message = manualResult }
        }
        if ok {
            // Eligibility changes when data is off. Use what actually ran.
            let kind: MadeiraShortcut.DataPause = holding ? .automatic : .guided
            Self.dataPause.withLock { $0 = kind }
        }
        if !ok && !TitleLaunch.shared.running {
            TitleLaunch.shared.message = .init(title: "Madeira JIT", text: message)
        }
        return ok
    }

    func clearAfterManualRestore() {
        guard !busy else { return }
        pending = nil
        enabled = false
        BuiltInJitStatus.shared.invalidateReadiness()
        message = "Guided Play is ready."
    }
}

// Presented by the root, so a game can continue from the same Play tap.
struct CellularLaunchPrompt: View {
    @ObservedObject private var flow = MadeiraJIT.shared
    var body: some View {
        if let progress = flow.restartProgress {
            ZStack {
                Color.black.opacity(0.92).ignoresSafeArea()
                VStack(spacing: 16) {
                    ProgressView().tint(.white)
                    Text(progress).font(.headline)
                    Text("Return to Playport if prompted.").font(.subheadline)
                }
                .multilineTextAlignment(.center).foregroundStyle(.white).padding()
            }
        } else if flow.playing {
            ZStack {
                Color.black.opacity(0.82).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        Text("Madeira JIT").font(.title2.bold())
                        Text(flow.message).font(.headline)
                        if flow.needsConfirmation {
                            Button("I restored my network • Continue") { flow.confirmRecovery() }
                                .buttonStyle(.borderedProminent)
                        } else {
                            ProgressView().tint(.white)
                            if flow.manualTesting {
                                Text("Turn data back on at the JIT ready prompt, or if the launch stops.")
                            }
                        }
                        if flow.manualTesting || flow.needsConfirmation {
                            Button("Cancel launch") { flow.cancelPlay() }.buttonStyle(.bordered)
                        }
                    }
                    .multilineTextAlignment(.center).foregroundStyle(.white)
                    .padding(24).frame(maxWidth: 460)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        } else if flow.restoringForGame {
            ZStack {
                Color.black.opacity(0.90).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        Text("JIT ready").font(.title2.bold())
                        if flow.waitingForShortcut {
                            ProgressView().tint(.white)
                            Text("Restoring cellular data… Return to Playport when prompted.")
                        } else if flow.pending != nil {
                            Text("Check Cellular Data and your VPN. Confirm once you’ve restored both. Automatic setup will turn off.")
                            Button("I restored my network") { flow.clearAfterManualRestore() }
                                .buttonStyle(.borderedProminent)
                        } else {
                            Text("Turn Cellular Data back on in Control Center, then close it.")
                                .font(.headline)
                            Text("Your game will start when you return with data on.")
                            Button("Continue offline") { flow.continueOffline() }
                                .buttonStyle(.bordered)
                        }
                    }
                    .multilineTextAlignment(.center).foregroundStyle(.white)
                    .padding(24).frame(maxWidth: 480).frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

struct MadeiraRows: View {
    @ObservedObject private var flow = MadeiraJIT.shared
    @ObservedObject private var jit = BuiltInJitStatus.shared

    var body: some View {
        PadRow(id: "set:setup:madeiraGuide", title: title, subtitle: explanation,
               subtitleLines: nil, accessory: .chevron, hint: "Open") {
            guard !flow.busy else { return }
            if !jit.pairingFile && flow.pending == nil {
                guard !jit.busy, !OnDevicePairing.shared.busy else { return }
                JitSetup.shared.begin()
                return
            }
            flow.resetGuide()
            flow.guidePresented = true
        }
        .sheet(isPresented: $flow.guidePresented, onDismiss: { flow.guidePresented = false }) {
            MadeiraGuide()
                .preferredColorScheme(.dark)
                .interactiveDismissDisabled(flow.busy)
                .onOpenURL { flow.received($0) }
        }
        if flow.enabled && flow.pending == nil && !flow.busy {
            PadRow(id: "set:setup:madeiraAuto", title: "Automatic Madeira JIT",
                   accessory: .toggle(true), hint: "Turn off") {
                guard !flow.busy, flow.pending == nil else { return }
                flow.enabled = false
            }
        }
    }

    private var title: String {
        if flow.busy { return "Madeira JIT" }
        if flow.pending != nil { return "Madeira JIT • Restore network" }
        if !jit.pairingFile { return "Pair for Madeira JIT" }
        return "Madeira JIT • Cellular play"
    }

    private var explanation: String {
        if flow.busy { return flow.message }
        if flow.pending != nil { return "Check Cellular Data and your VPN, then tap here to continue with guided Play." }
        if !jit.pairingFile { return "Pair on Wi-Fi first, then return here for cellular setup." }
        return flow.enabled ? "Automatic on cellular with " + LocalDevVPN.name + ". Tap to test or review."
                            : "Guided Play is on. Tap Play on a downloaded game. No shortcut needed."
    }
}

// Opened from Settings › Setup check and from the setup checklist (SetupView.swift).
// Keep a single sheet alive through both app switches and the network test.
// Visiting an earlier page never erases the player's confirmations.
struct MadeiraGuide: View {
    private typealias Step = MadeiraShortcut.Step
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var flow = MadeiraJIT.shared
    @ObservedObject private var jit = BuiltInJitStatus.shared
    @AppStorage(LocalDevVPN.preference) private var loop = false
    @AppStorage("duo.madeira.added") private var added = false
    @AppStorage(MadeiraJIT.controlKey) private var directLoop = false
    @State private var reviewing: Step?
    @State private var opened: Step?
    @State private var linkError = ""
    @State private var suggestSwitch = false
    @State private var passed = false
    @State private var failed = false
    @State private var showHelp = false
    @State private var advanced: Bool

    /// `automatic` opens on the shortcut's steps instead of the overview.
    init(automatic: Bool = false) { _advanced = State(initialValue: automatic) }

    private var page: Step {
        reviewing ?? (flow.enabled ? .test : MadeiraShortcut.step(added: added, loop: loop, edited: directLoop))
    }

    private var state: MadeiraShortcut.TestState {
        .current(paired: jit.pairingFile, checking: jit.busy, wifi: flow.wifi, cellular: flow.cellular)
    }

    private var inGuide: Bool {
        !flow.busy && flow.pending == nil && !passed && !suggestSwitch && flow.manualResult.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if inGuide && advanced {
                    Button {
                        if let previous = page.previous(loop: loop) { go(previous) }
                        else { advanced = false; flow.resetGuide() }
                    } label: {
                        Label("Back", systemImage: "chevron.left").frame(minHeight: 46)
                    }
                } else if inGuide && !advanced && flow.enabled {
                    Button("Use guided Play") { flow.enabled = false }.frame(minHeight: 46)
                }
                Spacer()
                if !flow.busy && !passed {
                    Button("Close") { dismiss() }.frame(minHeight: 46)
                }
            }
            .padding(.horizontal, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if flow.busy {
                        ProgressView().controlSize(.large)
                        heading(flow.message)
                        if flow.manualTesting {
                            Text("Keep Wi-Fi off. This test won’t change your settings or start a game.")
                            secondary("Cancel test") { flow.cancelManual() }
                        } else {
                            Text("Allow any prompts from your VPN or Shortcuts. Return to Playport to continue.")
                        }
                    } else if flow.pending != nil {
                        recovery
                    } else if passed {
                        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(PP.ok)
                        heading("Cellular setup complete")
                        Text("JIT passed and data is back on. Check your VPN, then try a downloaded game. Madeira will run automatically on cellular.")
                        primary("Done") { dismiss() }
                    } else if !flow.manualResult.isEmpty {
                        heading("Control Center test")
                        Text(flow.manualResult)
                        primary("Close guide") { dismiss() }
                        secondary("Back to setup") { flow.resetGuide() }
                    } else if suggestSwitch {
                        suggestion
                    } else if !advanced {
                        simple
                    } else {
                        progress
                        switch page {
                        case .install: install
                        case .editLoop: edit
                        case .test: test
                        }
                        if !linkError.isEmpty { Text(linkError).foregroundStyle(PP.accent) }
                    }
                }
                .font(.body)
                .foregroundStyle(PP.soft)
                .frame(maxWidth: 510, alignment: .leading)
                .padding(22)
                .frame(maxWidth: .infinity)
            }
            .id(page)
        }
        .tint(PP.accent)
        .background(PP.background.ignoresSafeArea())
        .onAppear {
            guard flow.pending == nil, !flow.busy, !flow.enabled else { return }
            let app = UIApplication.shared
            suggestSwitch = MadeiraShortcut.suggestSwitch(loop: loop,
                hasLoop: app.canOpenURL(URL(string: "duoloop://enable")!),
                hasLocal: app.canOpenURL(URL(string: "localdevvpn://enable")!))
        }
        .onChange(of: loop) { _, _ in
            reviewing = nil
            opened = nil
            passed = false
        }
    }

    @ViewBuilder private var simple: some View {
        heading("Madeira JIT")
        if flow.enabled {
            Text("Automatic setup is on. Tap Play and allow Shortcuts to pause and restore cellular data.")
        } else {
            Label("Guided Play is on", systemImage: "checkmark.circle.fill")
                .foregroundStyle(PP.ok).font(.headline)
            Text("Tap Play on a downloaded game. Playport connects " + LocalDevVPN.name + " and checks the phone.")
            Text("Start with data on. If asked, turn Cellular Data off and close Control Center. When JIT is ready, turn data back on and close Control Center again to start the game. Restore data if you cancel.")
        }
        primary("Done") { dismiss() }
        secondary("Test with Control Center") {
            failed = false
            Task { await flow.testWithControlCenter() }
        }
        Divider()
        Text("Optional • Automatic setup").font(.headline)
        if loop {
            Text("The original Madeira shortcut uses LocalDevVPN. For Duo Loop, guided Play needs no edits. Automatic Duo Loop requires editing two shortcut actions.")
            if UIApplication.shared.canOpenURL(URL(string: "localdevvpn://enable")!) {
                secondary("Switch to LocalDevVPN for automatic setup") {
                    guard !LocalDevVPN.tunnelUp else {
                        linkError = "Disconnect Duo Loop first, then tap again."
                        return
                    }
                    flow.selectOtherVPN()
                    advanced = true
                    linkError = ""
                }
            }
        } else {
            Text("Add the original Madeira JIT shortcut once. Keep its actions unchanged.")
        }
        secondary(flow.enabled ? "Review shortcut" : "Set up automatic JIT") {
            advanced = true
            linkError = ""
        }
        if !linkError.isEmpty { Text(linkError).foregroundStyle(PP.accent) }
    }

    private var progress: some View {
        let number = page.number(loop: loop)
        let total = Step.test.number(loop: loop)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Step \(number) of \(total)  ·  \(loop ? "Duo Loop" : "LocalDevVPN")")
                .font(.headline).foregroundStyle(PP.accent)
            ProgressView(value: Double(number), total: Double(total))
        }
    }

    private var suggestion: some View {
        let other = loop ? "LocalDevVPN" : "Duo Loop"
        return VStack(alignment: .leading, spacing: 16) {
            heading("Use \(other)?")
            Text("Playport found \(other) on this phone. Your current choice is \(LocalDevVPN.name). Disconnect the old VPN before switching.")
            primary("Use \(other)") {
                flow.selectOtherVPN()
                suggestSwitch = false
            }
            secondary("Keep \(LocalDevVPN.name)") { suggestSwitch = false }
        }
    }

    @ViewBuilder private var install: some View {
        heading("Add the shortcut")
        if !loop && directLoop {
            Text("LocalDevVPN needs the original shortcut. Add it again and choose Replace for Madeira JIT, then come back.")
        } else {
            Text("In Shortcuts, tap **Add Shortcut**. Keep the name **Madeira JIT** and switch back to Playport.")
        }
        if opened == .install {
            primary("I added it") { installed() }
            secondary("Open the link again") { open(MadeiraShortcut.install) }
        } else {
            primary("Open in Shortcuts") { open(MadeiraShortcut.install) }
            if loop || !directLoop {
                secondary("I already have Madeira JIT") { installed() }
            }
        }
    }

    @ViewBuilder private var edit: some View {
        heading("Edit Madeira JIT in Shortcuts")
        Text("Playport manages Duo Loop. In the Shortcuts app, tap the small **×** at the top right of each of these two cards. Leave their places empty.")
        removalCard("1", "Directly above “Stop and output Current VPN”")
        removalCard("2", "Inside “If Text contains vpn-off”, before its “End If”")
        Text("Keep **both Cellular Data switches**, **Get Current VPN**, **Stop and output**, and the whole **vpn-restore** section, including **Connect to previous VPN**.")
        DisclosureGroup("No Unknown Action cards?", isExpanded: $showHelp) {
            Text("The first card may show LocalDevVPN or Connect to If Result. The second may say Disconnect. Remove only the VPN actions in those two places. If both are already gone, leave everything else alone.")
                .padding(.top, 8)
        }
        if opened == .editLoop {
            primary("I removed both cards") { configured() }
            secondary("Reopen the shortcut") { open(MadeiraShortcut.editor) }
        } else {
            primary("Open Madeira JIT") { open(MadeiraShortcut.editor) }
            secondary("Both cards are already gone") { configured() }
        }
        Text("Playport can’t see your edits. Return here after checking both places.")
            .font(.footnote)
    }

    private func removalCard(_ number: String, _ location: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(number + ". Unknown Action").font(.headline).foregroundStyle(PP.text)
            Text(location).font(.subheadline)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(PP.raised, in: RoundedRectangle(cornerRadius: 15))
    }

    @ViewBuilder private var test: some View {
        heading("Test on cellular")
        if failed {
            Text(flow.message.isEmpty ? "Close any running game, then try again." : flow.message)
                .foregroundStyle(PP.accent)
        }
        switch state {
        case .pairing:
            Text("Close this guide and tap Pair for Madeira JIT on Wi-Fi first.")
        case .checking:
            ProgressView("Finishing the current JIT check…")
        case .disconnectWiFi:
            Text("Open Control Center and disconnect Wi-Fi. Leave cellular data on. This screen updates automatically.")
        case .turnOnData:
            Text("Turn on cellular data and disconnect Wi-Fi or Ethernet. Wait for your cellular connection.")
        case .ready:
            Label("Cellular connected", systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(PP.ok)
        }
        if loop && directLoop {
            Text("Playport handles Duo Loop. Allow Shortcuts to turn cellular data off and back on. The test won’t start a game.")
        } else {
            Text("Shortcuts briefly turns data off, then back on. Allow the prompts. No game will start.")
        }
        primary(failed ? "Try again" : flow.enabled ? "Run test" : "Test & enable") {
            guard state == .ready, !flow.busy else { return }
            failed = false
            Task {
                let success = await flow.testAndEnable()
                passed = success
                failed = !success
            }
        }
        .disabled(state != .ready)
        .opacity(state == .ready ? 1 : 0.5)
        if failed {
            secondary("Check the shortcut") { go(loop ? .editLoop : .install) }
        }
    }

    @ViewBuilder private var recovery: some View {
        heading("Madeira JIT")
        Text("The previous shortcut didn’t finish. Turn Cellular Data back on and check that your preferred VPN is connected. Keep your existing pairing.")
        primary("I restored my network • Use guided Play") {
            flow.clearAfterManualRestore()
            advanced = false
            failed = false
        }
        Text("This turns off automatic setup. Tap Play on a downloaded game to continue without Shortcuts.")
        secondary("Retry network restore") {
            failed = false
            flow.restore()
        }
    }

    private func installed() {
        added = true
        if !loop || opened == .install {
            flow.enabled = false
            directLoop = false
        }
        go(loop ? .editLoop : .test)
    }

    private func configured() {
        flow.enabled = false
        directLoop = true
        go(.test)
    }

    private func go(_ step: Step) {
        flow.resetGuide()
        reviewing = step
        opened = nil
        linkError = ""
        failed = false
        showHelp = false
    }

    private func open(_ url: URL?) {
        let step = page
        linkError = ""
        Task {
            guard let url, await UIApplication.shared.open(url, options: [:]) else {
                linkError = "Couldn’t open the link. Check that Shortcuts is installed and try again."
                return
            }
            // Opening the app changes the prompt, never the saved step.
            if step == page { opened = step }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title.bold()).foregroundStyle(PP.text)
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).foregroundStyle(PP.onAccent)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(PP.accent, in: RoundedRectangle(cornerRadius: 15))
        }.buttonStyle(.plain)
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body.weight(.medium)).foregroundStyle(PP.text)
                .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
