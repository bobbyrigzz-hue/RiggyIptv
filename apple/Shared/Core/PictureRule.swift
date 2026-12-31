import Foundation

/// What's done with pictures that the phone's decoder stumbles over, or that come faster than it can make them.
///
/// Most pictures only say what's different from others before them; now and then comes a whole one, a key picture. When one of them
/// arrives damaged, the phone's decoder gives up, and it can't go on before the next key picture. Given the ones in between all the
/// same it begins anew with every single one of them, comes to nothing each time, and takes all the time there is for the ones after.
/// So they're left out: the last good picture stays for a moment, the sound goes on, and then it's all right again.
///
/// Right after a key picture there can be some that are shown before it and still lean on what came before that (an "open" group, as
/// nearly everything in 4K has). Without that they can't be made, and the decoder would give up again, at every key picture anew.
/// When it begins with a key picture they're left out too.
///
/// Pictures as large as 4K can only be made in time by the phone's own decoder. Where that's not to be had at the moment, FFmpeg makes
/// them itself without a word, a few in a second, and there's nothing left for the sound. So the decoder is asked for again. When they
/// come too late all the same, those that no other picture needs are left out, and if that doesn't help, everything up to a key picture.
struct PictureRule {
    enum Step: Equatable {
        /// To the decoder with it.
        case make
        /// As well, but it's to forget everything from before first.
        case begin
        /// As well, unless no other picture needs it.
        case sparing
        case skip
        /// The decoder is made anew, and this is the first it gets: the phone's own, or FFmpeg's with as many hands as there are.
        case renew(byPhone: Bool)
    }
    enum Trouble {
        /// What came can't be read.
        case data
        /// The phone's decoder made nothing of it.
        case picture
        /// The phone's decoder is gone.
        case decoder
        /// It doesn't answer any more: there has to be a new one.
        case silent
        /// It was taken away, as when the app was in the background: a new one as well, and that says nothing about the pictures.
        case taken
    }

    /// More than the phone can make in time without its own decoder.
    var large = false
    /// A kind that the phone's own decoder knows.
    var known = false

    private enum Reason { case damage, delay }
    /// Why everything up to the next key picture is left out, and since when.
    private var awaits: Reason?
    private var since = 0.0
    /// How many came to nothing since the last picture that was made, and that a key picture was among them.
    private var failures = 0, fromKey = false
    /// It's the phone's decoder that makes them, as far as is known; and when it stumbled lately.
    private var phone = true, stumbles: [Double] = []
    /// How many went in since the last one came out.
    private var fed = 0
    /// The decoder is made anew at the next key picture.
    private var anew: Bool?
    private var tries: [Double] = []
    private var settled = false
    /// They're too large for FFmpeg's, which makes them now all the same: when the phone's decoder is asked for once more, and how long it is
    /// until then. Every time that comes to nothing it's longer.
    private var again = Double.infinity, patience = 20.0
    private var saving = false
    /// Since when it's far behind, and how far it was then.
    private var behindSince: (clock: Double, by: Double)?
    /// One has come out of it.
    private var any = false
    /// For the details page.
    private(set) var skipped = 0, renewed = 0, damaged = 0

    init(known: Bool = false, large: Bool = false) { self.known = known; self.large = large }

    /// The key picture it began with, while those that are shown before it may still come.
    private var first: Double?
    /// How far apart the key pictures are in the stream, and where the last one was. When one was last waited over, how many came whole
    /// one after another, and how many had before the last one.
    private var apart = 0.0, lastKey: Double?, waited = -100.0, wholes = 0, before = 0
    /// Others that were said to be damaged lately.
    private var others = 0.0

    /// A channel, or another place in a film: it begins with the next key picture.
    mutating func begins(at clock: Double) {
        failures = 0; fromKey = false; fed = 0; behindSince = nil; saving = false; first = nil; lastKey = nil
        awaits = known ? .damage : nil; since = clock
    }

    /// What to do with the next one, which is to be shown `at` that place in the stream. `behind`: how long its time is over already,
    /// in seconds; less than 0 when it's still to come.
    mutating func next(key: Bool, at: Double?, behind: Double, clock: Double) -> Step {
        if behind > 0.4 {
            if let b = behindSince {
                // It catches up by itself, or it doesn't.
                if clock - b.clock > 1 { if behind > b.by - 0.3, awaits == nil { awaits = .delay; since = clock }; behindSince = (clock, behind) }
            } else { behindSince = (clock, behind) }
        } else { behindSince = nil }
        // Early enough that it's hardly seen: there's still a little in hand then.
        saving = behind > (saving ? -0.16 : -0.06)
        if let why = awaits {
            // Some channels hardly ever have a key picture, or never say so.
            let long = clock - since > (why == .damage ? max(6, 1.5 * apart) : 12)
            guard (key && (why == .damage || behind < 0.2)) || long else { if any { skipped += 1 }; return .skip }
            awaits = nil; behindSince = nil; starts = true; first = key ? at : nil
        } else if let f = first, let at {
            if key || at > f || at < f - 1 { first = nil } else if at < f { return .skip }
        }
        if key {
            // Not even with a key picture did it make anything.
            if fromKey, failures > 0, anew == nil, !settled { anew = true }
            fromKey = true
            if let wanted = anew {
                var by = wanted; anew = nil
                // One after another was made, and nothing came of any of them.
                if by { if clock - vainAt > 60 { vain = 0 }; vain += 1; vainAt = clock; if vain > 3 { by = false } }
                if by == wanted || phone {
                    phone = by; fed = 1; failures = 0; renewed += 1; tries.append(clock); first = at; starts = false
                    return .renew(byPhone: by)
                }
            }
        }
        fed += 1
        // It takes them and nothing comes out, not even a word about it.
        if fed > 120 { fed = 0; if !settled { anew = anew ?? true }; failed(.decoder, clock: clock) }
        if starts { starts = false; return .begin }
        return saving ? .sparing : .make
    }
    /// It begins with this one.
    private var starts = false
    /// How many of the phone's decoders were made since a picture came out of one, and when the last was.
    private var vain = 0, vainAt = -100.0

    /// The decoder made nothing of the last one.
    mutating func failed(_ what: Trouble, clock: Double) {
        damaged += 1; failures += 1
        switch what {
        case .data: if failures >= 3 { waits(clock) }
        case .picture: waits(clock)
        case .decoder: waits(clock); if failures >= 3, !settled { anew = anew ?? true }
        case .silent: waits(clock); if !settled { anew = anew ?? true }
        case .taken: if awaits == nil { awaits = .damage; since = clock }; if !settled { anew = anew ?? true }
        }
    }
    /// One came to nothing that no other needs: the last one stays a moment longer, and that's all.
    mutating func missed() { damaged += 1; fed = 0 }
    /// There's a key picture.
    mutating func saw(keyAt t: Double?, whole: Bool = true) {
        before = wholes; wholes = whole ? wholes + 1 : 0; others /= 2
        guard let t else { return }
        if let l = lastKey, t > l + 0.05, t < l + 20 { apart = max(t - l, apart / 2) }
        lastKey = t
    }
    /// One that isn't a key picture is said to be damaged.
    mutating func sawDamage() { others += 1 }
    /// The last key picture is said to be damaged, and that's believed: those before it weren't, or there are others. Some channels say it
    /// of every key picture, and nothing's wrong with them.
    var believes: Bool { before >= 2 || others > 0.2 }
    /// It spoils everything up to the next one: whether that's waited for, with the last good picture on the screen. `still`: for so long
    /// it has been there already. Not for long, and not again and again: then a flawed picture that moves is better.
    mutating func waitsOver(still: Double, clock: Double) -> Bool {
        guard before >= 2, still + (apart > 0 ? apart : 2) <= 3, clock - waited > 20 else { return false }
        waited = clock; return true
    }
    /// One wasn't even given to the decoder.
    mutating func spared() { skipped += 1 }
    /// FFmpeg's makes them for now.
    mutating func soft() { phone = false; starts = false; fromKey = false; failures = 0; renewed += 1 }
    /// It can't go on, or begin, before there's a key picture.
    var isWaiting: Bool { awaits != nil }
    /// It stays with the decoder that it has now.
    mutating func settles() { settled = true; anew = nil; again = .infinity }
    /// The phone's decoder can't go on before the next key picture. FFmpeg's makes something of nearly everything, and goes on.
    private mutating func waits(_ clock: Double) {
        guard known, phone, awaits == nil else { return }
        awaits = .damage; since = clock
        stumbles.removeAll { clock - $0 > 20 }; stumbles.append(clock)
        // That often it's better off with FFmpeg's, unless the pictures are too large for that.
        if !large, stumbles.count >= 3 { anew = false; settled = true }
    }

    /// A picture came out of it.
    mutating func came(byPhone: Bool, clock: Double) {
        failures = 0; fed = 0; fromKey = false; any = true; phone = byPhone
        if byPhone { vain = 0; patience = 20 }
        guard known, !byPhone, anew == nil else { return }
        if settled {
            // One try, at the next key picture.
            if large, clock > again { settled = false; anew = true; tries = [clock, clock, clock]; vain = 2; vainAt = clock; again = .infinity }
            return
        }
        tries.removeAll { clock - $0 > 60 }
        if large, tries.count < 3 {
            // Not twice in a moment: what's in the way may need one to go.
            if clock - (tries.last ?? -9) > 1.5 { anew = true }
        } else if large || saving { anew = false; settled = true; again = clock + patience; patience = min(300, patience * 2) }
    }
}

extension PictureRule {
    /// How many pictures are handed to the phone ahead of their time: one of 4K takes up to 25 MB, and its decoder has only so many to give away.
    static func ahead(bytes: Int, room: Int = 300 << 20) -> Int { max(8, min(bytes > 8 << 20 ? 16 : 240, room / max(1, bytes))) }
}

/// Whether a picture in H.264 is a whole one, which a decoder can begin with. Not every channel marks them as such.
enum WholePicture {
    /// `p` as it comes in a channel, with 0 0 1 before each of its parts. What the first part of the picture itself is, all of it is.
    static func h264(_ p: UnsafePointer<UInt8>, count: Int) -> Bool {
        var i = 0; let end = min(count, 1 << 16) - 5
        while i < end {
            guard p[i] == 0, p[i + 1] == 0, p[i + 2] == 1 else { i += 1; continue }
            let kind = p[i + 3] & 31
            if kind == 5 { return true }
            if kind == 1 || kind == 2 {
                // Two numbers come first: where it begins, and its kind.
                var bits: UInt64 = 0, n = 0, zeros = 0, k = i + 4
                while n < 8 { let b = k < count ? p[k] : 0; k += 1; if zeros >= 2, b == 3 { zeros = 0; continue }; zeros = b == 0 ? zeros + 1 : 0; bits = bits << 8 | UInt64(b); n += 1 }
                func number() -> UInt64 {
                    let z = min(24, bits.leadingZeroBitCount); bits <<= UInt64(z)
                    let v = bits >> UInt64(63 - z) - 1; bits <<= UInt64(z + 1); return v
                }
                _ = number(); let type = number() % 5
                return type == 2 || type == 4
            }
            i += 4
        }
        return false
    }
}

/// How fast a stream comes in, and how fast it would have to.
struct Flow {
    private var marks: [(clock: Double, bytes: Int, at: Double)] = []
    private var bytes = 0
    private static let span = 25.0

    /// So many bytes have come in; `at` is how far the stream has come in with them.
    mutating func came(_ n: Int, at: Double, clock: Double) {
        bytes += n
        guard let last = marks.last else { marks.append((clock, bytes, at)); return }
        // Another place, or a channel that began anew.
        if at < last.at - 3 || at > last.at + 30 || clock < last.clock { marks = [(clock, bytes, at)]; return }
        guard clock - last.clock > 0.5 else { return }
        marks.append((clock, bytes, max(at, last.at)))
        while let first = marks.first, clock - first.clock > Self.span { marks.removeFirst() }
    }
    /// Nothing more was wanted for a while: how fast it came says nothing.
    mutating func rested() { if !marks.isEmpty { marks = [] } }

    /// In bits a second: what the stream needs, and what comes in. Nil as long as there's too little to tell.
    func speeds(clock: Double) -> (needs: Double, comes: Double)? {
        guard let a = marks.first, let b = marks.last, clock - a.clock > 8, b.at - a.at > 1.5 else { return nil }
        let n = Double(b.bytes - a.bytes) * 8
        return (n / (b.at - a.at), n / (clock - a.clock))
    }
    /// It comes in slower than it plays, and not just for a moment.
    func slow(clock: Double) -> Bool { speeds(clock: clock).map { $0.comes < $0.needs * 0.94 } ?? false }
}
