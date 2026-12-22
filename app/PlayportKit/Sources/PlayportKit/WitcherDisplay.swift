// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The classic DX11 executable can request its saved PC resolution even
/// when Wine offers only one monitor mode. See docs/evidence/2026-09-25-witcher3-setup.md.
public struct WitcherDisplay: Sendable {
    public static let titleID = "app-292030"
    public static let defaults = CompatDefaults.Entry(
        settings: LaunchSettings(screen: "540", aspect: "16:9", frameLimit: 30),
        controls: nil,
        reason: "The Witcher 3 uses 540p widescreen at up to 30 fps. Fit keeps the picture steady between gameplay and videos.")

    public static func applies(appID: UInt32?, exe: String) -> Bool {
        guard appID == 292030 else { return false }
        let path = exe.lowercased().replacingOccurrences(of: "\\", with: "/")
        return path == "bin/x64/witcher3.exe" || path.hasSuffix("/bin/x64/witcher3.exe")
    }

    private let file: URL
    private let backup: URL

    public init(documents: URL, state: URL) {
        file = documents.appendingPathComponent("The Witcher 3/user.settings")
        backup = state.appendingPathComponent("witcher3-display-original")
    }

    public var pending: Bool { FileManager.default.fileExists(atPath: backup.path) }
    private enum Failure: Error { case unsafeFile, invalidText, pendingRecovery }

    private func read(_ url: URL) throws -> Data {
        // A URL keeps the file kind and size it read before the play.
        var url = url
        url.removeAllCachedResourceValues()
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              try url.deletingLastPathComponent().resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
        else { throw Failure.unsafeFile }
        guard let size = info.fileSize, size > 0, size <= 512 * 1024 else { throw Failure.invalidText }
        let data = try Data(contentsOf: url)
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil else { throw Failure.invalidText }
        return data
    }

    // Only manage the viewport. Preserve unrelated options, bindings and the
    // game's own changes outside these three keys, even after an interrupted run.
    private static let mobile = ["Resolution=\"-1x-1\"", "FullScreenMode=1", "VSync=false"]
    private struct FileText {
        let bom: String
        let newline: String
        var lines: [String]
        var section: Int?
        var indexes: [Int] = []

        init(_ data: Data) throws {
            var s = String(decoding: data, as: UTF8.self)
            bom = s.hasPrefix("\u{feff}") ? "\u{feff}" : ""
            if !bom.isEmpty { s.removeFirst() }
            newline = s.contains("\r\n") ? "\r\n" : "\n"
            lines = s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            var viewport = false
            var known = false
            for (i,line) in lines.enumerated() {
                let text = line.trimmingCharacters(in: .whitespaces).lowercased()
                if text.hasPrefix("[") && text.hasSuffix("]") {
                    known = true
                    viewport = text == "[viewport]"
                    if viewport {
                        guard section == nil else { throw Failure.invalidText }
                        section = i
                    }
                } else if viewport, let eq = text.firstIndex(of: "=") {
                    let key = text[..<eq].trimmingCharacters(in: .whitespaces)
                    if ["resolution", "fullscreenmode", "vsync"].contains(key) { indexes.append(i) }
                }
            }
            guard known else { throw Failure.invalidText }
        }

        var saved: [String] { indexes.map { lines[$0] } }

        func replacing(with values: [String]) -> Data {
            var out = lines
            for i in indexes.reversed() { out.remove(at: i) }
            if let section {
                out.insert(contentsOf: values, at: section + 1)
            } else if !values.isEmpty {
                out.insert(contentsOf: ["[Viewport]"] + values, at: 0)
            }
            return Data((bom + out.joined(separator: newline)).utf8)
        }
    }

    /// Called only while Steam sync is idle. The journal lives outside the
    /// Steam Cloud roots. A first run with no settings uses the virtual screen.
    @discardableResult public func begin() throws -> Bool {
        guard !pending else { throw Failure.pendingRecovery }
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        let original = try read(file)
        let changed = try FileText(original).replacing(with: Self.mobile)
        guard changed != original else { return false }
        try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try original.write(to: backup, options: .atomic)
        try changed.write(to: file, options: .atomic)
        return true
    }

    /// At normal exit, or on the next start before any Steam synchronization.
    public func restore() throws {
        guard pending else { return }
        let original = try read(backup)
        let prior = try FileText(original)
        do {
            let current = try read(file)
            if current != original {
                let result = current == prior.replacing(with: Self.mobile)
                    ? original : try FileText(current).replacing(with: prior.saved)
                if result != current { try result.write(to: file, options: .atomic) }
            }
        } catch Failure.invalidText {
            // The game left a damaged file: the saved copy is the only good one.
            try original.write(to: file, options: .atomic)
        } catch CocoaError.fileReadNoSuchFile {
            // The game or a sync removed it. Put the original back so recovery can finish.
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try original.write(to: file, options: .atomic)
        }
        try FileManager.default.removeItem(at: backup)
    }
}
