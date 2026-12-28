import Accelerate

/// Finds the start of drums and notes in a full mix by watching 24 slices of the sound for sudden rises.
final class Onsets {
    static let bands = 24
    private let size = 1024
    private let fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 1024, isHalfWindow: false)
    private var ring = [Float](repeating: 0, count: 1024), write = 0, waiting = 0
    private var edges: [Int] = [], edgeRate: Float = 0
    private var peak: Float = 0.001
    private var old = [[Float]](repeating: [Float](repeating: 0, count: 24), count: 3)
    private var recent: [Float] = []                  // last second of rises
    private var a: Float = 0, b: Float = 0            // the two readings before this one
    private var usual: Float = 0, sinceHit = 100
    private var usualForce: Float = 0, forceA: Float = 0, plain = [Float](repeating: 0, count: 24), plain2 = [Float](repeating: 0, count: 24)

    struct Reading { var time: Double, rise: Float, low: Float, hit: Float? }

    func reset() {
        ring = ring.map { _ in 0 }; old = old.map { $0.map { _ in 0 } }
        recent.removeAll(); a = 0; b = 0; usual = 0; peak = 0.001; sinceHit = 100; usualForce = 0; forceA = 0
    }

    /// Takes one sample; returns a reading a hundred times a second.
    func push(_ x: Float, rate: Float, at time: Double) -> Reading? {
        slices(x, rate: rate).map { read($0, at: time - 0.008) }      // the window notices a rise a moment after it starts
    }

    /// Takes one sample; a hundred times a second, returns how loud each slice of the sound is.
    func slices(_ x: Float, rate: Float) -> [Float]? {
        ring[write] = x; write = (write + 1) & (size - 1); waiting += 1
        guard waiting >= Int(rate / 100) else { return nil }
        waiting = 0
        if rate != edgeRate { layout(rate) }
        return measure()
    }

    private func layout(_ rate: Float) {
        edgeRate = rate
        edges = (0...Self.bands).map { Int((40 * pow(250, Float($0) / Float(Self.bands)) / rate * Float(size)).rounded()) }
        for i in 1..<edges.count where edges[i] <= edges[i - 1] { edges[i] = edges[i - 1] + 1 }
        edges = edges.map { min($0, size / 2) }
    }

    private func measure() -> [Float] {
        var x = [Float](repeating: 0, count: size)
        for i in 0..<size { x[i] = ring[(write + i) & (size - 1)] * window[i] }
        var re = [Float](repeating: 0, count: size / 2), im = re, mag = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in
            var split = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!)
            x.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(size / 2)) }
            fft.forward(input: split, output: &split)
            vDSP.absolute(split, result: &mag)
        } }
        return (0..<Self.bands).map { i in
            let lo = edges[i], hi = max(edges[i + 1], lo + 1)
            var s: Float = 0
            for k in lo..<min(hi, size / 2) { s += mag[k] * mag[k] }
            return (s / Float(hi - lo)).squareRoot() / Float(size)
        }
    }

    /// Split out so saved band values can be replayed.
    func read(_ bands: [Float], at time: Double) -> Reading {
        peak = max(peak * 0.9988, bands.max() ?? 0, 0.0004)
        let now = bands.map { log(1 + 300 * $0 / peak) / log(301) }
        // Compare with the loudest nearby slice a moment ago, so sliding notes and vibrato don't count as hits.
        let before = old[1]
        var rise: Float = 0, low: Float = 0
        for i in 0..<Self.bands {
            let was = max(before[i], i > 0 ? before[i - 1] : 0, i < Self.bands - 1 ? before[i + 1] : 0)
            let up = max(0, now[i] - was)
            rise += up * (i < 7 ? 1.6 : i < 17 ? 1 : 0.35)       // drums over hi-hats
            if i < 7 { low += up }                    // roughly below 200 Hz
        }
        old = [now, old[0], old[1]]
        // How hard it lands, in plain loudness: the ear hears a loud drum as more than a slightly bigger one.
        var force: Float = 0
        for i in 0..<Self.bands { force += max(0, bands[i] - plain2[i]) * (i < 7 ? 1.6 : i < 17 ? 1 : 0.35) }
        plain2 = plain; plain = bands

        var hit: Float?
        let mean = recent.isEmpty ? 0 : recent.reduce(0, +) / Float(recent.count)
        if b > a, b >= rise, b > mean * 1.8 + 0.25, b > usual * 0.35, sinceHit > 11 {
            let f = max(forceA, force)
            hit = usualForce > 0 ? min(max(f / usualForce, 0.15), 2) : 1
            usualForce = usualForce > 0 ? usualForce + (min(f, usualForce * 2) - usualForce) * 0.15 : f
            // The first sound after silence lifts everything at once, so it says little about the song's drums.
            usual = usual > 0 ? usual + (min(b, usual * 2) - usual) * 0.15 : b * 0.4
            sinceHit = 0
        }
        usual *= 0.998                               // adapt to quieter parts
        a = b; b = rise; forceA = force; sinceHit += 1
        recent.append(rise); if recent.count > 100 { recent.removeFirst() }
        return Reading(time: time, rise: rise, low: low, hit: hit)
    }
}
