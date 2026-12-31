import Foundation

/// How long a stretch of television is, from the clock that's sent along with it (MPEG-TS). Recordings from catch-up come without anybody
/// saying how large they are; but how much time is in what has come is known, and that says how much is still to come.
enum TsClock {
    private static let packet = 188
    /// The clock begins anew after a little more than a day.
    static let round = Double(1 << 33) / 90_000

    /// Where the packets begin.
    private static func start(_ d: UnsafeRawBufferPointer) -> Int? {
        guard d.count >= packet * 3 else { return nil }
        return (0..<packet).first { d[$0] == 0x47 && d[$0 + packet] == 0x47 && d[$0 + packet * 2] == 0x47 }
    }
    /// The clock in the packet at `i`, if there's one in it, and which programme's it is.
    private static func clock(_ d: UnsafeRawBufferPointer, _ i: Int) -> (at: Double, pid: Int)? {
        guard d[i] == 0x47, d[i + 3] & 0x20 != 0, d[i + 4] >= 7, d[i + 5] & 0x10 != 0 else { return nil }
        let base = Int(d[i + 6]) << 25 | Int(d[i + 7]) << 17 | Int(d[i + 8]) << 9 | Int(d[i + 9]) << 1 | Int(d[i + 10]) >> 7
        return (Double(base) / 90_000, Int(d[i + 1] & 0x1F) << 8 | Int(d[i + 2]))
    }

    /// The first clock in there, in seconds.
    static func first(_ data: Data) -> (at: Double, pid: Int)? {
        data.withUnsafeBytes { d in
            guard var i = start(d) else { return nil }
            while i + packet <= d.count { if let c = clock(d, i) { return c }; i += packet }
            return nil
        }
    }
    /// And the last one of the same programme.
    static func last(_ data: Data, pid: Int) -> Double? {
        data.withUnsafeBytes { d in
            guard let from = start(d) else { return nil }
            var i = from + (d.count - from) / packet * packet - packet
            while i >= from { if let c = clock(d, i), c.pid == pid { return c.at }; i -= packet }
            return nil
        }
    }

    /// How many seconds are in a file of which so many bytes have come in. Only a little of it is read, at its beginning and at its end.
    static func seconds(_ file: URL, bytes: Int64) -> Double? {
        guard bytes > 400_000, let h = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? h.close() }
        let some = 1_500_000
        guard let head = try? h.read(upToCount: Int(min(Int64(some), bytes))), let a = first(head) else { return nil }
        let from = max(0, bytes - Int64(some))
        guard (try? h.seek(toOffset: UInt64(from))) != nil, let tail = try? h.read(upToCount: Int(bytes - from)), let b = last(tail, pid: a.pid) else { return nil }
        let s = b >= a.at ? b - a.at : b - a.at + round
        // (A clock that was set anew in between says nothing.)
        return s > 0 && s < 12 * 3600 ? s : nil
    }

    /// How large all of it will be, if the rest is like what has come: `length` in seconds.
    static func whole(bytes: Int64, seconds: Double, length: Double) -> Int64? {
        guard seconds > 2, length > 0, bytes > 0 else { return nil }
        return Int64(Double(bytes) * max(1, length / seconds))
    }
}
