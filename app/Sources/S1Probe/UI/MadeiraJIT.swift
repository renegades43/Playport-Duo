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
            Task { @MainActor [weak self] in self?.cellObserved = true }
        }
        cellMonitor.start(queue: queue)
        monitor.start(queue: queue)
    }

    private var onCellular: Bool {
        let path = monitor.currentPath
        return MadeiraShortcut.cellularOnly(
            satisfied: path.status == .satisfied, cellular: path.usesInterfaceType(.cellular),
            wifi: path.usesInterfaceType(.wifi), wired: path.usesInterfaceType(.wiredEthernet))
    }

    private var eligible: Bool {
        guard #available(iOS 27, *) else { return false }
        return JitProvider.method == .builtIn && BuiltInJitStatus.shared.pairingFile && onCellular
    }

    var automatic: Bool { enabled && eligible }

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

    private typealias Pause = MadeiraShortcut.PauseState

    private func samplePause(_ count: inout Int) -> Pause {
        let path = monitor.currentPath
        return Pause.sample(cellularUnavailable: cellObserved && cellMonitor.currentPath.status == .unsatisfied,
            defaultUsesCellular: path.status == .satisfied && path.usesInterfaceType(.cellular),
            wifiOrWired: path.status == .satisfied &&
                (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)),
            loop: LocalDevVPN.usesLoop && LocalDevVPN.companionRoute,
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
        case .waitingForLoop: return "Duo Loop lost its route. Reconnect with data on, then try again."
        case .otherNetwork: return "Wi-Fi or Ethernet connected during the test. Disconnect it and try again."
        default: return "The connection changed. Close Control Center and try again."
        }
    }

    private func loopCheck(manual: Bool) async -> String? {
        message = manual ? "Turn off Cellular Data in Control Center, then close it. Leave Duo Loop connected."
                         : "Waiting for cellular data to pause…"
        var count = 0
        var state = Pause.waitingForData
        for _ in 0..<(manual ? 180 : 32) {
            if cancelled || Task.isCancelled { return "Test cancelled." }
            let previous = state
            state = samplePause(&count)
            if state == .paused || state == .otherNetwork { break }
            if manual && previous != state && state == .waitingForLoop {
                message = "Waiting for Duo Loop to reconnect…"
            } else if manual && previous != state && state == .waitingForData {
                message = "Turn off Cellular Data in Control Center, then close it. Leave Duo Loop connected."
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        if manual && state == .waitingForData {
            return "Playport couldn’t confirm a cellular pause. Turn off Cellular Data, leave Wi-Fi off and close Control Center during the test."
        }
        guard state == .paused else { return pauseFailure(state) }
        message = "Waiting for the phone’s pairing service through Duo Loop…"
        var port: UInt16?
        for attempt in 0..<3 {
            if cancelled || Task.isCancelled { return "Test cancelled." }
            guard pausedNow else { return pauseFailure(samplePause(&count)) }
            port = await respondingPort()
            if port != nil { break }
            if attempt < 2 { try? await Task.sleep(for: .milliseconds(400)) }
        }
        if cancelled || Task.isCancelled { return "Test cancelled." }
        guard pausedNow else { return pauseFailure(samplePause(&count)) }
        guard let port else {
            return "Duo Loop has a route, but the phone’s pairing service didn’t stay connected. Reconnect Duo Loop with data on."
        }
        message = "Checking game debugging…"
        let outcome = await prepare(port: port)
        if cancelled || Task.isCancelled { return "Test cancelled." }
        guard pausedNow else { return pauseFailure(samplePause(&count)) }
        guard let outcome else { return "The JIT check couldn’t start. Close any game and try again." }
        switch outcome {
        case "ready": return nil
        case JitConnection.resetStatus:
            return "Reset (54). The pairing port answered, but the debugging connection reset. Try Wi-Fi or a hotspot."
        case "unreachable":
            return "The pairing port answered, then the debugging service became unreachable. Reconnect Duo Loop."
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

    // The user controls both switches. Never run a shortcut, opt into automatic
    // launches, stop a VPN or claim that cellular data was restored here.
    func testWithControlCenter() async {
        guard !busy, !preparing, pending == nil else { return }
        manualResult = ""
        // Only this deliberate test accepts a VPN-only default path when
        // the dedicated cellular monitor confirms an available mobile path.
        let path = monitor.currentPath
        let masked = path.usesInterfaceType(.other) && !path.usesInterfaceType(.wifi) &&
            !path.usesInterfaceType(.wiredEthernet) && cellObserved && cellMonitor.currentPath.status == .satisfied
        guard #available(iOS 27, *), JitProvider.method == .builtIn, BuiltInJitStatus.shared.pairingFile,
              (onCellular || masked), LocalDevVPN.usesLoop, !BuiltInJitStatus.shared.busy,
              !TitleLaunch.shared.running, !JitSetup.shared.isActive else {
            manualResult = "Finish pairing, close any game, disconnect Wi-Fi and leave cellular data on."
            return
        }
        guard LocalDevVPN.companionRoute else {
            manualResult = "Connect Duo Loop with data on first. Return here and tap Test with Control Center."
            return
        }
        busy = true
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
            busy = false
            cancelled = false
        }
        if let problem = await loopCheck(manual: true) {
            BuiltInJitStatus.shared.invalidateReadiness()
            let note = manualTimeout ? "The JIT test timed out after 90 seconds." : problem
            manualResult = note + " Turn Cellular Data back on in Control Center if it’s off."
        } else {
            manualResult = "JIT readiness passed. Leave data off, close this guide and start a downloaded game. Turn Cellular Data back on once the game opens or if you stop. Automatic setup hasn’t changed."
        }
        message = manualResult
    }

    private func prepare(port: UInt16? = nil) async -> String? {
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
            status.check(initialPort: port, cancelled: stop, then: { continuation.resume(returning: $0) })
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
            default:
                reason = direct
                    ? "Check the name Madeira JIT and remove the two old VPN actions. Tap Check the shortcut for help."
                    : "Check the name Madeira JIT and the VPN actions in Shortcuts."
            }
            await putBack(reason)
            return false
        }
        if !direct {
            pending = .plan(connectedByApp: openedHere, previous: previous, companion: companion)
        }
        armWatchdog()
        let problem: String?
        if LocalDevVPN.usesLoop {
            problem = await loopCheck(manual: false)
        } else {
            message = "Checking game debugging…"
            let result = await prepare()
            let ready = result == "ready"
            let reset = result == JitConnection.resetStatus
            problem = ready ? nil : (reset ? "Reset (54). Try Wi-Fi or another phone’s hotspot."
                                           : "JIT didn’t start. Check the VPN connection and try again.")
        }
        guard pending != nil, !restoring, !expired else { return false }
        let ok = problem == nil
        guard ok, !Task.isCancelled, await foreground(), !expired, !TitleLaunch.shared.running,
              !LocalDevVPN.usesLoop || pausedNow else {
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
        if let input = plan.shortcutInput {
            if case .success = await run(input) {
                // Persist the remaining step before opening Duo Loop. A retry
                // after this point must not run the data shortcut a second time.
                pending = plan.afterData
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
        if flow.pending != nil { return "Restore network" }
        if !jit.pairingFile { return "Pair for Madeira JIT" }
        return flow.enabled ? "Check Madeira JIT" : "Set up Madeira JIT"
    }

    private var explanation: String {
        if flow.busy || flow.pending != nil { return flow.message }
        if !jit.pairingFile { return "Pair on Wi-Fi first, then return here for cellular setup." }
        return flow.enabled ? "Automatic on cellular with " + LocalDevVPN.name + ". Tap to test or review."
                            : "Play on cellular. The guide saves your place when you switch apps."
    }
}

// Keep a single sheet alive through both app switches and the network test.
// Visiting an earlier page never erases the player's confirmations.
private struct MadeiraGuide: View {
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
                if inGuide, let previous = page.previous(loop: loop) {
                    Button { go(previous) } label: {
                        Label("Back", systemImage: "chevron.left").frame(minHeight: 46)
                    }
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
                            Text("Allow any prompts in Shortcuts. Playport will check the connection when you return.")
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
                    } else {
                        if loop {
                            secondary("Test with Control Center") {
                                failed = false
                                Task { await flow.testWithControlCenter() }
                            }
                            Text("No shortcut needed. Connect Duo Loop with Wi-Fi off and cellular data on. You’ll briefly pause data yourself.")
                            Divider()
                        }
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
        heading("Remove two old actions")
        Text("Playport handles Duo Loop now. Tap the **×** on these two rows in Shortcuts. Leave the spaces empty.")
        removalCard("1", "Just above “Stop and output Current VPN”", "Connect to If Result")
        removalCard("2", "Inside “If Text contains vpn-off”", "Disconnect")
        Text("Either row may say **Unknown Action** or **LocalDevVPN**. Keep the cellular switches and **vpn-restore**.")
        if opened == .editLoop {
            primary("Both rows are gone") { configured() }
            secondary("Reopen the shortcut") { open(MadeiraShortcut.editor) }
        } else {
            primary("Open Madeira JIT") { open(MadeiraShortcut.editor) }
            secondary("I already removed both") { configured() }
        }
        DisclosureGroup("Already started the old setup?", isExpanded: $showHelp) {
            Text("Remove any Connect or Disconnect rows you added in those two spots, including ones that say If Result or Duo Loop. Keep Get Current VPN and Stop and output. You don’t need to search for Set VPN or select a variable.")
                .padding(.top, 8)
        }
    }

    private func removalCard(_ number: String, _ location: String, _ action: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(number + ". " + location).font(.subheadline.weight(.medium))
            HStack(spacing: 8) {
                Text(action).font(.headline).foregroundStyle(PP.text)
                Spacer()
                Image(systemName: "xmark.circle.fill").foregroundStyle(PP.accent)
                    .accessibilityLabel("Remove in Shortcuts")
            }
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
        heading("Restore your connection")
        if flow.pending == .stopLoop {
            Text("Duo Loop still needs to disconnect. Retry here or disconnect it in Duo Loop.")
        } else {
            Text("Check cellular data and your VPN. Allow Shortcuts to finish before trying again.")
        }
        primary("Restore network") {
            failed = false
            flow.restore()
        }
        Text("If the shortcut is missing, turn cellular data back on and restore your VPN in Settings first.")
        secondary("I restored both manually") {
            flow.clearAfterManualRestore()
            failed = false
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
