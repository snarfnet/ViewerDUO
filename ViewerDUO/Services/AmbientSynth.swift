import Foundation

/// Quiet sounds to read by. They are calculated when first used, so the app carries no recordings.
enum AmbientSound: String, CaseIterable, Identifiable {
    case rain, waves, fire, insects, train
    var id: String { rawValue }

    var name: String {
        switch self {
        case .rain: return L10n.t("雨", "Rain")
        case .waves: return L10n.t("波", "Waves")
        case .fire: return L10n.t("焚き火", "Fire")
        case .insects: return L10n.t("虫の音", "Crickets")
        case .train: return L10n.t("夜汽車", "Night train")
        }
    }

    var symbol: String {
        switch self {
        case .rain: return "cloud.rain"
        case .waves: return "water.waves"
        case .fire: return "flame"
        case .insects: return "moon.stars"
        case .train: return "tram"
        }
    }
}

/// A stretch of stereo sound whose end runs on into its beginning.
struct AmbientLoop {
    let sampleRate: Double
    var left: [Float]
    var right: [Float]
}

enum AmbientSynth {
    static let sampleRate = 32_000.0

    static func make(_ sound: AmbientSound) -> AmbientLoop {
        var loop: AmbientLoop
        switch sound {
        case .rain: loop = rain()
        case .waves: loop = waves()
        case .fire: loop = fire()
        case .insects: loop = insects()
        case .train: loop = train()
        }
        level(&loop)
        return loop
    }

    // MARK: - Building blocks

    struct Random {
        private var s: UInt64
        init(_ seed: UInt64) { s = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
        mutating func bits() -> UInt64 {
            s ^= s << 13
            s ^= s >> 7
            s ^= s << 17
            return s
        }
        /// 0..<1
        mutating func unit() -> Float { Float(bits() >> 40) / Float(1 << 24) }
        /// -1..<1
        mutating func noise() -> Float { unit() * 2 - 1 }
        mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    }

    /// One-pole low pass.
    struct LowPass {
        private var y: Float = 0
        private let a: Float
        init(_ cutoff: Double) { a = Float(1 - exp(-2 * Double.pi * cutoff / AmbientSynth.sampleRate)) }
        mutating func run(_ x: Float) -> Float {
            y += a * (x - y)
            return y
        }
    }

    /// Steady noise between two frequencies, closed into a loop by fading its overlap across the seam.
    private static func bed(count n: Int, low: Double, high: Double, seed: UInt64) -> [Float] {
        let fade = Int(sampleRate * 0.8)
        var rng = Random(seed)
        // Two poles on each side keep the band clean.
        var h1 = LowPass(high), h2 = LowPass(high), l1 = LowPass(low), l2 = LowPass(low)
        func next() -> Float {
            let x = h2.run(h1.run(rng.noise()))
            let y = x - l1.run(x)
            return y - l2.run(y)
        }
        for _ in 0..<4000 { _ = next() }
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n { out[i] = next() }
        for i in 0..<fade {
            let t = Float(i) / Float(fade)
            out[i] = out[i] * t.squareRoot() + next() * (1 - t).squareRoot()
        }
        return out
    }

    /// A slow wave with a whole number of turns in the loop.
    @inline(__always)
    private static func turn(_ i: Int, _ n: Int, _ cycles: Float, _ phase: Float) -> Float {
        sin(2 * .pi * (cycles * Float(i) / Float(n) + phase))
    }

    /// Adds a sound event at any place; what runs past the end continues at the beginning.
    private static func add(_ loop: inout AmbientLoop, at start: Int, length: Int, pan: Float, _ sample: (Int) -> Float) {
        let n = loop.left.count
        let l = ((1 - pan) / 2).squareRoot(), r = ((1 + pan) / 2).squareRoot()
        for k in 0..<length {
            let v = sample(k)
            let i = (start + k) % n
            loop.left[i] += v * l
            loop.right[i] += v * r
        }
    }

    private static func silence(_ seconds: Double) -> AmbientLoop {
        let n = Int(sampleRate * seconds)
        return AmbientLoop(sampleRate: sampleRate, left: [Float](repeating: 0, count: n), right: [Float](repeating: 0, count: n))
    }

    /// The same loudness for every sound, with rounded peaks.
    private static func level(_ loop: inout AmbientLoop) {
        var sum: Float = 0
        for i in loop.left.indices { sum += loop.left[i] * loop.left[i] + loop.right[i] * loop.right[i] }
        let rms = (sum / Float(max(1, loop.left.count * 2))).squareRoot()
        guard rms > 0 else { return }
        let gain = 0.075 / rms
        for i in loop.left.indices {
            loop.left[i] = tanh(loop.left[i] * gain * 1.1) / 1.1
            loop.right[i] = tanh(loop.right[i] * gain * 1.1) / 1.1
        }
    }

    // MARK: - Rain

    private static func rain() -> AmbientLoop {
        var loop = silence(20)
        let n = loop.left.count
        var rng = Random(11)
        for ch in 0..<2 {
            let hiss = bed(count: n, low: 900, high: 6500, seed: UInt64(21 + ch))
            let body = bed(count: n, low: 90, high: 600, seed: UInt64(31 + ch))
            for i in 0..<n {
                let swell = 1 + 0.13 * turn(i, n, 2, Float(ch) * 0.2) + 0.08 * turn(i, n, 5, 0.3)
                let v = (hiss[i] * 0.55 + body[i] * 0.42) * swell
                if ch == 0 { loop.left[i] = v } else { loop.right[i] = v }
            }
        }
        // Single drops close by: small bright ones, and now and then a heavy one from the eaves.
        for _ in 0..<(20 * 85) {
            let f = rng.range(1800, 6800), decay = rng.range(0.0015, 0.007) * Float(sampleRate)
            let amp = pow(rng.unit(), 3) * 0.55
            let w = 2 * Float.pi * f / Float(sampleRate)
            add(&loop, at: Int(rng.unit() * Float(n - 1)), length: Int(decay * 6), pan: rng.noise() * 0.9) { k in
                amp * exp(-Float(k) / decay) * sin(w * Float(k))
            }
        }
        for _ in 0..<(20 * 2) {
            let f = rng.range(480, 1150), decay = rng.range(0.014, 0.030) * Float(sampleRate), amp = rng.range(0.10, 0.34)
            add(&loop, at: Int(rng.unit() * Float(n - 1)), length: Int(decay * 6), pan: rng.noise() * 0.7) { k in
                let t = Float(k)
                // The pitch of a drop in a puddle rises while the bubble closes.
                return amp * exp(-t / decay) * sin(2 * .pi * f * (1 + 0.35 * t / (decay * 6)) * t / Float(sampleRate)) * min(1, t / 40)
            }
        }
        return loop
    }

    // MARK: - Waves

    private static func waves() -> AmbientLoop {
        var loop = silence(30)
        let n = loop.left.count
        /// 0...1: how high the swell stands. Rises quickly, runs out slowly.
        func swell(_ i: Int, cycles: Float, phase: Float) -> Float {
            let x = cycles * Float(i) / Float(n) + phase
            let p = x - x.rounded(.down)
            if p < 0.32 {
                let t = p / 0.32
                return pow(t * t * (3 - 2 * t), 1.4)
            }
            let t = 1 - (p - 0.32) / 0.68
            return t * t
        }
        for ch in 0..<2 {
            let deep = bed(count: n, low: 45, high: 320, seed: UInt64(41 + ch))
            let middle = bed(count: n, low: 280, high: 1800, seed: UInt64(51 + ch))
            let foam = bed(count: n, low: 2200, high: 7500, seed: UInt64(61 + ch))
            let shift = Float(ch) * 0.035
            for i in 0..<n {
                let a = swell(i, cycles: 3, phase: shift), b = swell(i, cycles: 4, phase: 0.45 - shift) * 0.62
                // Foam hisses on after the wave has broken.
                let af = swell(i, cycles: 3, phase: shift - 0.10), bf = swell(i, cycles: 4, phase: 0.35 - shift) * 0.55
                let v = deep[i] * (0.30 + 0.9 * (a + b)) + middle[i] * (0.05 + 0.85 * (a * a + b * b)) + foam[i] * (0.03 + 0.62 * (af * af + bf * bf))
                if ch == 0 { loop.left[i] = v } else { loop.right[i] = v }
            }
        }
        return loop
    }

    // MARK: - Fire

    private static func fire() -> AmbientLoop {
        var loop = silence(24)
        let n = loop.left.count
        var rng = Random(71)
        for ch in 0..<2 {
            let rumble = bed(count: n, low: 28, high: 170, seed: UInt64(81 + ch))
            let breath = bed(count: n, low: 250, high: 1100, seed: UInt64(91 + ch))
            let hiss = bed(count: n, low: 2500, high: 8000, seed: UInt64(101 + ch))
            for i in 0..<n {
                let flicker = 1 + 0.28 * turn(i, n, 7, 0.1) + 0.20 * turn(i, n, 17, 0.6) + 0.14 * turn(i, n, 41, 0.35)
                let v = rumble[i] * 0.95 * flicker + breath[i] * 0.16 * flicker * flicker + hiss[i] * 0.045
                if ch == 0 { loop.left[i] = v } else { loop.right[i] = v }
            }
        }
        func crackle(at start: Int, amp: Float, pan: Float) {
            let decay = rng.range(0.0006, 0.0042) * Float(sampleRate)
            let w = 2 * Float.pi * rng.range(1300, 5200) / Float(sampleRate)
            var seed = Random(rng.bits())
            add(&loop, at: start, length: Int(decay * 7), pan: pan) { k in
                amp * exp(-Float(k) / decay) * (0.6 * sin(w * Float(k)) + 0.7 * seed.noise())
            }
        }
        for _ in 0..<(24 * 5) {
            let at = Int(rng.unit() * Float(n - 1)), pan = rng.noise() * 0.6
            crackle(at: at, amp: pow(rng.unit(), 3.2) * 0.75, pan: pan)
            // Splinters often go off in little bursts.
            if rng.unit() < 0.4 {
                var t = at
                for _ in 0..<(2 + Int(rng.unit() * 5)) {
                    t += Int(rng.range(0.006, 0.055) * Float(sampleRate))
                    crackle(at: t, amp: pow(rng.unit(), 2) * 0.32, pan: pan)
                }
            }
        }
        for _ in 0..<9 {
            let f = rng.range(130, 260), decay = rng.range(0.012, 0.028) * Float(sampleRate), amp = rng.range(0.22, 0.42)
            let at = Int(rng.unit() * Float(n - 1)), pan = rng.noise() * 0.4
            add(&loop, at: at, length: Int(decay * 6), pan: pan) { k in
                amp * exp(-Float(k) / decay) * sin(2 * .pi * f * Float(k) / Float(sampleRate))
            }
            crackle(at: at, amp: amp * 0.9, pan: pan)
        }
        return loop
    }

    // MARK: - Insects

    private static func insects() -> AmbientLoop {
        var loop = silence(24)
        let n = loop.left.count
        var rng = Random(111)
        for ch in 0..<2 {
            let air = bed(count: n, low: 60, high: 700, seed: UInt64(121 + ch))
            let grass = bed(count: n, low: 3200, high: 8500, seed: UInt64(131 + ch))
            for i in 0..<n {
                let v = air[i] * 0.16 + grass[i] * 0.05 * (1 + 0.3 * turn(i, n, 3, 0.2))
                if ch == 0 { loop.left[i] = v } else { loop.right[i] = v }
            }
        }
        let rate = Float(sampleRate)
        /// Bell cricket: a long, trembling note that swells and fades.
        func bell(at: Double, seconds: Float, freq: Float, amp: Float, pan: Float) {
            let count = Int(seconds * rate)
            add(&loop, at: Int(at * sampleRate), length: count, pan: pan) { k in
                let t = Float(k) / rate, p = Float(k) / Float(count)
                let shape = pow(sin(.pi * min(1, p * 1.02)), 0.7)
                let tremble = 0.5 + 0.5 * sin(2 * .pi * 23 * t)
                let tone = sin(2 * .pi * freq * t) + 0.16 * sin(2 * .pi * freq * 2 * t)
                return amp * shape * tremble * tremble * tone
            }
        }
        var t = 0.3
        while t < 23.4 {
            bell(at: t, seconds: 1.25, freq: 4180, amp: 0.105, pan: -0.55)
            t += 2.31 + Double(rng.noise()) * 0.05
        }
        t = 1.2
        while t < 22.6 {
            bell(at: t, seconds: 1.05, freq: 4390, amp: 0.045, pan: 0.65)
            t += 2.83 + Double(rng.noise()) * 0.08
        }
        /// Field cricket: a run of soft pulses, getting a little stronger.
        t = 0.9
        while t < 21.5 {
            let pulses = 9 + Int(rng.unit() * 5)
            for k in 0..<pulses {
                let amp = 0.030 + 0.034 * Float(k) / Float(pulses)
                add(&loop, at: Int((t + Double(k) * 0.066) * sampleRate), length: Int(0.045 * rate), pan: 0.25) { j in
                    let x = Float(j) / rate
                    return amp * sin(.pi * min(1, x / 0.045)) * sin(2 * .pi * 3350 * x)
                }
            }
            t += Double(pulses) * 0.066 + Double(rng.range(1.5, 3.4))
        }
        return loop
    }

    // MARK: - Night train

    private static func train() -> AmbientLoop {
        let beat = 1.62
        var loop = silence(beat * 14)
        let n = loop.left.count
        var rng = Random(141)
        for ch in 0..<2 {
            let deep = bed(count: n, low: 24, high: 120, seed: UInt64(151 + ch))
            let hum = bed(count: n, low: 170, high: 620, seed: UInt64(161 + ch))
            let wind = bed(count: n, low: 1000, high: 3600, seed: UInt64(171 + ch))
            for i in 0..<n {
                let sway = 1 + 0.16 * turn(i, n, 4, 0.1 + Float(ch) * 0.25) + 0.08 * turn(i, n, 9, 0.7)
                let v = deep[i] * 1.0 * sway + hum[i] * 0.20 * sway + wind[i] * 0.045
                if ch == 0 { loop.left[i] = v } else { loop.right[i] = v }
            }
        }
        let rate = Float(sampleRate)
        func joint(at: Double, amp: Float, pan: Float) {
            let f = rng.range(62, 74), click = rng.range(850, 1500)
            var noise = Random(rng.bits())
            var low = LowPass(420)
            add(&loop, at: Int(at * sampleRate), length: Int(0.34 * rate), pan: pan) { k in
                let t = Float(k) / rate
                let thump = exp(-t / 0.065) * sin(2 * .pi * f * t * (1 - 0.25 * min(1, t / 0.3)))
                let knock = exp(-t / 0.030) * low.run(noise.noise()) * 1.7
                let metal = exp(-t / 0.011) * sin(2 * .pi * click * t) * 0.16
                return amp * min(1, t / 0.0015) * (thump + knock + metal)
            }
        }
        // Two axles, then the two behind them: ga-tan, go-ton.
        for k in 0..<14 {
            let t = Double(k) * beat + 0.05
            joint(at: t, amp: 0.36, pan: -0.25)
            joint(at: t + 0.135, amp: 0.29, pan: -0.15)
            joint(at: t + 0.47, amp: 0.24, pan: 0.20)
            joint(at: t + 0.605, amp: 0.19, pan: 0.30)
        }
        return loop
    }
}
