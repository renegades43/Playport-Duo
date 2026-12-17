// Based on renegades43/LocalDevVPN, jkcoxson/LocalDevVPN and SideStore Team's StosVPN.
// The original notices and license are bundled in DuoLoopLicense.txt.
import SwiftUI
import NetworkExtension

@main
struct DuoLoop: App {
    @State private var handoff: Task<Void, Never>?

    var body: some Scene {
        WindowGroup {
            ContentView().onOpenURL { url in
                guard url.scheme == "duoloop", let command = url.host,
                      ["enable", "disable"].contains(command), url.query == "scheme=playport" else { return }
                handoff?.cancel()
                handoff = Task { @MainActor in
                    let manager = TunnelManager.shared
                    // On cold launches the VPN manager may still be loading.
                    for _ in 0..<60 {
                        if manager.waitingOnSettings { break }
                        try? await Task.sleep(nanoseconds: 100_000_000)
                        if Task.isCancelled { return }
                    }
                    guard manager.waitingOnSettings, !Task.isCancelled else { return }
                    let enable = command == "enable"
                    if enable { manager.startVPN() }
                    else if manager.vpnManager?.connection.status != .disconnected { manager.stopVPN() }
                    for _ in 0..<150 {
                        try? await Task.sleep(nanoseconds: 100_000_000)
                        if Task.isCancelled { return }
                        let status = manager.vpnManager?.connection.status ?? .disconnected
                        if status == (enable ? .connected : .disconnected) || manager.tunnelStatus == .error {
                            break
                        }
                    }
                    if !Task.isCancelled, UIApplication.shared.applicationState == .active,
                       let callback = URL(string: "playport://") {
                        _ = await UIApplication.shared.open(callback, options: [:])
                    }
                }
            }
        }
    }
}

struct TunnelCheck: View {
    @ObservedObject private var manager = TunnelManager.shared
    @State private var result = ""
    @State private var request: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Playport connection", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.headline)
            if manager.tunnelStatus == .connected {
                Button(request == nil ? "Test tunnel" : "Checking…") { check() }
                    .buttonStyle(.borderedProminent).disabled(request != nil)
                if !result.isEmpty { Text(result).fixedSize(horizontal: false, vertical: true) }
            } else if manager.tunnelStatus == .error || (manager.waitingOnSettings && !manager.hasLocalDeviceSupport) {
                Text("Check VPN configuration approval and the signing profiles for Duo Loop and TunnelProv.")
            } else {
                Text("Connect first, then test the tunnel and check JIT in Playport.")
            }
            Text("Based on jkcoxson/LocalDevVPN and StosVPN by the SideStore Team. Independent Duo edition.")
                .font(.footnote).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding()
        .background(Color(.secondarySystemGroupedBackground)).cornerRadius(16)
        .onChange(of: manager.tunnelStatus) { _ in request = nil; result = "" }
    }

    private func check() {
        guard let session = manager.vpnManager?.connection as? NETunnelProviderSession,
              session.status == .connected else { result = "Reconnect Duo Loop and try again."; return }
        let id = UUID()
        request = id
        result = ""
        do {
            try session.sendProviderMessage(Data("duo-check".utf8)) { reply in
                DispatchQueue.main.async {
                    guard request == id else { return }
                    request = nil
                    guard let reply, let addresses = String(data: reply, encoding: .utf8) else {
                        result = "The tunnel extension did not answer. Reconnect Duo Loop."
                        return
                    }
                    if addresses == "10.7.1.1/32 → 10.7.0.1/32" {
                        result = "Extension responding. \(addresses). In Playport, open Settings → Setup check → Check JIT."
                    } else {
                        result = "Active addresses differ from Playport defaults. Set Tunnel IP to 10.7.1.1/32 and Device IP to 10.7.0.1/32, then reconnect."
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                guard request == id else { return }
                request = nil
                result = "No response from TunnelProv. Reconnect and check extension signing."
            }
        } catch {
            request = nil
            result = error.localizedDescription
        }
    }
}
