// SPDX-License-Identifier: GPL-3.0-or-later
// Root-owned, same-phone setup. A pending Play awaits sheet dismissal before
// starting the runtime; no title, code or temporary credential persists on disk.
// A first run starts at the checklist (UI/SetupView.swift), whose pairing step
// begins this; a Play with no pairing or LocalDevVPN down begins it too (ensureReady).
import Foundation
import os
import PlayportKit
import SwiftUI
import UIKit

@MainActor
final class JitSetup: ObservableObject {
    static let shared = JitSetup()
    enum Phase { case preparing, pairing, vpn, connectingVPN, checking, cellular, testingCellular, cellularPassed, failed, ready, cancelled }
    @Published private(set) var presented = false
    @Published private(set) var phase = Phase.preparing
    @Published private(set) var message = "Preparing game debugging…"
    private var visible = false
    private var generation = 0
    private var repair = false
    private var original: Data?
    private var candidate: Data?
    private var cancellation = OSAllocatedUnfairLock(initialState: false)
    private var waiter: CheckedContinuation<Bool, Never>?
    private var preparation: Task<Void, Never>?
    private var dismissing = false
    private var replacementConflict = false
    private var retries = 0
    private var cellularTask: Task<Void, Never>?
    private var wasCellular = false
    private var retryTask: Task<Void, Never>?
    @Published private(set) var offersRestart = false


    /// Only reuse a recent successful helper check, never a route alone.
    var isActive: Bool { presented || visible || dismissing }

    func ensureReady() async -> Bool {
        guard !TitleLaunch.shared.running, !TitleLaunch.shared.spent else { return false }
        // A setup already visible (the checklist's pairing step) may be up before the driver's Play.
        // Join it once; subsequent duplicate Play requests are refused.
        if isActive {
            guard waiter == nil else { return false }
            return await withCheckedContinuation { waiter = $0 }
        }
        guard waiter == nil else { return false }
        // JIT from another app (JitMethod): that app has its own pairing and tunnel.
        guard JitProvider.method.usesPairing else { return true }
        do {
            if try BuiltInJit.storedPairingData() != nil, BuiltInJit.hasGetTaskAllow,
               BuiltInJit.helperBundled, BuiltInJitStatus.shared.recentlyVerified { return true }
        } catch { /* Present a recoverable Keychain error, not an automatic replacement. */ }
        return await withCheckedContinuation { continuation in
            waiter = continuation
            begin()
        }
    }

    func begin(repair: Bool = false, wasCellular: Bool = false) {
        guard !presented, !visible, !dismissing, !TitleLaunch.shared.running, !TitleLaunch.shared.spent else { return }
        replacementConflict = false
        preparation?.cancel()
        preparation = nil
        generation += 1
        cancellation = OSAllocatedUnfairLock(initialState: false)
        retries = 0
        offersRestart = false
        self.repair = repair
        self.wasCellular = wasCellular
        original = nil
        candidate = nil
        visible = false
        phase = .preparing
        message = "Preparing game debugging…"
        presented = true
    }

    func appeared() { visible = true; advance() }
    func sceneBecameActive() {
        OnDevicePairing.shared.codeWindow.dock()
        if presented, visible { advance() }
    }

    private func advance() {
        guard presented, visible, UIApplication.shared.applicationState == .active else { return }
        switch phase {
        case .preparing:
            guard preparation == nil else { return }
            let id = generation
            preparation = Task {
                defer { if id == generation { preparation = nil } }
                while BuiltInJitStatus.shared.busy || OnDevicePairing.shared.busy {
                    guard id == generation, presented, !Task.isCancelled else { return }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                guard id == generation, presented, UIApplication.shared.applicationState == .active else { return }
                guard BuiltInJit.hasGetTaskAllow else {
                    fail("This install cannot enable game debugging. Re-sign Playport with a development signature."); return
                }
                if candidate == nil {
                    do { original = try BuiltInJit.storedPairingData() }
                    catch { fail("The Keychain could not be read. Unlock this iPhone and try again. Your pairing was not replaced."); return }
                }
                // Try the saved pairing before opening iOS pairing again.
                if original != nil, repair, candidate == nil, offerCellularCheck() { return }
                if candidate == nil && (original == nil || repair) {
                    phase = .pairing
                    message = "Pair this iPhone"
                    OnDevicePairing.shared.start { data, failure in
                        guard id == self.generation, self.presented else { return }
                        guard let data else { self.fail(failure ?? "Pairing did not complete."); return }
                        self.candidate = data
                        self.phase = .vpn
                        self.advance()
                    }
                } else {
                    phase = .vpn
                    advance()
                }
            }
        case .vpn:
            if offerCellularCheck() { return }
            if LocalDevVPN.tunnelUp { checkReadiness(); return }
            connectVPN(restart: false)
        case .ready: finishPresentation()
        default: break
        }
    }

    func restartVPN() {
        guard phase == .failed || phase == .cellular, presented, offersRestart else { return }
        wasCellular = wasCellular || MadeiraJIT.shared.setupRoute(candidate: candidate != nil) == .cellular
        retries = 0
        connectVPN(restart: true)
    }

    private func connectVPN(restart: Bool) {
        offersRestart = false
        phase = .connectingVPN
        message = restart ? "Restarting \(LocalDevVPN.name)…" : "Connecting \(LocalDevVPN.name)… Allow its VPN configuration if iOS asks."
        let id = generation
        let completion: @MainActor (LocalDevVPN.Outcome) -> Void = { outcome in
            guard id == self.generation, self.presented else { return }
            switch outcome {
            case .connected:
                self.phase = .vpn
                self.advance()
            case .notInstalled:
                self.fail(LocalDevVPN.openFailure)
            case .notConnected:
                self.fail("Check that only \(LocalDevVPN.name) is connected and tap Continue.")
            case .late:
                self.fail("Tap Continue to finish setting up game debugging.")
            }
        }
        if restart { LocalDevVPN.restart(then: completion) }
        else { LocalDevVPN.connect(then: completion) }
    }

    private func checkReadiness() {
        guard !BuiltInJitStatus.shared.busy else {
            phase = .preparing
            advance()
            return
        }
        guard BuiltInJit.helperBundled else {
            BuiltInJitStatus.log("setup: PlugIns/PlayportJIT.appex is not in the app bundle")
            fail(JitFailureReason.helperMissingMessage)
            return
        }
        phase = .checking
        message = "Preparing game debugging… The disk image downloads and mounts automatically."
        let id = generation
        BuiltInJitStatus.shared.check(pairingFile: candidate, cancelled: cancellation) { status in
            guard id == self.generation, self.presented else { return }
            guard status == "ready" else {
                if JitConnection.connectionFailed(status), self.offerCellularCheck() { return }
                let routed = LocalDevVPN.tunnelUp
                if let seconds = JitConnection.retryDelay(status: status, retries: self.retries, routed: routed) {
                    self.retries += 1
                    self.message = "Waiting for the debugging service… Retry \(self.retries) of 2."
                    self.retryTask = Task {
                        try? await Task.sleep(for: .seconds(seconds))
                        guard !Task.isCancelled, id == self.generation, self.presented else { return }
                        self.phase = .vpn
                        self.advance()
                    }
                    return
                }
                self.offersRestart = JitConnection.connectionFailed(status) && routed
                self.fail(JitConnection.connectionFailed(status)
                    ? JitConnection.advice(routed: routed, reason: BuiltInJitStatus.shared.detail)
                    : (BuiltInJitStatus.shared.failureReason?.message ?? "Game debugging could not be prepared.")
                        + " Tap Continue to try again.")
                return
            }
            guard self.commitVerifiedPairing() else { return }
            self.phase = .ready
            self.message = "Ready"
            // Never launch/dismiss over system Settings or another app.
            if UIApplication.shared.applicationState == .active { self.finishPresentation() }
        }
    }

    private func commitVerifiedPairing() -> Bool {
        do {
            if let data = self.candidate {
                try BuiltInJit.commitGeneratedPairing(data, replacing: self.original)
                BuiltInJitStatus.shared.generatedPairingCommitted()
                OnDevicePairing.shared.discardCredentials()
                self.candidate = nil
                BuiltInJitStatus.log("on-device setup: verified pairing committed to Keychain")
            }
        } catch {
            if case BuiltInJit.Failure.helper(let why) = error, why.contains("changed during setup") {
                self.replacementConflict = true
                self.candidate = nil
                self.repair = false
                OnDevicePairing.shared.discardCredentials()
                self.fail("Another pairing was saved during setup. Tap Continue to use it; it was not replaced.")
            } else {
                self.fail("The pairing could not be saved. Your existing pairing was not replaced.")
            }
            return false
        }
        return true
    }

    /// Keep the check in the current sheet. Presenting the Madeira guide over
    /// this sheet can lose the prompt when returning from the VPN app.
    private func offerCellularCheck() -> Bool {
        let flow = MadeiraJIT.shared
        switch flow.setupRoute(candidate: candidate != nil, wasCellular: wasCellular) {
        case .ordinary: return false
        case .restore:
            offersRestart = false
            fail("Restore your connection in Settings → Setup check → Madeira JIT before checking again.")
        case .cellular:
            wasCellular = true
            offersRestart = LocalDevVPN.companionRoute
            phase = .cellular
            message = candidate == nil
                ? "Test your saved pairing first. Leave Cellular Data on until prompted. No shortcut or game launch is needed."
                : "Test the new pairing with Cellular Data on. Playport will ask you when to pause data. Your pairing is saved only after the test passes."
        }
        return true
    }

    var canPairAgain: Bool { repair && original != nil && candidate == nil }

    func pairAgain() {
        guard presented, phase == .cellular, canPairAgain else { return }
        guard MadeiraJIT.shared.wifi, MadeiraJIT.shared.setupRoute() == .ordinary else {
            message = "Connect to Wi-Fi before pairing again, then tap Pair again. You can test your saved pairing on cellular now."
            return
        }
        phase = .preparing
        advance()
    }

    func testCellular() {
        let flow = MadeiraJIT.shared
        guard presented, phase == .cellular, !flow.busy, cellularTask == nil else { return }
        let id = generation
        phase = .testingCellular
        cellularTask = Task {
            defer { if generation == id { cellularTask = nil } }
            guard presented, generation == id, !Task.isCancelled else { return }
            let passed = await flow.testForSetup(pairingFile: candidate)
            guard presented, generation == id, !Task.isCancelled else { return }
            if passed {
                guard commitVerifiedPairing() else {
                    BuiltInJitStatus.shared.invalidateReadiness()
                    message += " Turn Cellular Data back on."
                    return
                }
                // A diagnostic must never hand an offline session to a waiting Play.
                phase = .cellularPassed
                message = "JIT check passed. Turn Cellular Data back on, close Control Center and tap Done. Then tap Play with data on."
            } else {
                phase = .cellular
                offersRestart = LocalDevVPN.companionRoute
                message = flow.manualResult.isEmpty ? "Restore Cellular Data and try again." : flow.manualResult
            }
        }
    }

    private func finishPresentation() {
        guard presented else { return }
        if visible { dismissing = true }
        presented = false
        if !visible { resumeWaiter(phase == .ready) }
    }

    func retry() {
        guard presented, phase == .failed else { return }
        retries = 0
        offersRestart = false
        if replacementConflict {
            replacementConflict = false
            original = nil
            phase = .preparing
        } else if candidate != nil || (!repair && original != nil) {
            phase = .vpn
        } else { phase = .preparing }
        advance()
    }

    private func fail(_ text: String) { phase = .failed; message = text }

    func cancel() {
        if phase == .testingCellular {
            MadeiraJIT.shared.cancelManual()
            cellularTask?.cancel()
            cellularTask = nil
            BuiltInJitStatus.shared.invalidateReadiness()
        }
        retryTask?.cancel()
        retryTask = nil
        preparation?.cancel()
        preparation = nil
        generation += 1
        cancellation.withLock { $0 = true }
        OnDevicePairing.shared.stop()
        candidate = nil
        original = nil
        phase = .cancelled
        finishPresentation()
    }

    private func resumeWaiter(_ ready: Bool) {
        let continuation = waiter
        waiter = nil
        continuation?.resume(returning: ready)
    }

    /// Root sheet onDismiss: consume a pending Play exactly once, after the
    /// presentation has gone. Cold launch never resurrects an executable request.
    func dismissed() {
        visible = false
        dismissing = false
        let ready = phase == .ready
        if !ready { cancel() }
        original = nil
        candidate = nil
        resumeWaiter(ready)
    }
}

struct JitSetupSheet: View {
    @ObservedObject private var setup = JitSetup.shared
    @ObservedObject private var flow = MadeiraJIT.shared
    @ObservedObject private var pairing = OnDevicePairing.shared
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Set up game debugging").font(.title2.bold())
                    if setup.phase == .pairing {
                        if let code = pairing.code {
                            // Plain text first: the picture-in-picture layer below shows
                            // nothing for someone who has picture in picture turned off.
                            Text("Pairing code").font(.headline).foregroundStyle(.secondary)
                            Text(verbatim: String(code.prefix(3)) + " " + String(code.suffix(3)))
                                .font(.system(size: 56, weight: .semibold, design: .monospaced))
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel("Pairing code \(code.map(String.init).joined(separator: " "))")
                            PairingCodeView(window: pairing.codeWindow)
                                .aspectRatio(720.0 / 270.0, contentMode: .fit)
                            Text("If the code does not float over Settings (Picture in Picture is off in Settings → General), remember it before you tap Open Settings.")
                                .font(.footnote).foregroundStyle(.secondary)
                            Button("Open Settings") { pairing.openSettings() }
                                .buttonStyle(.borderedProminent).controlSize(.large)
                        }
                        Text(pairing.status)
                        Text("Playport finishes setup by itself when you come back.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if setup.phase == .testingCellular {
                        ProgressView()
                        Text(flow.message)
                        Text("Keep the VPN connected. Turn Cellular Data back on after the test or if you cancel.")
                        Button("Stop test") { flow.cancelManual() }.disabled(!flow.manualTesting)
                    } else if setup.phase == .cellular {
                        Text(setup.message)
                        Button("Test with Control Center") { setup.testCellular() }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        if setup.offersRestart {
                            Button("Restart " + LocalDevVPN.name) { setup.restartVPN() }
                                .buttonStyle(.bordered)
                        }
                        if setup.canPairAgain {
                            Button("Pair again on Wi-Fi") { setup.pairAgain() }.buttonStyle(.bordered)
                        }
                    } else if setup.phase == .cellularPassed {
                        Text(setup.message)
                        Button("Done") { setup.cancel() }.buttonStyle(.borderedProminent)
                    } else {
                        if setup.phase != .failed { ProgressView() }
                        Text(setup.message)
                    }
                    if setup.phase == .failed {
                        if setup.offersRestart {
                            Button("Restart " + LocalDevVPN.name) { setup.restartVPN() }
                                .buttonStyle(.borderedProminent).controlSize(.large)
                            Text("This turns the selected VPN off and back on, then checks JIT again. Your pairing stays on this phone.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Button("Continue") { setup.retry() }.buttonStyle(.bordered).controlSize(.large)
                        Button("Playport permissions in iOS Settings") {
                            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                        }
                    }
                    Text("Developer Mode and system permissions need your approval. No computer or pairing file is needed on iOS 27.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(24)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { setup.cancel() } } }
        }
        .interactiveDismissDisabled()
        .onAppear { setup.appeared() }
    }
}
