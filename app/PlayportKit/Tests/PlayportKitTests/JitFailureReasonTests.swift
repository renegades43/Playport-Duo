// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import PlayportKit

final class JitFailureReasonTests: XCTestCase {
    private typealias Route = MadeiraShortcut.SetupRoute

    func testCellularRetryOnlyBeforeRelaunchWasSent() {
        for step: Int32 in -1...6 {
            for path: MadeiraShortcut.LaunchPath in [.ordinary, .guided, .shortcut, .recovery] {
                for continuing in [false, true] {
                    for retried in [false, true] {
                        for vpn: MadeiraShortcut.LoopStart in [.keep, .connect, .blocked] {
                            let offered = MadeiraShortcut.RestartRetry.canOffer(
                                step: step, continuing: continuing, retried: retried,
                                path: path, vpn: vpn)
                            let safe = [3, 4].contains(step) && !continuing && !retried
                            XCTAssertEqual(offered, safe && path == .shortcut && vpn != .blocked)
                        }
                    }
                }
            }
        }
    }

    func testRestartCanRecoverDataWithoutChangingVPNOwnership() {
        typealias Retry = MadeiraShortcut.RestartRetry
        XCTAssertNil(Retry.recovery(pending: nil, handedOff: false))
        XCTAssertEqual(Retry.recovery(pending: nil, handedOff: true), .data)
        for plan: MadeiraShortcut.Restore in [.data, .disconnect, .previous, .dataThenStopLoop, .stopLoop] {
            XCTAssertEqual(Retry.recovery(pending: plan, handedOff: true), plan)
        }
    }

    func testRestartReportKeepsCodesWithoutTheMessage() {
        typealias Retry = MadeiraShortcut.RestartRetry
        XCTAssertEqual(Retry.failure(step: 3, line: "RemotePairing tunnel and RSD failed: [-7/54] private text [1/2]"),
                       "step 3 [-7/54]")
        XCTAssertEqual(Retry.failure(step: 4, line: "app service"), "step 4")
        XCTAssertEqual(Retry.failure(step: -1, line: nil), "step -1")
    }

    func testRestartStopsOnCancellationOrMissingShortcutReply() {
        typealias Retry = MadeiraShortcut.RestartRetry
        XCTAssertNil(Retry.shortcutIssue(.success("private output")))
        let issues = [MadeiraShortcut.Reply.cancelled, .failed, .timeout, .unavailable]
            .compactMap { Retry.shortcutIssue($0) }
        XCTAssertEqual(Set(issues).count, 4)
    }

    func testSetupSurvivesVPNRestartMaskingCellular() {
        XCTAssertEqual(Route.choose(builtIn: true, hasPairing: true, pending: false,
                                    cellular: true, wasCellular: false, wifiOrWired: false), .cellular)
        XCTAssertEqual(Route.choose(builtIn: true, hasPairing: true, pending: false,
                                    cellular: false, wasCellular: true, wifiOrWired: false), .cellular)
        XCTAssertEqual(Route.choose(builtIn: true, hasPairing: true, pending: false,
                                    cellular: false, wasCellular: true, wifiOrWired: true), .ordinary)
    }

    func testSetupKeepsUnpairedExternalAndOfflineFlows() {
        XCTAssertEqual(Route.choose(builtIn: true, hasPairing: false, pending: false,
                                    cellular: true, wasCellular: false, wifiOrWired: false), .ordinary)
        XCTAssertEqual(Route.choose(builtIn: false, hasPairing: true, pending: false,
                                    cellular: true, wasCellular: true, wifiOrWired: false), .ordinary)
        XCTAssertEqual(Route.choose(builtIn: true, hasPairing: true, pending: false,
                                    cellular: false, wasCellular: false, wifiOrWired: false), .ordinary)
    }

    func testRestoreWinsOverCellularRetry() {
        for local in [true, false] {
            XCTAssertEqual(Route.choose(builtIn: true, hasPairing: true, pending: true,
                                        cellular: true, wasCellular: true, wifiOrWired: local), .restore)
        }
    }

    func testDataReappearingUnderControlCenterDoesNotLaunch() {
        var gate = MadeiraShortcut.ResumeGate()
        for _ in 0..<10 {
            XCTAssertFalse(gate.ready(active: false, cellular: true, offlineChosen: false))
        }
        XCTAssertFalse(gate.ready(active: true, cellular: true, offlineChosen: false))
        XCTAssertFalse(gate.ready(active: true, cellular: false, offlineChosen: false))
        XCTAssertFalse(gate.ready(active: true, cellular: true, offlineChosen: false))
        XCTAssertFalse(gate.ready(active: true, cellular: true, offlineChosen: false))
        XCTAssertTrue(gate.ready(active: true, cellular: true, offlineChosen: false))
    }

    func testExplicitOfflineChoiceStillRequiresForeground() {
        var gate = MadeiraShortcut.ResumeGate()
        for _ in 0..<4 {
            XCTAssertFalse(gate.ready(active: true, cellular: false, offlineChosen: false))
            XCTAssertFalse(gate.ready(active: false, cellular: false, offlineChosen: true))
        }
        for i in 1...3 {
            XCTAssertEqual(gate.ready(active: true, cellular: false, offlineChosen: true), i == 3)
        }
    }

    func testAutomaticRestoreWaitsForBothShortcutAndVPN() {
        var gate = MadeiraShortcut.ResumeGate()
        for _ in 0..<5 {
            XCTAssertFalse(gate.ready(active: true, cellular: true, offlineChosen: false, restoring: true))
        }
        for plan: MadeiraShortcut.Restore in [.data, .stopLoop, .previous, .disconnect, .dataThenStopLoop] {
            for _ in 0..<5 {
                XCTAssertFalse(gate.ready(active: true, cellular: true, offlineChosen: true, pending: plan))
            }
        }
        for _ in 0..<2 {
            XCTAssertFalse(gate.ready(active: true, cellular: true, offlineChosen: false))
        }
        XCTAssertFalse(gate.ready(active: false, cellular: true, offlineChosen: false))
        for i in 1...3 {
            XCTAssertEqual(gate.ready(active: true, cellular: true, offlineChosen: false), i == 3)
        }
    }

    func testPlayUsesGuidedCellularWithoutSetup() {
        typealias Path = MadeiraShortcut.LaunchPath
        XCTAssertEqual(Path.choose(pending: false, eligible: true, enabled: false), .guided)
        XCTAssertEqual(Path.choose(pending: false, eligible: true, enabled: true), .shortcut)
        for enabled in [true, false] {
            XCTAssertEqual(Path.choose(pending: false, eligible: false, enabled: enabled), .ordinary)
            XCTAssertEqual(Path.choose(pending: true, eligible: true, enabled: enabled), .recovery)
        }
    }

    func testMaskedCellularExcludesWiFiAndEthernet() {
        func masked(_ available: Bool, wifi: Bool = false, wired: Bool = false, vpn: Bool = true) -> Bool {
            MadeiraShortcut.mobilePath(satisfied: true, mobile: false, wifi: wifi, wired: wired,
                                        vpn: vpn, cellularAvailable: available)
        }
        XCTAssertTrue(masked(true))
        XCTAssertFalse(masked(false))
        XCTAssertFalse(masked(true, wifi: true))
        XCTAssertFalse(masked(true, wired: true))
        XCTAssertFalse(masked(true, vpn: false))
    }

    func testRecoveryCannotForgetAPendingVPNChange() {
        XCTAssertTrue(MadeiraShortcut.dataRestored(plan: .data, onCellular: true))
        XCTAssertFalse(MadeiraShortcut.dataRestored(plan: .data, onCellular: false))
        for plan: MadeiraShortcut.Restore in [.stopLoop, .dataThenStopLoop, .previous, .disconnect] {
            XCTAssertFalse(MadeiraShortcut.dataRestored(plan: plan, onCellular: true))
        }
    }

    func testLoopbackPortIsNeverUsedForRemotePairing() {
        XCTAssertEqual(MadeiraShortcut.pairingPorts(local: 62078, cached: 62078), [49152])
    }

    func testControlCenterPauseNeedsStableCellularLossAndLiveLoop() {
        typealias State = MadeiraShortcut.PauseState
        var count = 0
        func sample(_ down: Bool = true, defaultCell: Bool = false, wifi: Bool = false,
                    loop: Bool = true, active: Bool = true) -> State {
            State.sample(cellularUnavailable: down, defaultUsesCellular: defaultCell, wifiOrWired: wifi,
                         loop: loop, active: active, count: &count)
        }
        XCTAssertEqual(sample(false), .waitingForData)
        XCTAssertEqual(sample(defaultCell: true), .waitingForData)
        XCTAssertEqual(sample(wifi: true), .otherNetwork)
        XCTAssertEqual(sample(loop: false), .waitingForLoop)
        XCTAssertEqual(sample(), .settling)
        XCTAssertEqual(sample(), .settling)
        XCTAssertEqual(sample(active: false), .settling)
        XCTAssertEqual(count, 0)
        XCTAssertEqual(sample(), .settling)
        XCTAssertEqual(sample(), .settling)
        XCTAssertEqual(sample(), .paused)
        XCTAssertEqual(sample(false), .waitingForData)
        XCTAssertEqual(count, 0)
    }

    func testCellularPairingPortsPreferLocalAndRejectLowOrRepeatedValues() {
        XCTAssertEqual(MadeiraShortcut.pairingPorts(local: 52000, cached: 51234), [52000, 51234, 49152])
        XCTAssertEqual(MadeiraShortcut.pairingPorts(local: 0, cached: 49152), [49152])
        XCTAssertEqual(MadeiraShortcut.pairingPorts(local: 52345, cached: 52345), [52345, 49152])
        XCTAssertEqual(MadeiraShortcut.pairingPorts(local: 80, cached: 22), [49152])
    }

    func testConnectionResetDuringJitPreparation() {
        let raw = #"Socket(Os { code: 54, kind: ConnectionReset, message: "Connection reset by peer" }) (idevice code 1)"#
        XCTAssertEqual(reason(raw), .connectionReset)
        XCTAssertEqual(reason(raw, ran: false), .helperMissing)
        XCTAssertEqual(reason("ECONNRESET"), .connectionReset)
        let status = JitConnection.preparationStatus("not ready", reason: raw)
        XCTAssertEqual(status, JitConnection.resetStatus)
        XCTAssertTrue(JitConnection.connectionFailed(status))
        XCTAssertTrue(JitConnection.advice(routed: true, reason: raw).contains("54"))
        XCTAssertFalse(JitConnection.canLaunch(status: status, age: 0, routed: true))
        XCTAssertEqual(JitConnection.alternatePort(status: status, current: 49152, local: 50001), 50001)
        for port: UInt16 in [0, 80, 50001] {
            XCTAssertEqual(JitConnection.alternatePort(status: status, current: 50001, local: port), 50001)
        }
        XCTAssertNil(JitConnection.alternatePort(status: status, current: 50001, local: 50002, attempt: 1))
        XCTAssertNil(JitConnection.retryDelay(status: status, retries: 0, routed: true))
    }

    func testResetDoesNotOverrideOtherFailuresOrCancellation() {
        for prefix in ["Download failed", "InvalidPairRecord", "Failed to mount", "Developer Mode"] {
            let raw = prefix + " (connection reset by peer)"
            XCTAssertEqual(JitConnection.preparationStatus("not ready", reason: raw), "not ready")
        }
        XCTAssertEqual(JitConnection.preparationStatus("not checked", reason: "ConnectionReset"), "not checked")
        XCTAssertEqual(JitConnection.preparationStatus("not ready", reason: "unrelated code: 54"), "not ready")
        XCTAssertEqual(JitConnection.preparationStatus("unreachable", reason: "timed out"), "unreachable")
    }

    func testPairingEndpointFallback() {
        for status in ["ready", "not ready", "not checked"] {
            XCTAssertNil(JitConnection.alternatePort(status: status, current: 49152, local: 50001))
        }
        for port: UInt16 in [0, 80, 49151, 49152] {
            XCTAssertNil(JitConnection.alternatePort(status: "unreachable", current: 49152, local: port))
        }
        XCTAssertEqual(JitConnection.alternatePort(status: "unreachable", current: 49152, local: 50001), 50001)
        XCTAssertEqual(JitConnection.alternatePort(status: "unreachable", current: 50001, local: 0), 49152)
    }

    func testRouteAloneCannotSkipSetup() {
        for status in ["not checked", "unreachable", "checking", "not ready"] {
            XCTAssertFalse(JitConnection.canLaunch(status: status, age: 0, routed: true))
        }
        XCTAssertFalse(JitConnection.canLaunch(status: "ready", age: nil, routed: true))
        XCTAssertFalse(JitConnection.canLaunch(status: "ready", age: 21, routed: true))
        XCTAssertFalse(JitConnection.canLaunch(status: "ready", age: 1, routed: false))
        XCTAssertTrue(JitConnection.canLaunch(status: "ready", age: 4, routed: true))
    }

    func testRetryOnlyTemporaryEndpointFailures() {
        let delays = (0...5).compactMap { JitConnection.retryDelay(status: "unreachable", retries: $0, routed: true) }
        XCTAssertEqual(delays, [1, 2])
        XCTAssertNil(JitConnection.retryDelay(status: "unreachable", retries: 0, routed: false))
        XCTAssertNil(JitConnection.retryDelay(status: "not ready", retries: 0, routed: true))
        XCTAssertNil(JitConnection.retryDelay(status: "not checked", retries: 0, routed: true))
    }

    func testUnreachableAdviceDistinguishesRouteAndPermission() {
        XCTAssertTrue(JitConnection.advice(routed: false, reason: nil).contains("Connect LocalDevVPN"))
        XCTAssertTrue(JitConnection.advice(routed: true, reason: "Permission denied").contains("Local Network"))
        let timeout = JitConnection.advice(routed: true, reason: "Timed out connecting to 10.7.0.1:49152.")
        XCTAssertTrue(timeout.contains("timed out"))
        XCTAssertFalse(timeout.contains("not connected"))
        XCTAssertTrue(JitConnection.advice(routed: true, reason: "Connection refused").contains("refused"))
    }

    private func reason(_ raw: String?, ran: Bool = true) -> JitFailureReason {
        JitFailureReason(raw: raw, helperDidNotRun: !ran)
    }

    func testHelperThatNeverRanIsMissingWhateverTheText() {
        XCTAssertEqual(reason("the JIT helper extension is not in the app bundle", ran: false), .helperMissing)
        XCTAssertEqual(reason("the JIT helper did not connect within 5 s", ran: false), .helperMissing)
        XCTAssertEqual(reason(nil, ran: false), .helperMissing)
        XCTAssertEqual(JitFailureReason.helperMissing.message,
                       "The JIT helper is missing: reinstall Playport and keep its app extensions.")
    }

    func testLockdownPairingErrorsAreARejectedPairingFile() {
        for raw in ["Lockdown error: InvalidHostID", "PairingDialogResponsePending", "InvalidPairRecord",
                    "failed to read pairing file"] {
            XCTAssertEqual(reason(raw), .pairingRejected, raw)
        }
        XCTAssertEqual(JitFailureReason.pairingRejected.message, "This pairing file is not accepted: make a new one.")
    }

    func testDownloadFailure() {
        let r = reason("Failed to download Developer Disk Image: The Internet connection appears to be offline.")
        XCTAssertEqual(r, .downloadFailed)
        XCTAssertEqual(r.message, "Could not download the disk image: check the connection.")
    }

    func testDeveloperModeAndMountFailures() {
        XCTAssertEqual(reason("Developer Mode is not enabled"), .developerMode)
        XCTAssertEqual(reason("failed to mount personalized developer disk image"), .mountFailed)
        XCTAssertTrue(JitFailureReason.mountFailed.message.contains("download the disk image again"))
        XCTAssertEqual(JitFailureReason.developerMode.message, "Turn on Developer Mode.")
    }

    func testAnythingElseIsGenericWithTheShortRawReason() {
        XCTAssertEqual(reason("failed to connect to lockdownd"), .other("failed to connect to lockdownd"))
        XCTAssertEqual(reason("failed to connect to lockdownd").message,
                       "Game debugging could not be prepared (failed to connect to lockdownd).")
        XCTAssertEqual(reason(nil).message, "Game debugging could not be prepared.")
        XCTAssertEqual(reason("a\nsecond line"), .other("a"))
        guard case .other(let long) = reason(String(repeating: "x", count: 300)) else { return XCTFail() }
        XCTAssertEqual(long.count, 101)
    }

    func testLogNamesAreDistinct() {
        let all: [JitFailureReason] = [.helperMissing, .pairingRejected, .connectionReset, .downloadFailed, .developerMode, .mountFailed, .other("")]
        XCTAssertEqual(Set(all.map(\.logName)).count, all.count)
    }
}

extension JitFailureReasonTests {
    @MainActor
    func testVPNOpensPreferredOrInstalledCompanion() async {
        for first in [VPNCompanion.localDevVPN, .duoLoop] {
            let other: VPNCompanion = first == .duoLoop ? .localDevVPN : .duoLoop
            let enable = "\(first.rawValue)://enable?scheme=playport"
            for success in 1...3 {
                var attempts: [String] = []
                let result = await first.open(stopping: false) { url in
                    attempts.append(url.absoluteString)
                    return attempts.count == success
                }
                XCTAssertEqual(result, success == 1 ? first : success == 2 ? other : nil)
                XCTAssertEqual(attempts, success == 1 ? [enable] : [enable, "\(other.rawValue)://enable?scheme=playport"])
            }
            var stops: [String] = []
            let stopped = await first.open(stopping: true) { url in
                stops.append(url.absoluteString)
                return false
            }
            XCTAssertNil(stopped)
            XCTAssertEqual(stops, ["\(first.rawValue)://disable?scheme=playport"])
        }
    }
}

extension JitFailureReasonTests {
    @MainActor
    func testMadeiraDirectRequestsNeverUseOtherVPN() async {
        for stop in [true, false] {
            for accepted in [true, false] {
                var attempts: [String] = []
                let opened = await VPNCompanion.duoLoop.open(stopping: stop, allowFallback: false) { url in
                    attempts.append(url.absoluteString)
                    return accepted
                }
                XCTAssertEqual(opened, accepted ? .duoLoop : nil)
                let command = stop ? "disable" : "enable"
                XCTAssertEqual(attempts, ["duoloop://\(command)?scheme=playport"])
            }
        }
    }

    func testMadeiraUsesExistingRouteAndAvoidsOtherVPN() {
        typealias Start = MadeiraShortcut.LoopStart
        for bits in 0..<8 {
            let start = Start.plan(loopRoute: bits & 1 != 0, tunnel: bits & 2 != 0, other: bits & 4 != 0)
            XCTAssertEqual(start, bits == 0 ? .connect : bits & 1 != 0 ? .keep : .blocked)
        }
    }

    func testMadeiraOnlyStopsTheLoopItStarted() throws {
        typealias Restore = MadeiraShortcut.Restore
        XCTAssertEqual(Restore.beforeStart(manageLoop: false, openedHere: true), .disconnect)
        XCTAssertEqual(Restore.beforeStart(manageLoop: false, openedHere: false), .data)
        let keep = Restore.beforeStart(manageLoop: true, openedHere: false)
        XCTAssertEqual(keep.shortcutInput, "done cellular")
        XCTAssertNil(keep.afterData)
        let plan = Restore.beforeStart(manageLoop: true, openedHere: true)
        let recovered = try XCTUnwrap(Restore(rawValue: plan.rawValue))
        XCTAssertEqual(recovered.shortcutInput, "done cellular")
        XCTAssertNotNil(MadeiraShortcut.Request().url(input: try XCTUnwrap(recovered.shortcutInput)))
        let remaining = try XCTUnwrap(recovered.afterData)
        XCTAssertEqual(Restore(rawValue: remaining.rawValue), .stopLoop)
        XCTAssertNil(remaining.shortcutInput)
        XCTAssertNil(remaining.afterData)
        for marker in [plan, remaining] {
            XCTAssertNil(MadeiraShortcut.Request().url(input: marker.rawValue))
        }
    }

    func testMadeiraGuideRequiresDuoLoopEditsOnlyForLoop() throws {
        for loop in [false, true] {
            for edited in [false, true] {
                XCTAssertEqual(MadeiraShortcut.step(added: false, loop: loop, edited: edited), .install)
                XCTAssertEqual(MadeiraShortcut.step(added: true, loop: loop, edited: edited),
                               loop && !edited ? .editLoop : .test)
            }
        }
        let editor = try XCTUnwrap(MadeiraShortcut.editor)
        XCTAssertEqual(editor.absoluteString, "shortcuts://open-shortcut?name=Madeira%20JIT")
        XCTAssertNil(MadeiraShortcut.Request().parse(editor))
    }

    func testMadeiraBackAndProgressFollowSelectedVPN() {
        typealias Step = MadeiraShortcut.Step
        for loop in [true, false] {
            var page: Step? = .test
            let pages: [Step] = loop ? [.test, .editLoop, .install] : [.test, .install]
            for (index, expected) in pages.enumerated() {
                XCTAssertEqual(page, expected)
                XCTAssertEqual(page?.number(loop: loop), pages.count - index)
                page = page?.previous(loop: loop)
            }
            XCTAssertNil(page)
        }
    }

    func testMadeiraHintsMatchConnectionAndPairing() {
        typealias State = MadeiraShortcut.TestState
        for bits in 0..<16 {
            let state = State.current(paired: bits & 1 != 0, checking: bits & 2 != 0,
                                      wifi: bits & 4 != 0, cellular: bits & 8 != 0)
            XCTAssertEqual(state == .ready, bits == 9)
        }
        XCTAssertEqual(State.current(paired: true, checking: false, wifi: true, cellular: false), .disconnectWiFi)
        XCTAssertEqual(State.current(paired: true, checking: false, wifi: false, cellular: false), .turnOnData)
    }

    func testMadeiraOnlySuggestsTheSoleAvailableAlternative() {
        for loop in [true, false] {
            XCTAssertFalse(MadeiraShortcut.suggestSwitch(loop: loop, hasLoop: true, hasLocal: true))
            XCTAssertFalse(MadeiraShortcut.suggestSwitch(loop: loop, hasLoop: false, hasLocal: false))
            XCTAssertFalse(MadeiraShortcut.suggestSwitch(loop: loop, hasLoop: loop, hasLocal: !loop))
            XCTAssertTrue(MadeiraShortcut.suggestSwitch(loop: loop, hasLoop: !loop, hasLocal: loop))
        }
    }

    func testMadeiraSetupNeverEnablesAfterPartialSuccess() {
        for bits in 0..<16 {
            XCTAssertEqual(MadeiraShortcut.canEnable(ready: bits & 1 != 0,
                restoreAcknowledged: bits & 2 != 0, cellularReturned: bits & 4 != 0,
                sameProvider: bits & 8 != 0), bits == 15)
        }
    }

    func testMadeiraRunsOnlyForOptedInCellularBuiltIn() {
        for bits in 0..<64 {
            let run = MadeiraShortcut.shouldRun(enabled: bits & 1 != 0, builtIn: bits & 2 != 0,
                satisfied: bits & 4 != 0, cellular: bits & 8 != 0, wifi: bits & 16 != 0, wired: bits & 32 != 0)
            XCTAssertEqual(run, bits == 15)
        }
    }

    func testMadeiraCallbackRoundTripAndStaleReplies() throws {
        let call = MadeiraShortcut.Request()
        let url = try XCTUnwrap(call.url(input: MadeiraShortcut.start))
        XCTAssertEqual(url.scheme, "shortcuts")
        XCTAssertEqual(url.host, "x-callback-url")
        XCTAssertEqual(url.path, "/run-shortcut")
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func field(_ name: String) throws -> String {
            try XCTUnwrap(items.first { $0.name == name }?.value)
        }
        XCTAssertEqual(try field("name"), "Madeira JIT")
        XCTAssertEqual(try field("input"), "text")
        XCTAssertEqual(try field("text"), "start cellular")
        let success = try field("x-success")
        let response = try XCTUnwrap(URL(string: success + "?result=Duo%20Loop"))
        XCTAssertEqual(call.parse(response), .success("Duo Loop"))
        XCTAssertEqual(call.parse(try XCTUnwrap(URL(string: success))), .success(""))
        XCTAssertNil(MadeiraShortcut.Request().parse(response))
        XCTAssertNil(call.parse(try XCTUnwrap(URL(string: success.replacingOccurrences(of: "playport:", with: "other:")))))
        XCTAssertNil(call.parse(try XCTUnwrap(URL(string: "playport://jit-network/success"))))
        XCTAssertNil(call.parse(try XCTUnwrap(URL(string: "playport://"))))
        XCTAssertNil(call.url(input: "start cellular&name=other"))
        XCTAssertEqual(call.parse(try XCTUnwrap(URL(string: field("x-cancel")))), .cancelled)
        XCTAssertEqual(call.parse(try XCTUnwrap(URL(string: field("x-error") + "?errorMessage=test"))), .failed)
    }

    func testMadeiraRestoresNetworkWithoutStoringNames() throws {
        typealias Restore = MadeiraShortcut.Restore
        XCTAssertEqual(Restore.plan(connectedByApp: true, previous: "Duo Loop", companion: "Duo Loop"), .disconnect)
        XCTAssertEqual(Restore.plan(connectedByApp: false, previous: "Duo Loop\n", companion: "Duo Loop"), .data)
        XCTAssertEqual(Restore.plan(connectedByApp: false, previous: "LocalDevVPN", companion: "LocalDevVPN"), .data)
        XCTAssertEqual(Restore.plan(connectedByApp: false, previous: "", companion: "Duo Loop"), .disconnect)
        XCTAssertEqual(Restore.plan(connectedByApp: false, previous: "Other", companion: "Duo Loop"), .previous)
        for value in ["done cellular", "done cellular vpn-off", "done cellular vpn-restore"] {
            let recovered = try XCTUnwrap(Restore(rawValue: value))
            let url = try XCTUnwrap(MadeiraShortcut.Request().url(input: recovered.rawValue))
            let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            XCTAssertEqual(items.first { $0.name == "text" }?.value, value)
        }
        XCTAssertNil(Restore(rawValue: "bad"))
    }
}
