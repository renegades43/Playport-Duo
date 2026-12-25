// SPDX-License-Identifier: GPL-3.0-or-later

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

    /// Sean's recordings: 0.93 and over in the base, 0.33 and under elsewhere.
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
                for y in (r * h / rows)..<((r + 1) * h / rows) {
                    for x in (c * w / columns)..<((c + 1) * w / columns) {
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

/// Whether the scene is on, from one reading after another. nil, with every control shown, until it was seen
/// once: a picture the mark does not know must not take a button away. Then on at once, and off at the second
/// miss, so a torn or half drawn frame hides nothing.
public struct SceneWatch: Equatable, Sendable {
    public private(set) var on: Bool?
    private var misses = 0
    public init() {}

    /// nil: the frame could not be judged.
    public mutating func observe(_ seen: Bool?) {
        misses = seen == false ? misses + 1 : 0
        if seen != false || (on != nil && misses > 1) { on = seen }
    }
}
