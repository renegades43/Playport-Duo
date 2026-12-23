// SPDX-License-Identifier: GPL-3.0-or-later
/// The game's frame times since the last line, for the log a problem report carries: how
/// steady a play was, which a release build's log did not say. Times are when a frame
/// reached the screen, in monotonic seconds.
public struct FrameSummary: Sendable {
    /// Frames by whole milliseconds on screen; the last bucket holds every longer one.
    private var buckets = [Int](repeating: 0, count: 1001)
    private var last: Double?
    private var seconds = 0.0
    private var longest = 0.0

    public init() {}

    public mutating func presented(at t: Double) {
        defer { last = t }
        guard let last, t > last else { return }
        let s = t - last
        buckets[min(Int(s * 1000), buckets.count - 1)] += 1
        seconds += s
        longest = max(longest, s)
    }

    /// The time to the next frame is not the game's: it was paused or in the background.
    public mutating func skipGap() { last = nil }

    /// The figures since the last call, nil without a timed frame; counting starts over.
    public mutating func take() -> String? {
        let frames = buckets.reduce(0, +)
        guard frames > 0 else { return nil }
        // The frame time 99 % of the frames stayed under.
        var left = frames / 100
        var p99 = buckets.count - 1
        while p99 > 0, buckets[p99] <= left {
            left -= buckets[p99]
            p99 -= 1
        }
        func over(_ ms: Int) -> Int { buckets[ms...].reduce(0, +) }
        let line = "\(frames) in \(Int(seconds.rounded())) s, avg \((Double(frames) / seconds * 10).rounded() / 10) FPS, "
            + "99% under \(p99 + 1) ms, longest \(Int((longest * 1000).rounded())) ms, "
            + "\(over(50)) over 50 ms, \(over(100)) over 100 ms"
        let shown = last
        self = FrameSummary()
        last = shown
        return line
    }
}
