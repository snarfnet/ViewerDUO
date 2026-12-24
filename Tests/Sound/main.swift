import Foundation

func testSounds() {
    // Built with optimisation and on its own: millions of samples are slow in a debug build.
    for sound in AmbientSound.allCases {
        let loop = AmbientSynth.make(sound)
        for (name, x) in [("left", loop.left), ("right", loop.right)] {
            let peak = x.map { abs($0) }.max() ?? 0
            let rms = (x.reduce(0) { $0 + $1 * $1 } / Float(x.count)).squareRoot()
            let mean = abs(x.reduce(0, +) / Float(x.count))
            check(x.allSatisfy { $0.isFinite }, "\(sound) \(name) is finite")
            check(peak < 0.95 && peak > 0.15, "\(sound) \(name) peak \(peak)")
            check(rms > 0.03 && rms < 0.13, "\(sound) \(name) loudness \(rms)")
            check(mean < 0.004, "\(sound) \(name) has no offset, got \(mean)")
            // Across the seam the wave must not jump more than it does anywhere else.
            var steps = (1..<x.count).map { abs(x[$0] - x[$0 - 1]) }
            steps.sort()
            check(abs(x[0] - x[x.count - 1]) <= steps[steps.count * 999 / 1000] + 0.002, "\(sound) \(name) seam")
        }
    }
}

testSounds()
print("\(checks) sound checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
