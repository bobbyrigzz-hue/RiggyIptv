import Foundation

/// Makes loud and quiet channels equally loud.
///
/// It measures how loud the sound has been lately, the way broadcasters do (ITU-R BS.1770, in which a hum counts for less than
/// a voice), and turns it up or down so slowly that nobody hears it happen: down within a second or two when something much
/// louder begins, up over several. Pauses don't count, or each would be followed by a shout. The TV app does the same.
///
/// Give it a few thousandths of a second at a time, as pairs of left and right, 48,000 a second; it answers with the factor that
/// these are to be played with.
struct Evener {
    /// How loud everything is to be, and by how much it's turned up or down at most.
    static let target = -20.0, most = 10.0, least = -15.0
    private static let silence = -55.0, pause = 11.0
    private static let block = 4_800

    /// For each side: the four values that its two filters remember.
    private var z = [Double](repeating: 0, count: 8)
    private var sum = 0.0, filled = 0
    /// The average, and how many tenths of a second are in it.
    private var energy = 0.0, heard = 0
    /// What was taken for a pause: how much of it one after the other, and how loud that was.
    private var skipped = 0, quiet = 0.0
    private var db = 0.0

    /// The two filters of the standard.
    private static let filters: (b: (Double, Double, Double), a: (Double, Double), c: (Double, Double)) = {
        var k = tan(Double.pi * 1681.974450955533 / 48_000), q = 0.7071752369554196
        let vh = pow(10, 3.999843853973347 / 20), vb = pow(vh, 0.4996667741545416), n = 1 + k / q + k * k
        let b = ((vh + vb * k / q + k * k) / n, 2 * (k * k - vh) / n, (vh - vb * k / q + k * k) / n)
        let a = (2 * (k * k - 1) / n, (1 - k / q + k * k) / n)
        k = tan(Double.pi * 38.13547087602444 / 48_000); q = 0.5003270373238773
        let m = 1 + k / q + k * k
        return (b, a, (2 * (k * k - 1) / m, (1 - k / q + k * k) / m))
    }()

    /// `remembered`: what this channel was played with when it was on before. It then goes on as if it had listened all the time.
    init(remembered: Float? = nil) {
        guard let r = remembered, r > 0, r.isFinite else { return }
        db = min(Self.most, max(Self.least, 20 * log10(Double(r))))
        energy = Self.power(Self.target - db); heard = 20
    }

    /// What the sound is played with now.
    var factor: Float { Float(pow(10, db / 20)) }
    /// Whether it has heard enough to be worth remembering.
    var knows: Bool { heard >= 20 }
    /// How loud it has been, in LUFS.
    var loudness: Double { heard == 0 ? -70 : Self.level(energy) }

    mutating func listen(_ s: UnsafePointer<Float>, frames: Int) -> Float {
        let (b, a, c) = Self.filters
        for side in 0..<2 {
            let o = side * 4
            var z0 = z[o], z1 = z[o + 1], z2 = z[o + 2], z3 = z[o + 3], e = 0.0
            for f in 0..<frames {
                let x = Double(s[2 * f + side])
                let y = b.0 * x + z0
                z0 = b.1 * x - a.0 * y + z1
                z1 = b.2 * x - a.1 * y
                let v = y + z2
                z2 = -2 * y - c.0 * v + z3
                z3 = y - c.1 * v
                e += v * v
            }
            z[o] = Self.tidy(z0); z[o + 1] = Self.tidy(z1); z[o + 2] = Self.tidy(z2); z[o + 3] = Self.tidy(z3)
            sum += e
        }
        filled += frames
        if filled >= Self.block { count(sum / Double(filled)); sum = 0; filled = 0 }
        move(Double(frames) / 48_000)
        return factor
    }

    /// A tenth of a second more.
    private mutating func count(_ e: Double) {
        let l = Self.level(e)
        guard l >= Self.silence else { return }
        // Much quieter than before is a pause. When it stays like that for five seconds, it's how loud things are now.
        if heard >= 4, l < Self.level(energy) - Self.pause {
            skipped += 1
            quiet += (e - quiet) / Double(skipped)
            if skipped >= 50 { energy = quiet; heard = 12; skipped = 0; quiet = 0 }
            return
        }
        skipped = 0; quiet = 0
        heard += 1
        energy += (e - energy) / Double(min(heard, 50))
    }

    private mutating func move(_ seconds: Double) {
        guard heard >= 3 else { return }
        let far = min(Self.most, max(Self.least, Self.target - Self.level(energy))) - db
        // At the start nobody has heard yet how loud it was before.
        let step = seconds * (heard < 10 ? 40 : far > 0 ? 1.5 : far < -6 ? 14 : 5)
        db += abs(far) <= step ? far : far > 0 ? step : -step
    }

    private static func level(_ e: Double) -> Double { e < 1e-10 ? -100 : -0.691 + 10 * log10(e) }
    private static func power(_ l: Double) -> Double { pow(10, (l + 0.691) / 10) }
    /// So small that it would only take the processor's time, or no number at all.
    private static func tidy(_ v: Double) -> Double { abs(v) < 1e-15 || !v.isFinite ? 0 : v }
}
