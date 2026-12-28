// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Part of a game's picture that is there in one of its scenes and in no other (BALL x PIT's column of base
/// buttons), so a layout can show some of its controls in that scene alone. Playport reads the frame on screen
/// a few times a second (S1Probe's SceneReader) and compares its brightness here, cell by cell.
///
/// The part starts at the picture's top left corner. Its size is in the picture's heights, as a game scales its
/// buttons by it; a picture of another shape than `aspect` may lay them out elsewhere and is not judged.
public struct SceneMark: Codable, Equatable, Sendable {
    public var aspect: Double
    public var width: Double, height: Double
    public var columns: Int
    /// Each cell's brightness, two hex digits, row by row.
    public var cells: String

    public init(aspect: Double, width: Double, height: Double, columns: Int, cells: String) {
        self.aspect = aspect; self.width = width; self.height = height; self.columns = columns; self.cells = cells
    }

    /// Kosch's recordings: 0.93 and over in the base, 0.33 and under elsewhere.
    static let match = 0.75

    var values: [Double]? {
        let digits = cells.compactMap(\.hexDigitValue)
        guard digits.count == cells.count, digits.count % 2 == 0 else { return nil }
        return stride(from: 0, to: digits.count, by: 2).map { Double(digits[$0] * 16 + digits[$0 + 1]) }
    }

    public var usable: Bool {
        guard aspect > 0, width > 0, height > 0, height <= 1, width <= aspect, columns > 0, let v = values else { return false }
        return v.count >= 16 && v.count % columns == 0 && Set(v).count > 1
    }

    public func judges(width w: Int, height h: Int) -> Bool {
        h > 0 && abs(Double(w) / Double(h) / aspect - 1) < 0.05
    }

    /// The pixels to read of a frame `h` high.
    public func pixels(height h: Int) -> (width: Int, height: Int) {
        (max(1, Int(width * Double(h))), max(1, Int(height * Double(h))))
    }

    /// Whether those pixels (four bytes each, alpha last) show it. Correlation, so a dimmed picture still does.
    public func matches(_ bytes: UnsafeRawBufferPointer, width w: Int, height h: Int, rowBytes: Int) -> Bool {
        guard let want = values, columns > 0, w >= columns, bytes.count >= (h - 1) * rowBytes + w * 4 else { return false }
        let rows = want.count / columns
        guard rows > 0, h >= rows else { return false }
        var seen: [Double] = []
        for r in 0..<rows {
            for c in 0..<columns {
                var sum = 0, n = 0
                // About 16 by 16 of a cell's pixels are plenty.
                for y in stride(from: r * h / rows, to: (r + 1) * h / rows, by: max(1, h / rows / 16)) {
                    for x in stride(from: c * w / columns, to: (c + 1) * w / columns, by: max(1, w / columns / 16)) {
                        let i = y * rowBytes + x * 4
                        sum += Int(bytes[i]) + 2 * Int(bytes[i + 1]) + Int(bytes[i + 2])
                        n += 4
                    }
                }
                seen.append(Double(sum) / Double(n))
            }
        }
        return Self.correlation(seen, want) >= Self.match
    }

    static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let ma = a.reduce(0, +) / Double(a.count), mb = b.reduce(0, +) / Double(b.count)
        var ab = 0.0, aa = 0.0, bb = 0.0
        for (x, y) in zip(a, b) { ab += (x - ma) * (y - mb); aa += (x - ma) * (x - ma); bb += (y - mb) * (y - mb) }
        return aa > 0 && bb > 0 ? ab / (aa * bb).squareRoot() : 0
    }
}

/// BALL x PIT's crosshair, which its fights alone draw, where the pointer is: a pale ring with a darker inside and outside.
public enum CrosshairMark {
    /// Its radius in picture heights, from the owner's recording.
    static let radius = 22.0 / 720
    /// How far from the pointer its middle may be drawn, in picture heights.
    static let slack = 6.0 / 720
    /// The part of the ring that must be paler. The recording: 0.93 and over with it, 0.66 and under without (but for Playport's own round buttons, which the frame lacks).
    static let match = 0.85
    static let paler = 20

    /// The square of a frame's pixels to read around a pointer (0...1); nil when it is not whole.
    public static func part(x: Double, y: Double, width w: Int, height h: Int) -> (x: Int, y: Int, side: Int)? {
        let half = Int((Double(h) * (radius * 1.5 + slack)).rounded(.up)) + 1
        let px = Int(x * Double(w)) - half, py = Int(y * Double(h)) - half
        guard px >= 0, py >= 0, px + 2 * half < w, py + 2 * half < h else { return nil }
        return (px, py, 2 * half + 1)
    }

    /// Whether the square (four bytes a pixel, alpha last) of a frame `h` high has the ring.
    public static func matches(_ bytes: UnsafeRawBufferPointer, side: Int, height h: Int, rowBytes: Int) -> Bool {
        guard side > 0, bytes.count >= (side - 1) * rowBytes + side * 4 else { return false }
        func light(_ x: Int, _ y: Int) -> Int {
            guard x >= 0, y >= 0, x < side, y < side else { return 0 }
            let i = y * rowBytes + x * 4
            return (Int(bytes[i]) + 2 * Int(bytes[i + 1]) + Int(bytes[i + 2])) / 4
        }
        let scale = Double(h) / 720, turns = 32
        for r in [21.0, 22, 23] {
            let spots = (0..<turns).map { n in
                let a = (Double(n) + 0.5) / Double(turns) * 2 * Double.pi
                return [1, 0.6, 1.4].map { k in
                    (Int((r * k * scale * cos(a)).rounded()), Int((r * k * scale * sin(a)).rounded()))
                }
            }
            let reach = Int((slack * Double(h)).rounded(.up)), mid = side / 2
            for cy in (mid - reach)...(mid + reach) {
                for cx in (mid - reach)...(mid + reach) {
                    let hits = spots.count { s in
                        let ring = light(cx + s[0].0, cy + s[0].1) - paler
                        return ring > light(cx + s[1].0, cy + s[1].1) && ring > light(cx + s[2].0, cy + s[2].1)
                    }
                    if Double(hits) >= match * Double(turns) { return true }
                }
            }
        }
        return false
    }
}

/// Whether the scene is on, from one reading after another. nil, with every control shown, until it was seen
/// once: a picture the mark does not know must not take a button away. Then on at once, and off at the second
/// miss, so a torn or half drawn frame hides nothing. A few frames that cannot be read change nothing.
public struct SceneWatch: Equatable, Sendable {
    public private(set) var on: Bool?
    private var misses = 0, unread = 0
    public init() {}

    /// nil: the frame could not be judged.
    public mutating func observe(_ seen: Bool?) {
        guard let seen else {
            unread += 1
            if unread > 4 { on = nil }   // another shape of screen, not one bad frame
            return
        }
        unread = 0
        misses = seen ? 0 : misses + 1
        if seen || (on != nil && misses > 1) { on = seen }
    }
}
