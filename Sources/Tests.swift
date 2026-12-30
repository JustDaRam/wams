#if CHECKS
import MetalKit
import AVFoundation
import SwiftUI

private func save(_ image: CGImage?, _ path: String) -> Bool {
    guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
    return (try? png.write(to: URL(fileURLWithPath: path))) != nil
}

/// Checks beat tracking on a made-up drum loop, then draws the light, the panel and the icon to files.
@MainActor func runTests(outputFolder dir: String, part: Int = 0) -> Bool {
    /// The checks come in four parts that need nothing from each other, so they can run side by side.
    func wants(_ n: Int) -> Bool { part == 0 || part == n }
    _ = NSApplication.shared
    var ok = true
    func expect(_ pass: Bool, _ what: String) { print(pass ? "PASS" : "FAIL", what); ok = ok && pass }

    let rate: Float = 48_000
    func play(_ a: Analyzer, seconds: Int, _ f: (Float) -> Float) {
        for block in 0..<(seconds * 48_000 / 512) {
            a.process(count: 512, rate: rate) { f(Float(block * 512 + $0) / rate) }
        }
    }
    let drums = Analyzer()
    play(drums, seconds: 10) { t in                       // 120 BPM kick = 20 hits in 10 s
        let k = t.truncatingRemainder(dividingBy: 0.5)
        return 0.7 * sin(2 * .pi * 60 * k) * exp(-k * 14) + 0.02 * sin(2 * .pi * 900 * t)
    }
    expect((19...21).contains(drums.beats), "120 BPM loop: \(drums.beats) beats found, 20 expected")
    let quiet = Analyzer()
    play(quiet, seconds: 3) { _ in 0 }
    expect(quiet.beats == 0 && quiet.levels.bass < 0.01 && quiet.secondsSinceSound > 1e6, "silence stays dark")
    let treble = Analyzer()
    play(treble, seconds: 3) { 0.3 * sin(2 * .pi * 9000 * $0) }
    expect(treble.levels.high > 0.9 && treble.secondsSinceSound < 5, "treble reaches the high band")

    // Whole made-up songs: kick, offbeat hats, a skipped-around bass note, a held chord and noise.
    func song(_ t: Double, _ bpm: Double, start: Double = 0) -> Float {
        let b = (t - start) * bpm / 60
        func hit(_ at: Double, _ every: Double, _ decay: Double) -> (Double, Double) {
            let k = (b - at).truncatingRemainder(dividingBy: every) * 60 / bpm
            return k < 0 ? (0, 0) : (k, exp(-k * decay))
        }
        let kick = hit(0, 1, 16), hat = hit(0.5, 1, 45), bass = hit(1.75, 4, 9)
        let chord = sin(2 * .pi * 440 * t) + sin(2 * .pi * 554 * t)
        let noise = Double.random(in: -1...1)
        return Float(0.5 * sin(2 * .pi * 58 * kick.0) * kick.1 + 0.12 * noise * hat.1
                   + 0.25 * sin(2 * .pi * 90 * bass.0) * bass.1 + 0.03 * chord + 0.01 * noise)
    }
    /// Plays sound in simulated time with the clock running beside it, as in the app.
    func run(_ a: Analyzer, _ clock: BeatClock, from: Double, to: Double, watch: (Double, BeatClock) -> Void = { _, _ in }, _ f: (Double) -> Float) {
        for block in Int(from * 48_000 / 512)..<Int(to * 48_000 / 512) {
            let end = Double((block + 1) * 512) / 48_000
            a.process(count: 512, rate: rate, now: end) { f(Double(block * 512 + $0) / 48_000) }
            clock.advance(to: end, tempo: a.tempo, hit: a.hit, lapBeats: 8, freeSpeed: nil)
            watch(end, clock)
        }
    }
    for bpm in [76.0, 92, 105, 120, 128, 140] where wants(1) {
        let a = Analyzer(), clock = BeatClock()
        run(a, clock, from: 0, to: 12) { song($0, bpm, start: 0.13) }
        let b0 = clock.beats
        run(a, clock, from: 12, to: 20) { song($0, bpm, start: 0.13) }
        let heard = a.tempo?.bpm ?? 0, moved = clock.beats - b0
        var off = clock.beats - (20 - 0.13) * bpm / 60
        off -= off.rounded()
        let late = Int(off * 60_000 / bpm)
        expect(abs(heard - bpm) < 1.5 && abs(moved - 8 * bpm / 60) < 0.25 && abs(late) < 45,
               "\(Int(bpm)) BPM song: heard \(String(format: "%.1f", heard)), light is \(late) ms from the beat")
    }
    if wants(1) {
        let a = Analyzer(), clock = BeatClock()
        run(a, clock, from: 0, to: 12) { song($0, 100) }
        run(a, clock, from: 12, to: 24) { song($0, 132, start: 12) }
        expect(abs((a.tempo?.bpm ?? 0) - 132) < 1.5, "song change 100 to 132 BPM: heard \(Int((a.tempo?.bpm ?? 0).rounded()))")
        // A busy mix: loud wavering chords and noise over the drums, closer to a real record.
        let busy = Analyzer(), busyClock = BeatClock()
        func mix(_ t: Double) -> Float {
            let voice = sin(2 * .pi * 310 * t + 3 * sin(2 * .pi * 5 * t)) * (0.6 + 0.4 * sin(2 * .pi * 0.37 * t))
            return song(t, 113) * 0.6 + Float(0.22 * voice + 0.05 * Double.random(in: -1...1))
        }
        run(busy, busyClock, from: 0, to: 16, mix)
        let l0 = busyClock.laps
        run(busy, busyClock, from: 16, to: 26, mix)
        let laps = busyClock.laps - l0, want = 113.0 / 60 * 10 / 8
        expect(abs(laps - want) < want * 0.15, "busy 113 BPM mix: \(String(format: "%.2f", laps)) laps in 10 s at 8 beats a lap, \(String(format: "%.2f", want)) expected")
        // Loud and soft kicks taking turns at 120 BPM: loud ones must throw the light further.
        let duo = Analyzer(), duoClock = BeatClock()
        func drums(_ t: Double, _ loud: (Int) -> Double) -> Float {
            let k = t.truncatingRemainder(dividingBy: 0.5)
            return Float(loud(Int(t * 2)) * 0.6 * sin(2 * .pi * 58 * k) * exp(-k * 16) + 0.01 * Double.random(in: -1...1))
        }
        func loud(_ n: Int) -> Double { n % 2 == 0 ? 1 : 0.5 }
        run(duo, duoClock, from: 0, to: 14) { drums($0, loud) }
        var after = [0.0, 0.0], slowest = Double.infinity, fastest = 0.0, jolt = 0.0, before = duoClock.speed, back = false
        var mark = duoClock.laps, beat = -1
        run(duo, duoClock, from: 14, to: 24, watch: { t, c in
            let n = Int(t * 2)
            if n != beat { if beat >= 28 { after[beat % 2] += c.laps - mark }; beat = n; mark = c.laps }
            slowest = min(slowest, c.speed); fastest = max(fastest, c.speed)
            jolt = max(jolt, abs(c.speed - before) * 512 / 48_000); before = c.speed
            if c.speed < 0 { back = true }
        }) { drums($0, loud) }
        expect(after[0] > after[1] * 1.5, "loud beats throw the light \(String(format: "%.1f", after[0] / after[1])) times as far as soft ones")
        expect(fastest > slowest * 2.5 && !back, "speeds up on beats and coasts between: fastest is \(String(format: "%.1f", fastest / slowest)) times slowest")
        expect(jolt < 0.004, "smooth: largest jolt in one frame is \(String(format: "%.2f", jolt * 100))% of a lap")
        // When the drums drop out, the light must settle down with them.
        func hush(_ t: Double) -> Float { drums(t, { _ in 0 }) + Float(0.05 * sin(2 * .pi * 440 * t)) }
        run(duo, duoClock, from: 24, to: 25, hush)                  // a second to coast down
        let full = duoClock.laps; run(duo, duoClock, from: 25, to: 28, hush)
        let calm = (duoClock.laps - full) / 3, lively = (after[0] + after[1]) / 9.5
        expect(calm < lively * 0.8, "calms down when the drums stop: \(Int(calm / lively * 100))% of full pace")
        // Push timing as the person hears it, on wired speakers, Bluetooth and AirPlay-like delays.
        // The groove has a skipping kick and louder snares, so the beat isn't just "every thump".
        func groove(_ t: Double) -> Float {
            let b = t * 96 / 60, bar = b.truncatingRemainder(dividingBy: 4)
            func since(_ at: Double) -> Double { let k = (bar - at) * 60 / 96; return k < 0 ? 9 : k }
            var v = 0.0
            for at in [0.0, 1.5, 2] { let k = since(at); v += 0.6 * sin(2 * .pi * 55 * k) * exp(-k * 18) }
            for at in [1.0, 3] { let k = since(at); v += exp(-k * 22) * (0.3 * Double.random(in: -1...1) + 0.35 * sin(2 * .pi * 190 * k)) }
            let h = (b * 2).truncatingRemainder(dividingBy: 1) / 2 * 60 / 96
            return Float(v + 0.08 * exp(-h * 60) * Double.random(in: -1...1))
        }
        for delay in [0.012, 0.18, 1.9] {
            let a = Analyzer(), c = BeatClock()
            var block = 0, was: Float = 0, errors: [Double] = []
            for frame in 0..<(60 * 24) {
                let now = Double(frame) / 60
                while Double((block + 1) * 512) / 48_000 <= now {
                    let end = Double((block + 1) * 512) / 48_000
                    a.process(count: 512, rate: rate, now: end) { groove(Double(block * 512 + $0) / 48_000) }
                    block += 1
                }
                let h = a.heard(at: now, delay: delay)
                let flash = c.advance(to: now, tempo: h.tempo, hit: h.hit, lapBeats: 4, freeSpeed: nil)
                if now > 14, flash > was + 0.3 {                          // the light just jumped
                    var off = (now + Analyzer.lead - delay) * 96 / 60       // when it shows, against the heard beat
                    off = (off.truncatingRemainder(dividingBy: 4) + 4).truncatingRemainder(dividingBy: 4)
                    // Every beat counts, and so does the kick between beats 2 and 3, since you can hear it.
                    let miss = [0.0, 1, 1.5, 2, 3, 4].map { off - $0 }.min { abs($0) < abs($1) }!
                    errors.append(miss * 60 / 96 * 1000)
                }
                was = flash
            }
            let sorted = errors.map { abs($0) }.sorted()
            let typical = sorted.isEmpty ? 999 : sorted[sorted.count / 2], 
                // With no sound delay to work ahead in, an off-beat drum can only be answered after it is heard.
                bad = sorted.filter { $0 > (delay < Analyzer.lead ? 80 : 60) }.count
            expect(typical < 30 && errors.count >= 12 && bad * 5 < errors.count,
                   "pushes land on the heard beat with \(Int(delay * 1000)) ms of sound delay: typically \(Int(typical)) ms off, \(bad) of \(errors.count) stray")
        }
        // A rolling three-feel, where drums keep landing between the main beats. Each one heard must push the light.
        do {
            let a = Analyzer(), c = BeatClock(), delay = 0.264, step = 0.25    // eighth notes, six to the bar
            let pattern: [Double] = [1, 0, 0.8, 0.9, 0, 0.8]
            func roll(_ t: Double) -> Float {
                let n = Int(t / step), k = t - Double(n) * step
                return Float(pattern[n % 6] * 0.6 * sin(2 * .pi * 60 * k) * exp(-k * 20) + 0.02 * sin(2 * .pi * 330 * t))
            }
            var block = 0, was: Float = 0, jumps: [Double] = [], speeds: Set<Int> = []
            for frame in 0..<(60 * 30) {
                let now = Double(frame) / 60
                while Double((block + 1) * 512) / 48_000 <= now {
                    a.process(count: 512, rate: rate, now: Double((block + 1) * 512) / 48_000) { roll(Double(block * 512 + $0) / 48_000) }
                    block += 1
                }
                let h = a.heard(at: now, delay: delay)
                let flash = c.advance(to: now, tempo: h.tempo, hit: h.hit, lapBeats: 4, freeSpeed: nil)
                if now > 15 { if flash > was + 0.2 { jumps.append(now + Analyzer.lead - delay) }; if let b = h.tempo?.bpm { speeds.insert(Int((b / 4).rounded())) } }
                was = flash
            }
            var drums = 0, met = 0
            for n in Int(15.5 / step)..<Int(29 / step) where pattern[n % 6] > 0 {
                drums += 1
                if jumps.contains(where: { abs($0 - Double(n) * step) < 0.06 }) { met += 1 }
            }
            expect(met * 10 >= drums * 8, "three-feel song: \(met) of \(drums) drums push the light as they're heard")
            expect(speeds.count <= 2, "three-feel song: BPM stays put")
        }
        // Drums that skip around a hidden grid, so a tempo is found but few drums sit on it, as in much film music.
        // The light must follow what is heard and not push on a guess.
        do {
            var pushes = 0, empty = 0, drums = 0, met = 0, late: [Double] = []
            for _ in 0..<4 {
                let a = Analyzer(), c = BeatClock(), delay = 0.264, step = 60.0 / 80 / 4
                let likely = [0.9, 0.1, 0.15, 0.85, 0.1, 0.2, 0.8, 0.15, 0.25, 0.7, 0.1, 0.2, 0.75, 0.1, 0.6, 0.2]
                let times = (0..<Int(36 / step)).filter { Double.random(in: 0...1) < likely[$0 % 16] }.map { Double($0) * step + 0.3 }
                var next = 0, start = -9.0, block = 0, was: Float = 0, jumps: [Double] = []
                for frame in 0..<(60 * 34) {
                    let now = Double(frame) / 60
                    while Double((block + 1) * 512) / 48_000 <= now {
                        a.process(count: 512, rate: rate, now: Double((block + 1) * 512) / 48_000) { i in
                            let s = Double(block * 512 + i) / 48_000
                            if next < times.count, s >= times[next] { start = times[next]; next += 1 }
                            let k = s - start
                            return Float(0.6 * sin(2 * .pi * 60 * k) * exp(-k * 20) + 0.03 * sin(2 * .pi * 330 * s))
                        }
                        block += 1
                    }
                    let h = a.heard(at: now, delay: delay)
                    let flash = c.advance(to: now, tempo: h.tempo, hit: h.hit, lapBeats: 4, freeSpeed: nil)
                    if now > 14, flash > was + 0.2 { jumps.append(now + Analyzer.lead - delay) }
                    was = flash
                }
                for j in jumps {
                    let off = times.map { j - $0 }.min { abs($0) < abs($1) }!
                    pushes += 1; if abs(off) > 0.05 { empty += 1 } else { late.append(off * 1000) }
                }
                for d in times where d > 15 && d < 33 { drums += 1; if jumps.contains(where: { abs($0 - d) < 0.05 }) { met += 1 } }
            }
            late.sort()
            expect(empty * 10 <= pushes && met * 10 >= drums * 9,
                   "skipping drums: \(met) of \(drums) push the light, \(empty) of \(pushes) pushes had no drum, typically \(Int(late[late.count / 2])) ms late")
        }
        // With no tempo at all the light must still travel at a musical pace.
        let lost = BeatClock()
        for i in 0...600 { lost.advance(to: Double(i) / 60, tempo: nil, lapBeats: 4, freeSpeed: nil) }
        expect(lost.laps > 4, "keeps circling without a tempo: \(String(format: "%.1f", lost.laps)) laps in 10 s")
        let hiss = Analyzer()
        run(hiss, BeatClock(), from: 0, to: 12) { _ in Float.random(in: -0.2...0.2) }
        expect(hiss.tempo == nil, "plain noise gives no BPM")
    }

    // Real spoken words at known times, laid over the drums and chords. Each one must turn the light, and drums alone must not.
    if wants(2) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tidelight-\(getpid())")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let names = ["love", "me", "now", "down", "way", "my", "heart", "run", "light", "sun", "stay", "time"]
        let jobs = names.map { w -> Process in
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            p.arguments = ["-o", folder.appendingPathComponent(w + ".wav").path, "--data-format=LEF32@48000", w]
            try? p.run(); return p
        }
        jobs.forEach { if $0.isRunning { $0.waitUntilExit() } }
        func level(_ x: ArraySlice<Float>) -> Float { (x.reduce(0) { $0 + $1 * $1 } / Float(max(x.count, 1))).squareRoot() }
        var words: [(sound: [Float], opens: Double)] = []       // and when its vowel opens
        for w in names {
            guard let f = try? AVAudioFile(forReading: folder.appendingPathComponent(w + ".wav")), f.length > 0,
                  let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
                  (try? f.read(into: b)) != nil, let p = b.floatChannelData?[0] else { continue }
            let all = Array(UnsafeBufferPointer(start: p, count: Int(b.frameLength))), top = all.map(abs).max() ?? 0
            guard top > 0, let from = all.firstIndex(where: { abs($0) > top * 0.06 }) else { continue }
            let x = all[from...].map { $0 / top * 0.35 }
            var l1: Float = 0, l2: Float = 0
            let vowel = x.map { v -> Float in l1 += 0.0385 * (v - l1); l2 += 0.279 * (v - l2); return l2 - l1 }
            let env = stride(from: 0, to: max(vowel.count - 960, 1), by: 240).map { level(vowel[$0..<min($0 + 960, vowel.count)]) }
            words.append((x, Double(env.firstIndex { $0 > env.max()! * 0.5 } ?? 0) * 0.005 + 0.01))
        }
        expect(words.count == names.count, "made \(words.count) of \(names.count) test words")

        func band(_ t: Double) -> Float {
            let chord = [220.0, 277, 330].map { q in (1...4).map { sin(2 * .pi * q * Double($0) * t) / Double($0) }.reduce(0, +) }.reduce(0, +)
            return song(t, 96) + Float(0.04 * chord)
        }
        var mix = (0..<48_000 * 30).map { band(Double($0) / 48_000) }
        var truth: [Double] = [], at = 1.0, n = 0
        while at < 20, !words.isEmpty {
            let w = words[(n * 5) % words.count], gap = [0.3, 0.45, 0.35, 0.6, 0.9][n % 5]
            let room = Int(gap * 48_000), start = Int(at * 48_000)
            for i in 0..<min(w.sound.count, room) { mix[start + i] += w.sound[i] * min(1, Float(room - i) / 960) }
            truth.append(at + w.opens); at += gap; n += 1
        }
        // The same words as a lyrics file would give them, but written a third of a second early.
        let sheet = Lyrics(lines: [Line(words: truth.map { Word(text: "la", start: $0 - 0.33) }, start: truth.first ?? 0, end: truth.last ?? 0)])!
        var aligner = WordAligner(), worded = BeatClock(), wordTurns: [Double] = [], wordCount = 0, lockedAt = 0.0, moments: [Double] = []
        let a = Analyzer(), c = BeatClock(), plain = BeatClock(), delay = 0.264
        a.singing = Singing(rate: rate)
        expect(a.singing != nil, "macOS voice isolation is available")
        var block = 0, count = 0, turns: [Double] = [], same = true, sungLaps = 0.0, startLaps = 0.0, startTurns = 0, sungTurns = 0, gaps = 0, mistaken = 0, quietLaps = 0.0, biggest = 0.0, was = 0.0
        for frame in 0..<(60 * 30 - 10) {
            let now = Double(frame) / 60
            while (block + 1) * 512 <= min(Int(now * 48_000), mix.count) {
                a.process(count: 512, rate: rate, now: Double((block + 1) * 512) / 48_000) { mix[block * 512 + $0] }
                block += 1
            }
            let h = a.heard(at: now, delay: delay)
            let f1 = c.advance(to: now, tempo: h.tempo, hit: h.hit, sung: h.sung, lapBeats: 4, freeSpeed: nil)
            let f2 = plain.advance(to: now, tempo: h.tempo, hit: h.hit, lapBeats: 4, freeSpeed: nil)
            if f1 != f2 { same = false }
            if frame % 15 == 0 { aligner.listen(a.recentSyllables, sheet.starts) { $0 } }
            let heardAt = now - delay + Analyzer.lead, begun = sheet.begun(at: heardAt - aligner.shift)
            worded.advance(to: now, tempo: h.tempo, hit: h.hit, sung: Sung(count: begun, voiced: sheet.sung(at: heardAt - aligner.shift), song: 1), lapBeats: 4, freeSpeed: nil)
            if aligner.settled, lockedAt == 0 { lockedAt = now }
            moments.append(heardAt)
            let k = h.sung?.count ?? 0
            if k > count { turns.append(now + Analyzer.lead - delay) }
            count = k
            if frame == 60 * 3 { startLaps = c.laps; startTurns = turns.count }
            if frame == 60 * 20 { sungLaps = c.laps - startLaps; sungTurns = turns.count - startTurns }
            if now > 3, now < 20 { if !c.singing { gaps += 1 } }
            if now > 23, c.singing { mistaken += 1 }
            if frame == 60 * 23 { quietLaps = c.laps }
            biggest = max(biggest, abs(c.speed - was) / 60); was = c.speed
        }
        let off = truth.compactMap { t in turns.map { $0 - t }.min { abs($0) < abs($1) } }
        let met = off.filter { abs($0) < 0.09 }, typical = met.map(abs).sorted()
        let stray = turns.filter { t in !truth.contains { abs($0 - t) < 0.09 } }.count
        expect(met.count * 10 >= truth.count * 9 && stray * 7 <= truth.count,
               "singing over a band: \(met.count) of \(truth.count) syllables turn the light, typically \(typical.isEmpty ? 999 : Int(typical[typical.count / 2] * 1000)) ms off, \(stray) stray")
        let want = Double(sungTurns) / 6
        expect(gaps < 60, "the beat stays off the ring during vocals: let in for \(gaps) of 1020 frames")
        expect(abs(sungLaps - want - 17 * BeatClock.glide) < want * 0.25, "each syllable is one step: \(String(format: "%.1f", sungLaps)) laps for \(sungTurns) syllables at 6 a lap")
        // About 22 drums and hats play in these last seven seconds; now and then one is taken for a voice.
        let alone = c.laps - quietLaps, beat = 96.0 / 60 / 4 * 6.8, fooled = turns.filter { $0 > 21 }.count
        expect(mistaken < 60, "drums alone aren't taken for singing: \(fooled) stray sounds, \(mistaken) of 410 frames")
        expect(alone > beat * 0.8 && alone < beat * 1.4, "with no vocals the beat turns the ring: \(String(format: "%.2f", alone)) laps, \(String(format: "%.2f", beat)) expected")
        expect(same, "the beat's glow is the same with and without singing")
        expect(biggest < 0.008, "syllable steps are smooth: largest jolt in one frame is \(String(format: "%.2f", biggest * 100))% of a lap")
        for m in moments {                           // the whole song again, with the timing it settled on
            let n = sheet.begun(at: m - aligner.shift)
            if n > wordCount { wordTurns.append(m) }
            wordCount = n
        }
        let late = wordTurns.map { t in truth.map { t - $0 }.min { abs($0) < abs($1) }! }.map(abs).sorted()
        expect(abs(aligner.shift - 0.33) < 0.05, "finds that the words are 330 ms early: \(Int(aligner.shift * 1000)) ms")
        expect(lockedAt > 0 && lockedAt < 20, "lines the words up after \(String(format: "%.0f", lockedAt)) s of a song")
        expect(late.count > 30 && late[late.count * 9 / 10] < 0.07, "each word turns the light as it's heard: 9 in 10 of \(late.count) within \(late.isEmpty ? 999 : Int(late[late.count * 9 / 10] * 1000)) ms")
        // Other sound formats must work too.
        for r in [Float(44_100), 96_000] {
            let s = Singing(rate: r); var fine = s != nil
            for i in 0..<20 where fine { fine = s?.listen([Float](repeating: 0.01, count: 471), now: Double(i) * 0.01) != nil }
            expect(fine, "voice isolation works at \(Int(r)) Hz")
        }
    }

    // With no vocals, every beat must be a glide you can see: fast on the beat, slow before the next, and never stuck.
    for bpm in [80.0, 104, 140] where wants(2) {
        let a = Analyzer(), c = BeatClock(), delay = 0.264
        var block = 0, from = 0.0, on = 0.0, off = 0.0, stuck = 0.0, still = 0.0
        for frame in 0..<(60 * 24) {
            let now = Double(frame) / 60
            while Double((block + 1) * 512) / 48_000 <= now {
                a.process(count: 512, rate: rate, now: Double((block + 1) * 512) / 48_000) { song(Double(block * 512 + $0) / 48_000, bpm) }
                block += 1
            }
            let h = a.heard(at: now, delay: delay)
            c.advance(to: now, tempo: h.tempo, hit: h.hit, sung: Sung(), lapBeats: 4, freeSpeed: nil)
            if frame == 60 * 12 { from = c.laps }
            guard now > 12 else { continue }
            let beat = ((now + Analyzer.lead - delay) * bpm / 60).truncatingRemainder(dividingBy: 1), length = 60 / bpm
            if beat * length > 0.02, beat * length < 0.16 { on += c.speed }
            if beat > 0.8 { off += c.speed * 0.14 / (0.2 * length) }
            still = c.speed < 0.08 ? still + 1 / 60 : 0; stuck = max(stuck, still)
        }
        let laps = c.laps - from, want = 12 * bpm / 60 / 4
        expect(abs(laps / want - 1.2) < 0.3, "\(Int(bpm)) BPM with no vocals: \(String(format: "%.1f", laps)) laps in 12 s, about \(String(format: "%.1f", want)) from the beats")
        expect(on > off * 1.7 && stuck < 0.3, "\(Int(bpm)) BPM: glides \(String(format: "%.1f", on / off)) times faster on the beat than before it, never stuck")
    }

    // Lyrics files, with made-up words.
    if wants(3) {
        let file = """
        version: '1.0'
        metadata:
          title: Harbor Lamp
        lines:
        - text: Don't dim the harbor
          start_ms: 1000
          end_ms: 2600
          words:
          - text: 'Don''t '
            start_ms: 1000
          - text: 'dim '
            start_ms: 1400
            end_ms: 1600
          - text: "the "
            start_ms: 1700
          - text: har
            start_ms: 1900
          - text: bor
            start_ms: 2200
        - text: ''
          start_ms: 2600
        - text: lamp
          start_ms: 5000
          end_ms: 7000
          words:
          - text: lamp
            start_ms: 5000
        plain: |
          - text: ignored
        """
        let l = Lyrics.read(file)
        expect(l?.lines.map { $0.words.map(\.text) } == [["Don't", "dim", "the", "harbor"], ["lamp"]] && l?.starts == [1, 1.4, 1.7, 1.9, 5], "reads word times, joining split words")
        expect(l?.begun(at: 0.9) == 0 && l?.begun(at: 1.9) == 4 && l?.begun(at: 99) == 5 && l?.sung(at: 3.5) == false && l?.sung(at: 6.5) == true, "knows which word is being sung, and when nobody is")
        expect(Lyrics.read("lines:\n- text: only a line\n  start_ms: 5") == nil && Lyrics.read("nonsense") == nil, "leaves songs without word times to the syllables")
        func record(_ title: String, _ artist: String, _ length: Double, _ timed: Bool = true) -> [String: Any] {
            ["trackName": title, "artistName": artist, "duration": length, "hasWordSync": timed, "lyricsfile": file]
        }
        let song = Track(title: "Harbor Lamp (feat. Nobody) - 2011 Remaster", artist: "The Buoys", length: 181, playing: true)
        func pick(_ r: [[String: Any]]) -> Bool { LyricsFinder.best([try! JSONSerialization.data(withJSONObject: r)], for: song) != nil }
        expect(pick([record("Harbor Lamp", "The Buoys & Co", 180)]) && !pick([record("Harbor Lamp", "The Buoys", 240)]) && !pick([record("Harbor Lamp", "Others", 181)])
               && !pick([record("Harbor Lamp Remix", "The Buoys", 181)]) && !pick([record("Harbor Lamp", "The Buoys", 181, false)]), "picks the right recording, not a remix, cover or other length")

        var clock = SongClock()
        for (i, jitter) in [0.0, 0.05, -0.04, 0.2, 0.01, -0.02].enumerated() { clock.note(30 + Double(i) * 2 + jitter, playing: true, at: 100 + Double(i) * 2) }
        expect(abs(clock.position(at: 111)! - 41) < 0.03, "song position stays steady through shaky readings")
        clock.note(90, playing: true, at: 112); let skipped = clock.position(at: 113)!
        clock.note(95, playing: false, at: 117)
        expect(abs(skipped - 91) < 0.01 && clock.position(at: 500) == 95, "follows a skip at once and holds while paused")

        // One step per word; a skip or a new song must not send the light spinning.
        let c = BeatClock(); var now = 0.0
        func go(_ seconds: Double, _ s: (Double) -> Sung) { for _ in 0..<Int(seconds * 60) { now += 1 / 60; c.advance(to: now, tempo: nil, sung: s(now), lapBeats: 4, freeSpeed: nil) } }
        go(3) { _ in Sung(count: 0, voiced: true, song: 1) }
        let l0 = c.laps; go(6) { Sung(count: Int(($0 - 3) * 2), voiced: true, song: 1) }; go(4) { _ in Sung(count: 12, voiced: true, song: 1) }; let moved = c.laps - l0      // the last word coasts to a stop
        expect(abs(moved - 12.0 / 6 - 10 * BeatClock.glide) < 0.25, "one step per word: \(String(format: "%.2f", moved)) laps for 12 words at 6 a lap")
        go(2) { _ in Sung(count: 12, voiced: true, song: 1) }
        let l1 = c.laps; go(1) { _ in Sung(count: 80, voiced: true, song: 1) }; go(1) { _ in Sung(count: 300, voiced: true, song: 2) }
        expect(c.laps - l1 < 0.2, "a skip or new song doesn't spin the light")
        let l2 = c.laps, f = { (t: Double) in Tempo(bpm: 120, lastBeat: (t * 2).rounded(.down) / 2) }
        for _ in 0..<240 { now += 1 / 60; c.advance(to: now, tempo: f(now), hit: Hit(count: Int(now * 2), strength: 1), sung: Sung(count: 300, song: 2), lapBeats: 4, freeSpeed: nil) }
        expect(c.laps - l2 > 1.2, "between verses the beat turns it: \(String(format: "%.1f", c.laps - l2)) laps in 4 s")
    }

    // Lyrics on stage.
    if wants(3) {
        let l = Lyrics.readLines("[ti:Harbor Lamp]\n[00:10.00] low tide tonight\n[00:13.50]\n[00:14.00] lamp is lit\n[00:40.00] goodnight")
        expect(l?.exact == false && l?.lines.count == 3 && l?.lines[0].start == 10 && l!.lines[0].words[2].start > 10.5 && l!.lines[0].words[2].start < 13.5, "spreads words across lines when only lines are timed")
        let song = l!, look = LyricLook(), size = CGSize(width: 1440, height: 900)
        expect(song.line(at: 5) == nil && song.line(at: 11) == 0 && song.line(at: 15) == 1 && song.line(at: 41) == 2, "finds the line being sung")
        expect(Stage.at(30, song, look, size: size).words.isEmpty && Stage.at(5, song, look, size: size).words.isEmpty, "clears the stage in long gaps")
        let sample = LyricsView.sample
        for style in LyricStyle.allCases {
            var k = look; k.style = style
            var right = 0, all = 0, jump = 0.0, inside = true
            for line in sample.lines { for w in line.words {
                all += 1
                let lit = Stage.at(w.start + 0.12, sample, k, size: size).words.max { $0.lit < $1.lit }
                if lit?.owner == w.text, lit!.lit > 0.9 { right += 1 }
            } }
            // Frame by frame, nothing visible may teleport.
            var before: [String: Placed] = [:]
            for f in 0..<540 {
                let whole = Stage.at(Double(f) / 60, sample, k, size: size), now = whole.words
                var seen: [String: Placed] = [:]
                for w in now where w.alpha > 0.2 {
                    let key = w.whole.isEmpty && w.id < 1000 ? w.text : "\(w.owner)|\(w.id)"
                    if seen[key] == nil { seen[key] = w }
                    let wall = style == .showreel && w.whole.isEmpty && w.flat && w.turn != 0      // rows of words that run off both sides on purpose
                    if w.alpha > 0.6, !wall, abs(w.at.x - 720) + w.width * w.scale / 2 > 725 { inside = false }
                }
                for (t, w) in seen where !["the", "hold", "on"].contains(t) && !["\")", "\"", "'"].contains(w.text) { if let b = before[t] {
                    // A camera may move fast, but only as far as its motion blur covers. The scene being thrown out is on its way to nothing.
                    if style.film, w.id < 20_000 + (sample.line(at: Double(f) / 60) ?? 0) * 100_000 { continue }
                    jump = max(jump, hypot(w.at.x - b.at.x - whole.smear.dx, w.at.y - b.at.y - whole.smear.dy))
                } }
                before = seen
            }
            expect(right == all && jump < 40 && inside, "\(style.rawValue): \(right) of \(all) words lit on time, moves at most \(Int(jump)) points a frame, stays on screen")
            let d = Drawing(Stage.at(sample.lines[1].words[4].start + 0.15, sample, k, size: size, beat: 0.5), k, beat: 0.5, detail: 192, now: true)
            let shot = Painter.shared?.snapshot(d, size, scale: 1, over: MTLClearColor(red: 0.11, green: 0.153, blue: 0.26, alpha: 1))
            expect(save(shot, "\(dir)/lyrics-\(style.rawValue).png"), "drew \(style.rawValue)")
        }
        let long = Lyrics(lines: [Line(words: (0..<22).map { Word(text: $0 % 5 == 0 ? "extraordinarily" : "waves", start: Double($0) * 0.2) }, start: 0, end: 5)])!
        let fits = LyricStyle.allCases.filter { st in var k = look; k.style = st; k.size = 120
            return Stage.at(4.5, long, k, size: size).words.allSatisfy { abs($0.at.x - 720) + $0.width * $0.scale / 2 < 760 } }
        expect(fits.count == LyricStyle.allCases.count, "very long lines at the largest size stay within the screen: \(fits.count) of \(LyricStyle.allCases.count) styles")

        expect(Set(LyricStyle.groups.flatMap(\.styles)) == Set(LyricStyle.allCases) && LyricStyle.groups.flatMap(\.styles).count == LyricStyle.allCases.count, "every style is in the menu once")
        let lost = Set(Icon.table.values).union(["sf:waveform", "sf:mappin.circle.fill", "sf:arrow.up", "sf:arrow.turn.up.right", "sf:arrow.turn.up.left"]).filter { Icon.picture($0, 20) == nil }
        expect(lost.isEmpty && Icon.of("Stars,") == "sf:star.fill" && Icon.of("dancin'") == "sf:figure.dance" && Icon.of("the") == nil, "every picture exists on this Mac\(lost.isEmpty ? "" : ": missing \(lost)")")
        for st in [LyricStyle.record, .rose] {
            var k = look; k.style = st
            let p = CGPoint(x: 600, y: 330), near = { (s: Stage) in s.marks.filter { hypot($0.from.x - p.x, $0.from.y - p.y) < 60 }.count }
            let calm = near(Stage.at(2, sample, k, size: size)), parted = near(Stage.at(2, sample, k, size: size, pointer: p))
            expect(calm > 5 && parted == 0, "\(st.rawValue): dots part around the pointer (\(calm) near it before, \(parted) after)")
        }
        expect(MemoryLayout<Quad>.stride == 80, "the app and the shader agree on what a drawn item looks like")
        do {
            var k = look; k.style = .flow
            let wait = Lyrics(lines: [Line(words: [Word(text: "harbor", start: 6), Word(text: "lamp", start: 6.4)], start: 6, end: 7),
                                      Line(words: [Word(text: "glow", start: 20), Word(text: "tonight", start: 22)], start: 20, end: 23)])!
            func dots(_ t: Double) -> Double { Stage.at(t, wait, k, size: size).marks.map(\.alpha).max() ?? 0 }
            expect(dots(3) > 0.8 && dots(6.8) < 0.1 && dots(17) > 0.8 && dots(21) < 0.1 && !Stage.at(14, wait, k, size: size).words.isEmpty, "Flow shows waiting dots in breaks and keeps the lines in view")
            // Every item must move and fade smoothly from frame to frame, through breaks and line changes.
            var before: [Int: Placed] = [:], jump = 0.0, flash = 0.0
            for f in 0..<1500 {
                var seen: [Int: Placed] = [:]
                for w in Stage.at(Double(f) / 60, wait, k, size: size).words where w.whole.isEmpty { seen[w.id] = w }
                for (id, w) in seen { if let b = before[id] { jump = max(jump, hypot(w.at.x - b.at.x, w.at.y - b.at.y)); flash = max(flash, abs(w.alpha - b.alpha)) } }
                before = seen
            }
            expect(jump < 14 && flash < 0.12, "Flow glides: at most \(String(format: "%.1f", jump)) points and \(Int(flash * 100))% brightness a frame")
            for (n, t) in [(1, 3.1), (2, 4.6)] { _ = save(Painter.shared?.snapshot(Drawing(Stage.at(t, sample, k, size: size, beat: 0.4), k, beat: 0.4, detail: 320, now: true), size, scale: 2, over: MTLClearColor(red: 0.11, green: 0.153, blue: 0.26, alpha: 1)), "\(dir)/flow-\(n).png") }
            _ = save(Painter.shared?.snapshot(Drawing(Stage.at(22.9, wait, k, size: size, beat: 0.4), k, beat: 0.4, detail: 320, now: true), size, scale: 2, over: MTLClearColor(red: 0.11, green: 0.153, blue: 0.26, alpha: 1)), "\(dir)/flow-held.png")
            _ = save(Painter.shared?.snapshot(Drawing(Stage.at(16, wait, k, size: size, beat: 0.4), k, beat: 0.4, detail: 320, now: true), size, scale: 2, over: MTLClearColor(red: 0.11, green: 0.153, blue: 0.26, alpha: 1)), "\(dir)/flow-rest.png")
        }
        do {
            // Rapid words must blend into one move; a column that starts over for each word would snap.
            let rap = Lyrics(lines: [Line(words: (0..<16).map { Word(text: "w\($0)a", start: 1 + Double($0) * 0.11) }, start: 1, end: 3)])!
            for st in [LyricStyle.stack, .lens, .glide] {
                var k = look; k.style = st
                var before: [String: Placed] = [:], jump = 0.0, flash = 0.0
                for f in 0..<240 {
                    var seen: [String: Placed] = [:]
                    for w in Stage.at(0.5 + Double(f) / 60, rap, k, size: size).words where !w.text.hasPrefix("sf:") { seen["\(w.owner)|\(w.id)"] = w }
                    for (id, w) in seen { if let b = before[id] { jump = max(jump, hypot(w.at.x - b.at.x, w.at.y - b.at.y)); flash = max(flash, abs(w.alpha - b.alpha)) } }
                    before = seen
                }
                expect(jump < 24 && flash < 0.25, "\(st.rawValue) stays smooth through nine words a second: \(String(format: "%.1f", jump)) points, \(Int(flash * 100))% a frame")
            }
            let reel = Lyrics(lines: [Line(words: [Word(text: "low", start: 0.5), Word(text: "tide", start: 0.8), Word(text: "tonight", start: 1.1), Word(text: "harbor", start: 1.7), Word(text: "lamp", start: 2.05)], start: 0.5, end: 2.6)])!
            for (st, from) in [(LyricStyle.glide, 1.0), (.lensIcons, 0.95), (.stack, 0.95)] {
                var k = look; k.style = st; k.size = 84
                for f in 0..<28 {
                    let small = CGSize(width: 900, height: 360); k.size = 150
                    _ = save(Painter.shared?.snapshot(Drawing(Stage.at(from + Double(f) / 30, reel, k, size: small, beat: 0.4), k, beat: 0.4, detail: 320, now: true), small, scale: 1, over: MTLClearColor(red: 0.03, green: 0.035, blue: 0.05, alpha: 1)), "\(dir)/motion-\(st.rawValue)-\(String(format: "%02d", f)).png")
                }
            }
        }
        // Cover art and the lock screen.
        expect(CoverFinder.allowed("https://i.scdn.co/image/ab") != nil && CoverFinder.allowed("http://i.scdn.co/a") == nil && CoverFinder.allowed("https://example.com/i.scdn.co") == nil, "covers only come from Spotify's picture servers")
        let two = CoverFinder.sizes("https://i.scdn.co/image/ab67616d0000b273fe9d"), one = CoverFinder.sizes("https://i.scdn.co/image/zz")
        expect(two.map(\.absoluteString) == ["https://i.scdn.co/image/ab67616d000082c1fe9d", "https://i.scdn.co/image/ab67616d0000b273fe9d"] && one.count == 1 && CoverFinder.sizes("https://example.com/image/ab67616d0000b273fe").isEmpty, "asks for the full-size cover first")
        expect(CoverFinder.unhex("«data tdtaFFD80a»") == Data([0xFF, 0xD8, 0x0A]) && CoverFinder.unhex("missing value") == nil, "reads a cover from Music")
        expect(Player.parse("1\n200000\n5000\nHarbor\nNobody\nhttps://i.scdn.co/x")?.art == "https://i.scdn.co/x" && Player.parse("1\n200000\n5000\nHarbor\nNobody")?.art == "", "reads the cover's address when there is one")
        // A cover that is warm at the top and cool at the bottom, so an upside-down one would show.
        let paper = CGContext(data: nil, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for y in 0..<300 { let f = Double(y) / 299; paper.setFillColor(CGColor(red: 0.1 + 0.9 * f, green: 0.35, blue: 0.75 - 0.5 * f, alpha: 1)); paper.fill(CGRect(x: 0, y: y, width: 300, height: 1)) }
        paper.setFillColor(CGColor(red: 1, green: 0.85, blue: 0.6, alpha: 1)); paper.fillEllipse(in: CGRect(x: 170, y: 175, width: 80, height: 80))
        if let art = paper.makeImage(), let pic = CoverFinder.texture(art) {
            let c = Cover(key: "a", picture: pic, title: "Harbor Lamp and Other Very Long Song Names", artist: "The Made-Up Band"), place = CoverFinder.layout(size, words: true)
            for (name, st) in [("words", LyricStyle.reveal), ("messages", .messages), ("alone", .subtitle)] {
                var k = look; k.style = st; k.size = 76
                var d = Drawing(Stage.at(sample.lines[1].words[4].start + 0.15, sample, k, size: place.words.size), k, beat: 0.4, detail: 192, now: true); d.shift(place.words.minX, place.words.minY)
                let all = Drawing.locked(c, name == "alone" ? nil : d, k, size, detail: 192, now: true)
                if name == "words", let px = Painter.shared?.snapshot(all, size, scale: 1)?.dataProvider?.data as Data? {
                    func red(_ y: Double) -> Int { Int(px[(Int(place.cover.minY + place.cover.height * y) * 1440 + Int(place.cover.minX + 40)) * 4 + 2]) }
                    expect(red(0.1) > 200 && red(0.9) < 80, "the cover is the right way up")
                }
                expect(!place.cover.intersects(place.words) && save(Painter.shared?.snapshot(all, size, scale: 1, over: MTLClearColor(red: 0.11, green: 0.153, blue: 0.26, alpha: 1)), "\(dir)/lock-\(name).png"), "drew the lock screen: \(name)")
            }
            // The full-screen backgrounds, as the lock screen shows them.
            let back = Backdrop(), dark = CGSize(width: 1440, height: 900)
            for (name, kind, n) in [("cover", Backdrop.Kind.cover, -1), ("code", .page, 0), ("code-large", .page, 1), ("code-change", .page, 2)] {
                back.show(kind, 1, size: dark, scale: 1, art: CoverFinder.art(art), still: true, time: Date(timeIntervalSince1970: 1_800_000_000), hinting: 1)
                var k = look; k.style = .code; k.size = 58; k.y = 0.6; k.highlight = CoverFinder.tone(art)
                let words = n < 0 ? Drawing.locked(c, nil, k, dark, detail: 192, now: true) : Drawing(Stage.at(sample.lines[n].words.last!.start + 0.1, sample, k, size: dark), k, beat: 0, detail: 320, now: true)
                let g = CGContext(data: nil, width: 1440, height: 900, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                back.root.layoutIfNeeded(); back.root.sublayers?.forEach { $0.displayIfNeeded() }; back.root.render(in: g)
                let px = g.makeImage()!.dataProvider!.data! as Data, solid = stride(from: 3, to: px.count, by: 4 * 997).allSatisfy { px[$0] == 255 }
                if let w = Painter.shared?.snapshot(words, dark, scale: 1) { g.draw(w, in: CGRect(origin: .zero, size: dark)) }
                back.face.layoutIfNeeded(); back.face.sublayers?.forEach { $0.displayIfNeeded() }; back.face.render(in: g)
                expect(solid && save(g.makeImage(), "\(dir)/back-\(name).png"), "the background fills the whole lock screen: \(name)")
            }
        } else { expect(false, "made a test cover") }
        do {
            // The background must be out of the way of the password field almost at once, and stay away while someone is there.
            var v = 1.0, steps = 0; while v > 0 { v = Backdrop.veil(v, untouched: 0.1, locked: 20, wanted: true, dt: 1 / 60); steps += 1 }
            expect(steps <= 13 && Backdrop.veil(0, untouched: 7.9, locked: 20, wanted: true, dt: 0.1) == 0 && Backdrop.veil(0, untouched: 9, locked: 20, wanted: true, dt: 0.1) > 0 && Backdrop.veil(1, untouched: 99, locked: 99, wanted: false, dt: 0.1) < 1, "the lock screen clears \(steps) frames after a touch")
            // Locking takes a key press, which must not hold the background back; the next touch must clear it.
            var up = 0.0, at = 0.0; while up < 1, at < 5 { at += 1 / 60; up = Backdrop.veil(up, untouched: max(0, at - 0.2), locked: at, wanted: true, dt: 1 / 60) }
            expect(at < 0.6 && Backdrop.veil(1, untouched: 0, locked: 1.5, wanted: true, dt: 0.1) < 1, "the background is up \(String(format: "%.1f", at)) s after locking")
            let gone = Backdrop.untouched(); expect(gone.moving >= 0 && gone.moving <= gone.signing, "knows how long the Mac has been left alone")
            // Every full-screen scene, as it looks on a whole screen.
            let texts = ["low tide and the lights come home", "every little wave knows your name", "hold on until morning", "harbor glow tonight", "we left the lamp on by the door", "sing it to the water", "nobody sleeps before the sun", "paper boats along the wall", "call me when you get there", "one more light on the bay"]
            var at0 = 0.5, made: [Line] = []
            for text in texts { var l = Line(start: at0); for w in text.split(separator: " ") { l.words.append(Word(text: String(w), start: at0)); at0 += 0.2 + Double(w.count) * 0.04 }; l.end = at0; at0 += 0.4; made.append(l) }
            let song = Lyrics(lines: made)!, wide = CGSize(width: 1720, height: 720)
            for st in LyricStyle.allCases where st.film {
                var k = look; k.style = st; k.size = 58; k.y = 0.6
                // Behind the lyrics nothing may be readable, except the program in Code: every other word on screen is the song's, or one of the few marks that hold it.
                let sung = Set(song.lines.flatMap { $0.words.map(\.text) }), stray = Set((0..<540).flatMap { Stage.at(Double($0) / 30, song, k, size: size).words.map(\.text) }).filter { t in
                    let t = t.hasPrefix("ol:") ? String(t.dropFirst(3)) : t; return t.count > 1 && !t.hasPrefix("sf:") && !sung.contains(t) && !sung.contains { $0.uppercased() == t } && !sung.contains(t.trimmingCharacters(in: .punctuationCharacters)) && !(Film.marks + ["('", "')"]).contains(t) && !(st == .code && Code.tokens.contains(t)) }
                expect(stray.isEmpty, "\(st.rawValue) shows no text but the lyrics\(st == .code ? " and its program" : "")\(stray.isEmpty ? "" : ": \(stray.sorted().prefix(6))")")
                func shoot(_ t: Double, _ name: String, _ size: CGSize = CGSize(width: 1440, height: 900)) -> Bool {
                    let s = Stage.at(t, song, k, size: size, beat: 0.3), m = s.mood ?? SIMD4(0.3, 0.3, 0.3, 1)
                    if let p = s.paper { return save(Painter.shared?.snapshot(Drawing(s, k, beat: 0.3, detail: 320, now: true), size, scale: 1, over: MTLClearColor(red: Double(p.x), green: Double(p.y), blue: Double(p.z), alpha: 1)), "\(dir)/film-\(st.rawValue)-\(name).png") }
                    return save(Painter.shared?.snapshot(Drawing(s, k, beat: 0.3, detail: 320, now: true), size, scale: 1, over: MTLClearColor(red: Double(0.05 + m.x * 0.2), green: Double(0.035 + m.y * 0.2), blue: Double(0.04 + m.z * 0.2), alpha: 1)), "\(dir)/film-\(st.rawValue)-\(name).png")
                }
                for n in 0..<(st == .code ? 7 : st == .showreel ? min(10, song.lines.count) : 3) { let l = song.lines[n]; expect(shoot(l.words[l.words.count / 2 + 1 < l.words.count ? l.words.count / 2 + 1 : l.words.count - 1].start + 0.16, "\(n)"), "drew \(st.rawValue), scene \(n + 1)") }
                _ = shoot(song.lines[1].words[3].start + 0.16, "wide", wide)
                for f in 0..<12 { _ = shoot(song.enters(3) - 0.04 + Double(f) / 40, "cut\(String(format: "%02d", f))", CGSize(width: 720, height: 450)) }
                let began = CFAbsoluteTimeGetCurrent(); var most = 0
                for f in 0..<300 { let s = Stage.at(Double(f) / 30, song, k, size: wide, beat: 0.3); most = max(most, Drawing(s, k, beat: 0.3, detail: 320).quads.count) }
                let cost = (CFAbsoluteTimeGetCurrent() - began) / 300 * 1000
                // The heaviest moments, scene cuts with motion blur, drawn at the size of a 34-inch display.
                let huge = CGSize(width: 3440, height: 1440); var times: [Double] = []
                for f in 0..<12 {
                    let d = Drawing(Stage.at(song.enters(3) + Double(f) / 60, song, k, size: huge, beat: 0.3), k, beat: 0.3, detail: 320, now: true), from = CFAbsoluteTimeGetCurrent()
                    _ = Painter.shared?.snapshot(d, huge, scale: 1); times.append((CFAbsoluteTimeGetCurrent() - from) * 1000)
                }
                print("NOTE \(st.rawValue) at 3440x1440, copying the picture out included: \(String(format: "%.1f", times.sorted()[6])) ms usual, \(String(format: "%.1f", times.max()!)) ms most")
                expect(cost < 6 && most < 10000, "\(st.rawValue) takes \(String(format: "%.1f", cost)) ms a frame to lay out, \(most) items at most")
            }
            do {
                // The very large views must still show a long word whole.
                let long = Lyrics(lines: (0..<4).map { n in Line(words: [Word(text: "so", start: Double(n) * 4 + 1), Word(text: "extraordinarily", start: Double(n) * 4 + 2)], start: Double(n) * 4 + 1, end: Double(n) * 4 + 4.5) })!
                var k = look; k.style = .code; k.size = 58; k.y = 0.6
                for n in [1, 3] {
                    let w = Stage.at(Double(n) * 4 + 3.6, long, k, size: size).words.filter { $0.whole == "extraordinarily" }
                    expect(w.count == 15 && w.allSatisfy { $0.at.x - $0.width * $0.scale / 2 > 0 && $0.at.x + $0.width * $0.scale / 2 < 1440 }, "Code shows all of a long word, view \(n + 1)")
                }
            }
            do {
                // The program is real, and its words, drawn ahead for a line and the next, leave room for the lyrics' own.
                expect(Code.rows.count == Code.depth.count && Code.lines.enumerated().allSatisfy { n, l in Code.rows[n].map(\.text).joined() == l.filter { $0 != " " } }, "Code's program is shown whole, \(Code.rows.count) rows")
                Ink.tidy(CACurrentMediaTime() + 30); var k = look; k.font = "Code"; let from = CFAbsoluteTimeGetCurrent()
                for w in Set(Code.near(6) + Code.near(7)) { _ = Ink.of(w, k, 192, now: true) }
                expect(Ink.held < 60_000_000, "Code's program takes \(Ink.held / 1_000_000) MB of pictures, made in \(Int((CFAbsoluteTimeGetCurrent() - from) * 1000)) ms")
            }
            for st in LyricStyle.allCases where st.film {
                var k = look; k.style = st; k.full = false; k.y = 0.8
                let card = Stage.at(sample.lines[0].words[4].start, sample, k, size: size), r = card.panes[0]
                expect(card.panes.allSatisfy { abs($0.at.x - r.at.x) + $0.size.width / 2 <= r.size.width / 2 + 1 && abs($0.at.y - r.at.y) <= r.size.height / 2 }, "on the desktop, \(st.rawValue) stays inside its card")
                _ = save(Painter.shared?.snapshot(Drawing(card, k, beat: 0, detail: 192, now: true), size, scale: 1, over: MTLClearColor(red: 0.11, green: 0.153, blue: 0.26, alpha: 1)), "\(dir)/card-\(st.rawValue).png")
            }
            var k = look; k.style = .code; k.full = false; k.y = 0.8
            let card = Stage.at(sample.lines[0].words[4].start, sample, k, size: size), r = card.panes[0]
            expect(r.size.width < 800 && r.at.y + r.size.height / 2 <= 900 && card.words.allSatisfy { abs($0.at.x - r.at.x) <= r.size.width / 2 && abs($0.at.y - r.at.y) <= r.size.height / 2 }, "on the desktop, Code keeps to a card")
            _ = save(Painter.shared?.snapshot(Drawing(card, k, beat: 0, detail: 192, now: true), size, scale: 1, over: MTLClearColor(red: 0.11, green: 0.153, blue: 0.26, alpha: 1)), "\(dir)/code-card.png")
        }

        let shades: [UInt32] = [0x1A1AB4, 0x000000, 0xFF0000, 0x3358FF, 0x0E9F78, 0xFFD166]
        expect(shades.allSatisfy { let c = LyricLook.readable(Color(hex: $0).rgb); return 0.3 * c.x + 0.59 * c.y + 0.11 * c.z > 0.6 }, "dark light colors are lightened until lyrics can be read")

        let suite = "tidelight.lyrics.test.\(getpid())", d = UserDefaults(suiteName: suite)!; d.removePersistentDomain(forName: suite)
        let a = Settings(store: d)
        a.lyricStyle = .stars; a.lyricFont = "Futura"; a.lyricSize = 80; a.lyricSpot = "Top"; a.lyricText = Color(hex: 0x112233); a.lyricEffect = .pop; a.lyricBackdrop = 0.4; a.lyricTiming = 120; a.section = "Lyrics"; a.lockScreen = false
        let b = Settings(store: d)
        expect(b.lyricLook == a.lyricLook && b.lyricStyle == .stars && b.lyricSpot == "Top" && b.lyricTiming == 120 && b.section == "Lyrics" && !b.lockScreen, "remembers the lyrics settings")
        b.lyricStyle = .glide; expect(b.lyricLook.style == b.screenStyle && b.screenStyle != .glide, "the lock screen's style leaves the window's alone")
        do {
            let name = "tidelight.colors", old = UserDefaults(suiteName: name)!; old.removePersistentDomain(forName: name)
            let fresh = Settings(store: old).lyricColor; old.set(false, forKey: "lyricMatch"); let own = Settings(store: old).lyricColor
            expect(fresh == "Cover" && own == "Custom", "colors chosen in an earlier version are kept"); old.removePersistentDomain(forName: name)
        }
        b.lyricSpot = "Middle"; b.screenStyle = .subtitle; let low = b.lyricSpot; b.screenStyle = .reveal
        expect(low == "Bottom" && b.lyricSpot == "Middle", "subtitles sit at the bottom, other styles in the middle")
        d.removePersistentDomain(forName: suite)
    }

    if wants(1) {
        // Updates.
        expect(Updates.newer("0.10", than: "0.9") && Updates.newer("1.0.1", than: "1.0") && !Updates.newer("1.0", than: "1") && !Updates.newer("0.2", than: "0.3") && !Updates.newer("latest", than: "0.1"), "knows which version is newer")
        func news(_ link: String, _ tag: String = "v0.3") -> Data { Data(#"{"tag_name":"\#(tag)","assets":[{"name":"Wams.dmg","browser_download_url":"x"},{"name":"Wams.zip","browser_download_url":"\#(link)"}]}"#.utf8) }
        let home = "https://github.com/someone/wams/releases/download/v0.3/Wams.zip"
        expect(Updates.release(news(home), repo: "someone/wams")?.version == "0.3" && Updates.release(news(home.replacingOccurrences(of: "https", with: "http")), repo: "someone/wams") == nil
               && Updates.release(news(home), repo: "other/wams") == nil && Updates.release(news("https://github.com.evil.example/someone/wams/releases/download/v0.3/Wams.zip"), repo: "someone/wams") == nil
               && Updates.release(news(home, "beta"), repo: "someone/wams") == nil && Updates.release(Data("no".utf8), repo: "someone/wams") == nil, "takes updates only from its own releases page")
        expect(!Updates.sameMaker(URL(fileURLWithPath: "/System/Applications/Calculator.app")) && !Updates(store: UserDefaults(), repo: "").available, "refuses another maker's app, and never looks without a repo")
    }
    if wants(2) {
        // Hindi, Tamil and Telugu. These lines were written for this check.
        let told: [(String, [String])] = [("Hindi", ["समुंदर की लहरें घर लौट आईं", "हर छोटी लहर तेरा नाम जानती है", "ज़िन्दगी भर साथ रहना, प्यार"]),
            ("Tamil", ["கடல் அலைகள் வீடு திரும்பின", "ஒவ்வொரு அலையும் உன் பெயர் அறியும்", "ஸ்ரீ தேவி காத்திரு kaadhal நீ"]),
            ("Telugu", ["సముద్రపు అలలు ఇంటికి చేరాయి", "ప్రతి చిన్న అలకు నీ పేరు తెలుసు", "స్త్రీ ప్రేమించు వరకు నాతో ఉండు"])]
        expect("क्षमा".letters == ["क्ष", "मा"] && "ஸ்ரீ".letters == ["ஸ்ரீ"] && "க்ஷேத்ரம்".letters == ["க்ஷே", "த்", "ர", "ம்"] && "స్త్రీ".letters.count == 1 && "நம்ம".letters == ["ந", "ம்", "ம"] && "harbor".letters.count == 6, "letters that melt together are never cut apart")
        expect("प्यार".parts.count == 1 && "ప్రేమ".parts.count == 2 && Script.of("नज़रें मिलते baby") == .hindi && Script.of("hello") == nil && Script.of("oh baby காதல் come on") == nil, "knows which script a line is in")
        // A word takes as long as its syllables, whatever it is written in.
        for (a, b) in [("ज़िन्दगी", "zindagi"), ("காதல்", "kaadhal"), ("ప్రేమించు", "preminchu"), ("சொல்லவா", "sollavaa"), ("तुम्हारी", "tumhaari")] { let k = a.weight / b.weight; expect(k > 0.7 && k < 1.35, "\(b) is given the same time in its own script: \(Int(k * 100))%") }
        let timed = Lyrics.readLines("[00:10.00]मेरे दिल की ज़िन्दगी\n[00:20.00]mere dil ki zindagi\n[00:30.00]x")!, l0 = timed.lines[0], l1 = timed.lines[1]
        expect(abs((l0.end - l0.start) - (l1.end - l1.start)) < 0.5, "a Hindi line lasts as long as the same line in English letters: \(String(format: "%.1f and %.1f", l0.end - l0.start, l1.end - l1.start)) s")
        // The same film song in two languages, both 221 seconds long.
        func record(_ artist: String, _ text: String, _ long: Double = 221) -> [String: Any] { ["trackName": "Harbor (From \"Low Tide\")", "artistName": artist, "duration": long, "hasWordSync": false, "syncedLyrics": "[00:01.00]\(text)"] }
        let film = Track(title: "Harbor - From \"Low Tide\"", artist: "The Composer", length: 221, playing: true), replies = [try! JSONSerialization.data(withJSONObject: [record("Singer A", told[1].1[0]), record("Singer B", told[2].1[0]), record("Singer B", told[2].1[1]), record("Someone", "low tide and the lights"), record("Singer C", told[0].1[0], 226)])]
        func got(_ script: String, _ anyone: Bool = true) -> Script? { LyricsFinder.best(replies, for: film, script: script, anyone: anyone).flatMap { Script.of($0.lines[0].words.map(\.text).joined(separator: " ")) } }
        expect(got("Tamil") == .tamil && got("Telugu") == .telugu && got("Hindi") == nil && got(Script.original) == .telugu && got(Script.original, false) == nil && got(Script.english) == nil, "finds the right language of a film song, even filed under its singer")
        // One record can hold its word times in English letters and its lines in Hindi.
        let both: [String: Any] = ["trackName": "Harbor", "artistName": "The Composer", "duration": 221, "hasWordSync": true, "syncedLyrics": "[00:01.00]\(told[0].1[0])", "lyricsfile": "lines:\n- text: samundar\n  start_ms: 1000\n  end_ms: 2000\n  words:\n  - text: samundar\n    start_ms: 1000"], two = [try! JSONSerialization.data(withJSONObject: both)]
        let inHindi = LyricsFinder.best(two, for: film, script: "Hindi"), inEnglish = LyricsFinder.best(two, for: film, script: Script.english)
        expect(inHindi?.lines[0].words[0].text == "समुंदर" && inEnglish?.lines[0].words[0].text == "samundar" && inEnglish?.exact == true, "shows the copy that is in the language asked for")
        let size = CGSize(width: 1440, height: 900)
        for (name, texts) in told {
            var at = 0.6, made: [Line] = []
            for x in texts { var l = Line(start: at); for w in x.split(separator: " ") { l.words.append(Word(text: String(w), start: at)); at += 0.15 + w.description.weight * 0.055 }; l.end = at; at += 0.7; made.append(l) }
            let song = Lyrics(lines: made)!; var bad: [String] = [], slow = 0.0
            for style in LyricStyle.allCases {
                var k = LyricLook(); k.style = style; k.size = 58; k.y = style.film ? 0.6 : 0.5
                var out = 0, shown = Set<Int>()
                for f in 0..<150 {
                    let t = Double(f) / 15, from = CFAbsoluteTimeGetCurrent(), st = Stage.at(t, song, k, size: size, beat: 0.3); slow = max(slow, f > 10 ? CFAbsoluteTimeGetCurrent() - from : 0)
                    for w in st.words where w.alpha > 0.6 && !(style == .showreel && w.whole.isEmpty) && abs(w.at.x - 720) + w.width * w.scale / 2 > 728 { out += 1 }
                    if let n = song.line(at: t), st.words.contains(where: { $0.lit > 0.5 }) { shown.insert(n) }
                }
                if out > 0 || shown.count < 3 { bad.append("\(style.rawValue) (\(out) past the edge, \(shown.count) lines)") }
                let s = Stage.at(song.lines[1].words[3].start + 0.2, song, k, size: size, beat: 0.3), p = s.paper ?? SIMD4(0.1, 0.1, 0.14, 1)
                _ = save(Painter.shared?.snapshot(Drawing(s, k, beat: 0.3, detail: 192, now: true, backing: .solid), size, scale: 0.4, over: MTLClearColor(red: Double(p.x), green: Double(p.y), blue: Double(p.z), alpha: 1)), "\(dir)/lang-\(name)-\(style.rawValue).png")
            }
            expect(bad.isEmpty, "\(name) lyrics fit every style\(bad.isEmpty ? "" : ": " + bad.joined(separator: ", "))"); print("NOTE \(name): slowest frame to lay out \(String(format: "%.1f", slow * 1000)) ms")
        }
        // Words in two scripts stand on the same line.
        let k = LyricLook(), a = Ink.of("home", k, 192, now: true)!, b = Ink.of("காதல்", k, 192, now: true)!, c = Ink.of("ప్రేమ", k, 192, now: true)!
        expect(a.base > 0 && abs(a.base - b.base) < 0.5 && abs(a.base - c.base) < 0.5, "English, Tamil and Telugu words share a baseline")
    }

    guard wants(4) else { return ok }
    guard let r = GlowRenderer() else { print("FAIL no renderer"); return false }
    var u = Uniforms()
    u.thickness = 9; u.phase = 0.2; u.size = SIMD2(1440, 900); u.time = 3; u.brightness = 0.85
    for (i, p) in Palette.all.enumerated() {
        u.low = p.low.rgb; u.high = p.high.rgb
        u.levels = i == 0 ? SIMD4() : SIMD4(0.9, 0.6, 0.8, 0.8)
        expect(save(r.snapshot(u), "\(dir)/glow\(i).png"), "drew \(p.id)")
    }

    // Opacity of the neon itself at the middle of the top, right, bottom and left edges.
    func sides() -> [CGFloat] {
        guard let img = r.snapshot(u) else { return [0, 0, 0, 0] }
        let rep = NSBitmapImageRep(cgImage: img)
        return [(720, 2), (1437, 450), (720, 897), (2, 450)].map { rep.colorAt(x: $0.0, y: $0.1)?.alphaComponent ?? 0 }
    }
    // Over one lap every side must get the same light, and never go fully dark.
    for (name, levels) in [("quiet", SIMD4<Float>()), ("loud", SIMD4<Float>(1, 0.6, 0, 1))] {
        u.levels = levels
        var total: [CGFloat] = [0, 0, 0, 0], faintest: CGFloat = 1
        for step in 0..<20 {
            u.phase = Float(step) / 20; u.time = Float(step) * 0.4
            let a = sides()
            for i in 0..<4 { total[i] += a[i] / 20 }
            faintest = min(faintest, a.min()!)
        }
        let even = total.min()! / max(total.max()!, 0.001)
        expect(even > 0.85 && faintest > 0.06, "\(name) ring is even over a lap (\(Int(even * 100))%), faintest moment \(Int(faintest * 100))% opaque")
    }
    // The crest must visit top, right, bottom, left in that order, in one color too.
    u.levels = SIMD4(); u.high = u.low
    for (i, at) in [Float(0.154), 0.404, 0.654, 0.904].enumerated() {
        u.phase = at
        let a = sides(), far = a[(i + 2) % 4], next = a[(i + 1) % 4]
        expect(a[i] == a.max()! && a[i] > 0.8 && far < 0.3 && next < 0.3, "sweep reaches side \(i + 1) of 4: \(Int(a[i] * 100))%, against \(Int(next * 100))% ahead of it and \(Int(far * 100))% across")
        _ = save(r.snapshot(u), "\(dir)/lap\(i).png")
    }

    // Counterclockwise must visit left, bottom, right, top instead.
    u.rush = -1
    var order: [Int] = []
    for at in [Float(0.096), 0.346, 0.596, 0.846] { u.phase = at; let a = sides(); order.append(a.firstIndex(of: a.max()!)!) }
    expect(order == [3, 2, 1, 0], "counterclockwise runs left, bottom, right, top")
    u.rush = 1

    // No visible lines: brightness may bend but never kink, in the corners or where the color meets the glow.
    u.levels = SIMD4(0.8, 0.5, 0, 0.6); u.reach = 47; u.brightness = 1; u.thickness = 9
    var crease = 0.0, edge = 0.0, head = 0.0, step_ = 1.0
    for step in 0..<8 {
        u.phase = Float(step) / 8 + 0.03; u.time = Float(step)
        guard let img = r.snapshot(u) else { break }
        let rep = NSBitmapImageRep(cgImage: img)
        func a(_ x: Int, _ y: Int) -> Double {              // small average, to see past the dither
            var sum = 0.0
            for i in -1...1 { for j in -1...1 { sum += Double(rep.colorAt(x: x + i, y: y + j)?.alphaComponent ?? 0) } }
            return sum / 9
        }
        for c in stride(from: 60, through: 120, by: 10) {   // step across each corner's diagonal
            for (x, y, m) in [(c, c, 1), (1439 - c, c, -1), (c, 899 - c, -1), (1439 - c, 899 - c, 1)] {
                crease = max(crease, abs(a(x - 6, y + 6 * m) - 2 * a(x, y) + a(x + 6, y - 6 * m)))
            }
        }
        for depth in [45, 60] {                         // step along the top and bottom, over the bright head
            for x in stride(from: 150, to: 1290, by: 3) {
                for y in [depth, 899 - depth] { head = max(head, abs(a(x - 6, y) - 2 * a(x, y) + a(x + 6, y))) }
            }
        }
        // The tube has one clean edge. Past it, the glow must only fade: no second line, no bump.
        let row = (2..<130).map { a($0, 450) }
        let rim = (0..<60).max { row[$0] - row[$0 + 3] < row[$1] - row[$1 + 3] }! + 5
        for x in rim..<120 { edge = max(edge, row[x] - row[x - 1], abs(row[x - 4] - 2 * row[x] + row[x + 4]) - (x < rim + 6 ? 1 : 0)) }
        step_ = min(step_, (row[max(0, rim - 7)] - row[rim]) / max(row[max(0, rim - 7)], 0.001))
        if step == 5 { _ = save(img, "\(dir)/corner.png") }
    }
    u.levels = SIMD4()                                      // and right up against the neon, when it is calm
    for step in 0..<8 {
        u.phase = Float(step) / 8 + 0.03; u.time = Float(step)
        guard let img = r.snapshot(u) else { break }
        let rep = NSBitmapImageRep(cgImage: img)
        func v(_ x: Int, _ y: Int) -> Double { Double(rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) }
        for c in 36...60 {
            for (x, y, m) in [(c, c, 1), (1439 - c, c, -1), (c, 899 - c, -1), (1439 - c, 899 - c, 1)] {
                crease = max(crease, abs(v(x - 4, y + 4 * m) - 2 * v(x, y) + v(x + 4, y - 4 * m)))
            }
        }
    }
    expect(crease < 0.02, "no crease in the corners (\(String(format: "%.3f", crease)))")
    expect(edge < 0.06, "glow past the neon edge fades with no extra line (\(String(format: "%.3f", edge)))")
    expect(step_ > 0.25, "neon has a clean edge: loses \(Int(step_ * 100))% or more of its light across it")
    expect(head < 0.02, "no spike at the bright head (\(String(format: "%.3f", head)))")
    u.reach = 34; u.brightness = 0.85

    // Even at full settings on a loud beat, the middle of the screen must be completely untouched.
    u.levels = SIMD4(repeating: 1.6); u.reach = 80; u.brightness = 1; u.thickness = 24
    var spill = 0
    for step in 0..<8 {
        u.phase = Float(step) / 8; u.time = Float(step)
        guard let data = r.snapshot(u)?.dataProvider?.data as Data? else { spill = 999; break }
        for y in stride(from: 270, to: 630, by: 5) {
            for x in stride(from: 270, to: 1170, by: 5) { spill = max(spill, Int(data[(y * 1440 + x) * 4 + 3])) }
        }
    }
    expect(spill == 0, "middle of the screen is clear at full settings (\(spill) of 255)")
    u.reach = 34; u.brightness = 0.85; u.thickness = 9

    // Around a camera housing: nothing outside the strips, the tube hugs the housing on all sides, and the light passes it smoothly.
    do {
        expect(NSScreen.housing(width: 1440, height: 0, left: 600, right: 600) == SIMD4() && NSScreen.housing(width: 1512, height: 32, left: 663, right: 664) == SIMD4(663, 848, 32, 32 * 0.3), "the housing is found only on screens that have one")
        let W = 1512, H = 982, size = CGSize(width: W, height: H), notch = NSScreen.housing(width: 1512, height: 32, left: 663, right: 664)
        var worst = 0, seam = 0, clash = false, bare = 1.0, jump = 0.0, off = 0
        for (reach, thick, loud) in [(Float(34), Float(9), Float(0.5)), (80, 24, 1.9), (12, 2, 0)] {
            var v = u; v.size = SIMD2(Float(W), Float(H)); v.notch = notch; v.hue = -1; v.reach = reach; v.thickness = thick; v.brightness = 1; v.levels = SIMD4(repeating: loud); v.time = 3
            for at in [Float(0.05), 0.15, 0.2, 0.6] {
                v.phase = at
                let plan = EdgeView.plan(size, EdgeView.depths(v), notch: notch)
                clash = clash || plan.indices.contains { a in plan.indices.contains { b in a < b && !plan[a].frame.intersection(plan[b].frame).isEmpty } } || plan.contains { $0.frame.width <= 0 || $0.frame.height <= 0 }
                guard let data = r.snapshot(v)?.dataProvider?.data as Data?, let easy = r.snapshot(v, soft: true)?.dataProvider?.data as Data? else { worst = 999; break }
                func a(_ x: Int, _ y: Int) -> Double { Double(data[(y * W + x) * 4 + 3]) / 255 }
                for y in stride(from: 0, to: H, by: 3) { for x in stride(from: 0, to: W, by: 3) {
                    let p = CGPoint(x: Double(x) + 0.5, y: Double(H) - 0.5 - Double(y)), o = (y * W + x) * 4
                    if let s = plan.first(where: { $0.frame.contains(p) }) { if s.soft { for k in 0..<4 { seam = max(seam, abs(Int(easy[o + k]) - Int(data[o + k]))) } } } else { worst = max(worst, Int(data[o + 3])) }
                } }
                if thick == 9, at == 0.2 || at == 0.15 {
                    // Just outside the housing: left side, bottom, right side.
                    bare = min(bare, a(661, 18), a(755, 34), a(850, 18))
                    // Along its outline the light changes only gradually.
                    let path = stride(from: 10, to: 24, by: 2).map { a(660, $0) } + stride(from: 678, to: 834, by: 2).map { a($0, 35) } + stride(from: 22, to: 10, by: -2).map { a(851, $0) }
                    for i in 1..<path.count { jump = max(jump, abs(path[i] - path[i - 1])) }
                }
                if thick == 9 { _ = save(r.snapshot(v), "\(dir)/notch-\(Int(at * 100)).png") }
                // Right, bottom and left look as they always did, only as far along as the detour makes them.
                if thick == 9 { for (x, y, lap) in [(W - 3, H / 2, Double(W + H / 2)), (W / 2, H - 3, Double(W + H + W / 2)), (2, H / 2, Double(2 * W + H + H / 2))] {
                    let P = Double(2 * (W + H)); var f = v; f.notch = SIMD4(); f.phase = at - Float((lap + 64) / (P + 64) - lap / P)
                    if let q = r.snapshot(f)?.dataProvider?.data as Data? { off = max(off, abs(Int(q[(y * W + x) * 4 + 3]) - Int(data[(y * W + x) * 4 + 3]))) }
                } }
            }
        }
        expect(!clash && worst <= 1, "the strips around a camera housing fit together and hold the whole glow: \(worst) of 255 outside")
        expect(seam <= 1, "the soft light matches around a camera housing: off by at most \(seam) of 255")
        expect(bare > 0.5, "the neon follows the housing on its sides and bottom: \(Int(bare * 100))% or more")
        expect(jump < 0.08, "the light passes the housing without a jump (\(String(format: "%.3f", jump)))")
        expect(off < 5, "the other three sides are unchanged by a camera housing: off by at most \(off) of 255")
    }

    // High notes must not add sparkles: the picture stays the same with and without them.
    // The glow is only drawn in strips along the edges, so nothing may show outside them.
    do {
        var worst = 0, share = 0.0, seam = 0
        for (reach, thick, loud) in [(Float(26), Float(9), Float(0.6)), (80, 24, 1.9), (12, 2, 0)] {
            var v = u; v.size = SIMD2(1720, 720); v.hue = -1; v.reach = reach; v.thickness = thick; v.brightness = 1; v.levels = SIMD4(loud, loud, loud, loud); v.time = 3
            let plan = EdgeView.plan(CGSize(width: 1720, height: 720), EdgeView.depths(v)).map(\.frame)
            if reach == 26 { share = plan.reduce(0) { $0 + $1.width * $1.height } / (1720 * 720) }
            let overlap = plan.indices.contains { a in plan.indices.contains { b in a < b && !plan[a].intersection(plan[b]).isEmpty } }
            if overlap { worst = 999 }
            guard let data = r.snapshot(v)?.dataProvider?.data as Data? else { worst = 999; break }
            guard let easy = r.snapshot(v, soft: true)?.dataProvider?.data as Data? else { worst = 999; break }
            for y in stride(from: 0, to: 720, by: 5) { for x in stride(from: 0, to: 1720, by: 5) {
                let p = CGPoint(x: Double(x) + 0.5, y: 719.5 - Double(y))
                if plan[4...].contains(where: { $0.contains(p) }) { for k in 0..<4 { seam = max(seam, abs(Int(easy[(y * 1720 + x) * 4 + k]) - Int(data[(y * 1720 + x) * 4 + k]))) } }
                if !plan.contains(where: { $0.contains(p) }) { worst = max(worst, Int(data[(y * 1720 + x) * 4 + 3])) }
            } }
        }
        expect(worst <= 1, "the edge strips hold the whole glow: \(worst) of 255 outside, covering \(Int(share * 100))% of the screen")
        expect(seam <= 1, "the simpler soft light matches the full one: off by at most \(seam) of 255")
    }
    u.levels = SIMD4(0.5, 0.5, 0, 0.5); let plain = r.snapshot(u)?.dataProvider?.data as Data?
    u.levels.z = 1.6; let treble2 = r.snapshot(u)?.dataProvider?.data as Data?
    expect(plain != nil && plain == treble2, "no sparkles on high notes")

    // RGB must show the whole rainbow at once, with no seam anywhere, and shift over time.
    u.levels = SIMD4(0.5, 0.4, 0, 0.3); u.phase = 0.2; u.hue = 0.1
    if let img = r.snapshot(u) {
        let rep = NSBitmapImageRep(cgImage: img)
        var spots: [(Int, Int)] = []
        for x in stride(from: 2, to: 1438, by: 4) { spots.append((x, 2)) }
        for y in stride(from: 2, to: 898, by: 4) { spots.append((1437, y)) }
        for x in stride(from: 1437, to: 2, by: -4) { spots.append((x, 897)) }
        for y in stride(from: 897, to: 2, by: -4) { spots.append((2, y)) }
        let hues = spots.compactMap { rep.colorAt(x: $0.0, y: $0.1)?.hueComponent }
        let seen = Set(hues.map { Int($0 * 12) % 12 }).count
        let jump = (0..<hues.count).map { i -> Double in let g = abs(hues[i] - hues[(i + 1) % hues.count]); return min(g, 1 - g) }.max() ?? 1
        expect(seen == 12, "RGB shows the whole rainbow (\(seen) of 12 hues)")
        expect(jump < 0.05, "RGB has no seam (largest step \(String(format: "%.3f", jump)))")
        _ = save(img, "\(dir)/rgb.png")
        u.hue = 0.6; expect(r.snapshot(u)?.dataProvider?.data as Data? != img.dataProvider?.data as Data?, "RGB shifts over time")
    }
    u.hue = -1

    // Every control must change the light itself. Uses its own storage, never the person's settings.
    let suite = "app.tidelight.test.\(getpid())"
    UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
    let app = AppController(store: UserDefaults(suiteName: suite)!)
    let set = app.settings
    set.motion = .drift
    func light() -> Data? {
        var f = app.frame().0
        f.size = SIMD2(480, 300); f.time = 1; f.phase = 0.3; f.levels = SIMD4(0.6, 0.4, 0, 0.5)
        return r.snapshot(f)?.dataProvider?.data as Data?
    }
    func changes(_ name: String, _ change: () -> Void) {
        let before = light(); change(); let after = light()
        expect(before != nil && before != after, "\(name) changes the light")
    }
    changes("Color set") { set.palette = "Kelp" }
    changes("Wheel, first color") { set.customize(first: WheelColor(x: 0.9, y: 0.1, brightness: 1).color) }
    changes("Wheel, second color") { set.customize(second: WheelColor(x: -0.7, y: 0.5, brightness: 0.9).color) }
    let mine = set.palette; changes("RGB") { set.palette = Palette.rgb }; set.palette = mine
    do {
        // A cover in up to two flat colors, the second over the bottom part.
        func cover(_ a: UInt32, _ b: UInt32, _ share: Double) -> CGImage {
            let c = CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setFillColor(NSColor(Color(hex: a)).cgColor); c.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            c.setFillColor(NSColor(Color(hex: b)).cgColor); c.fill(CGRect(x: 0, y: 0, width: 200, height: 200 * share)); return c.makeImage()!
        }
        func play(_ i: CGImage) { app.covers.latest = Cover(key: "c", picture: CoverFinder.texture(i)!, title: "", artist: "", art: CoverFinder.art(i)) }
        let two = CoverFinder.ring(cover(0x5A1020, 0x10406A, 0.35)), one = CoverFinder.ring(cover(0x104A20, 0x104A20, 0.5)), none = CoverFinder.ring(cover(0x222222, 0xCCCCCC, 0.5))
        expect(two.low.x > 0.95 && two.low.z < 0.5 && two.high.z > 0.95 && two.high.x < 0.5, "a dark red and blue cover gives a bright red and blue light")
        expect(one.low.y > 0.95 && one.high.y > 0.95 && one.high.x > one.low.x + 0.2, "a cover with one color gives that color and a paler shade")
        expect(none.low.min() > 0.7 && none.high == SIMD4(1, 1, 1, 1), "a gray cover gives a white light")
        let dim = CoverFinder.ring(cover(0x0A0A0A, 0x2E260E, 0.12)), tint = CoverFinder.ring(cover(0xE8E4DE, 0x1A1A1C, 0.4))
        expect(dim.low.x > 0.95 && dim.low.z < 0.6 && tint.high == SIMD4(1, 1, 1, 1), "a dim gold glow on a black cover gives a gold light; an off-white cover stays white")
        set.palette = Palette.auto
        let waiting = set.colors.0.hexValue == Palette.all[0].low.hexValue
        changes("Automatic, a song's cover") { play(cover(0x5A1020, 0x10406A, 0.35)) }
        changes("Automatic, the next song's cover") { play(cover(0x104A20, 0xD0A010, 0.4)) }
        let c = set.pair; expect(waiting && c.0.rgb.x > 0.9 && c.0.rgb.z < 0.3 && c.1.rgb.y > 0.9 && c.1.rgb.x < 0.5, "the light waits for a cover, then takes its colors, the most vivid first")
        for (name, inWindow) in [("panel-Automatic", false), ("window-Automatic", true)] {
            let v = NSHostingView(rootView: LightControls(settings: set, app: app, inWindow: inWindow).frame(width: 304).padding(16).background(Color(white: 0.12)).environment(\.colorScheme, .dark))
            v.appearance = NSAppearance(named: .darkAqua); v.frame = NSRect(origin: .zero, size: v.fittingSize)
            let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false); w.contentView = v; v.layoutSubtreeIfNeeded()
            if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: rep); expect(save(rep.cgImage, "\(dir)/\(name).png"), "drew \(name)") }
        }
        var f = app.frame().0; f.size = SIMD2(1440, 900); f.time = 1; f.phase = 0.3; f.levels = SIMD4(0.6, 0.4, 0, 0.5); _ = save(r.snapshot(f), "\(dir)/glow-auto.png")
        let was = (set.lockScreen, set.lyricsOn, set.lockBack, set.screenLayout, set.screenStyle)
        set.lockScreen = true; set.lyricsOn = true; set.lockBack = "Blueprint"; set.screenLayout = "Cover"; set.screenStyle = .neon
        func scene(_ locked: Bool, _ large: Bool, _ words: Bool = true) -> LyricStyle? { AppController.scene(locked: locked, large: large, words: words, set) }
        expect(scene(true, false) == .plan && scene(false, true) == .neon && scene(false, false) == nil && scene(true, false, false) == nil, "the light follows a scene only while it fills the screen")
        set.screenLayout = "Lock"; let posed = scene(false, true); set.screenLayout = "Side"; let side = scene(false, true); set.lockBack = "Cover"
        expect(posed == .plan && side == nil && scene(true, false) == nil, "a cover behind the words keeps the cover's light")
        (set.lockScreen, set.lyricsOn, set.lockBack, set.screenLayout, set.screenStyle) = was
        expect(LyricStyle.allCases.allSatisfy { ($0.ring != nil) == $0.film }, "every full-screen scene has a light of its own")
        let gold = set.pair.0.hexValue; changes("Automatic, a full-screen scene") { set.scene = .plan }
        expect(set.pair.0.hexValue == 0x2F80FF, "around Blueprint the light is blue, whatever the cover")
        set.palette = "Harbor Dusk"; expect(set.pair.0.hexValue == 0xFF4F73, "a color picked by hand stays, scene or not"); set.palette = Palette.auto
        var g = app.frame().0; g.size = SIMD2(1440, 900); g.time = 1; g.phase = 0.3; g.levels = SIMD4(0.6, 0.4, 0, 0.5); _ = save(r.snapshot(g), "\(dir)/glow-scene.png")
        set.scene = nil; expect(set.pair.0.hexValue == gold, "and the cover's colors return afterwards")
        app.covers.latest = nil; expect(set.coverColors == nil, "a song without a cover brings no old colors"); set.palette = mine
    }
    changes("Direction") { set.clockwise.toggle() }
    changes("Two colors") { set.twoColors = false }
    changes("Thickness") { set.thickness = 20 }
    changes("Glow") { set.reach = 70 }
    changes("Brightness") { set.brightness = 0.4 }
    func travel() -> Double {
        _ = app.frame(); let a = app.beats; usleep(80_000); _ = app.frame(); return app.beats - a
    }
    set.speed = 0.1; let slow = travel(); set.speed = 0.4; let fast = travel(); set.motion = .still; let still = travel()
    expect(fast > slow * 2.5 && still == 0, "Speed and Still change the movement")
    let picks = [Color(hex: 0xFF7A59), Color(hex: 0x211E6D), Color(hex: 0x1BE3C6)]
    expect(picks.allSatisfy { c in let w = WheelColor(c); return WheelColor(x: w.spot.x, y: w.spot.y, brightness: w.brightness).color.hexValue == c.hexValue },
           "wheel handles sit on their true colors")
    expect(Player.parse("1\n200000\n61500\nSong, with comma\nBand") == Track(title: "Song, with comma", artist: "Band", length: 200, position: 61.5, playing: true)
           && Player.parse("stopped") == nil, "reads the player's answer")
    set.motion = .drift; set.twoColors = true; set.brightness = 0.9; set.reach = 40; set.thickness = 9; set.palette = "Low Tide"

    for section in ["Lyrics", "Lock", "Light"] {
    app.settings.section = section
    let host = NSHostingView(rootView: ControlPanel(settings: app.settings, app: app).background(Color(nsColor: .windowBackgroundColor)))
    host.frame = NSRect(origin: .zero, size: host.fittingSize)
    let win = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    win.contentView = host
    host.layoutSubtreeIfNeeded()
    if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        expect(save(rep.cgImage, "\(dir)/panel\(section == "Light" ? "" : "-" + section).png"), "drew the \(section) panel")
    }
    }

    for section in ["Light", "Lyrics", "Lock"] {
        set.section = section
        let view = NSHostingView(rootView: MainWindow(settings: set, app: app))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 720), styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = view; view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            expect(save(rep.cgImage, "\(dir)/window-\(section).png"), "drew the \(section) window")
        }
    }
    UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)

    // The lyrics window: both layouts, with a made-up cover.
    do {
        let c = CGContext(data: nil, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for y in 0..<600 { let f = Double(y) / 599; c.setFillColor(CGColor(red: 0.95 - 0.3 * f, green: 0.36 - 0.2 * f, blue: 0.2 + 0.25 * f, alpha: 1)); c.fill(CGRect(x: 0, y: y, width: 600, height: 1)) }
        c.setFillColor(CGColor(red: 1, green: 0.85, blue: 0.6, alpha: 1)); c.fillEllipse(in: CGRect(x: 340, y: 330, width: 170, height: 170))
        if let i = c.makeImage(), let pic = CoverFinder.texture(i), let art = CoverFinder.art(i) {
            expect(art.wide.width == 3000 && art.tone.x > art.tone.z, "the wide cover and its color are made")
            _ = save(art.wide, "\(dir)/cover-wide.png")
            app.covers.latest = Cover(key: "k", picture: pic, title: "Harbor Lamp", artist: "The Made-Up Band", art: art)
        } else { expect(false, "the wide cover is made") }
        let gray = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        gray.setFillColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)); gray.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        expect(CoverFinder.tone(gray.makeImage()!) == SIMD4(1, 1, 1, 1), "a gray cover gives white")
        app.player.pretend(Track(title: "Harbor Lamp", artist: "The Made-Up Band", length: 200, position: 61, playing: false))
        for layout in ["Cover", "Lock", "Side"] {
            set.screenLayout = layout
            let view = NSHostingView(rootView: LyricScreen(settings: set, app: app))
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 740), styleMask: .borderless, backing: .buffered, defer: false)
            w.contentView = view; view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            func inside(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(inside) }
            expect(!inside(view).contains { $0 is EdgeView }, "the only ring is the one around the screen: \(layout)")
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                expect(save(rep.cgImage, "\(dir)/screen-\(layout).png"), "drew the lyrics window: \(layout)")
            }
        }
        do {
            // Leaving the lock screen's view during a song without lyrics must wipe its cover away.
            let v = LyricsSurface(app: app, place: .desktop); v.frame = CGRect(x: 0, y: 0, width: 1000, height: 640)
            func run() { for _ in 0..<70 { v.now += 1 / 60; v.step(); usleep(4000) } }
            v.locked = true; run(); let covered = !v.clear; v.locked = false; run()
            expect(app.covers.latest != nil && covered && v.clear, "the lock screen's cover is cleared away with it")
        }
        do {
            let k = set.lyricLook.with(.flow), z = CGSize(width: 600, height: 700)
            func at(_ t: Double) -> Drawing { Drawing(Stage.at(t, LyricsView.sample, k, size: z, beat: 0), k, beat: 0, detail: 192, now: true) }
            _ = at(1.5); expect(at(1.5).same(as: at(1.5)) && !at(1.5).same(as: at(1.6)), "an unchanged lyric frame isn't drawn twice")
        }
        do {
            let all = app.menus().items.flatMap { $0.submenu?.items ?? [] }, info = Bundle.main.infoDictionary ?? [:]
            let keys = all.filter { !$0.keyEquivalent.isEmpty }.map { "\($0.keyEquivalent)\($0.keyEquivalentModifierMask.rawValue)" }
            expect(all.contains { $0.title == "Quit Wams" } && Set(keys).count == keys.count && all.allSatisfy { $0.isSeparatorItem || $0.action != nil }, "every menu item does something, each with its own key")
            expect(info["LSUIElement"] == nil, "it is a regular app, with an icon in the Dock")
        }
        if let s = NSScreen.main, let ring = GlowWindow(screen: s) {
            let words = LyricsWindow(screen: s, app: app); defer { words.finish(); ring.metal.stop(); ring.close() }
            expect(ring.level > words.level, "the ring is in front of the lock screen background")
        }
        do {
            // Song after song of new words must not pile up.
            for i in 0..<260 { _ = Ink.of("word\(i)", set.lyricLook, 320, now: true) }
            expect(Ink.held <= 96_000_000 && Ink.held > 40_000_000, "word pictures stay within \(Ink.held / 1_000_000) MB")
            Ink.tidy(CACurrentMediaTime() + 30); expect(Ink.held == 0, "word pictures are let go when no words are showing")
        }
        // The gallery: every style once, each with something to see in its tile.
        let every = LyricStyle.groups.flatMap(\.styles)
        expect(every.count == LyricStyle.allCases.count && Set(every).count == every.count, "the gallery shows all \(every.count) styles once")
        let small = CGSize(width: 270, height: 169)
        for s in every {
            var k = set.lyricLook.with(s); k.size = s.tileSize; k.x = 0.5; k.y = 0.5; k.text = SIMD4(1, 1, 1, 1); k.highlight = SIMD4(1, 0.72, 0.6, 1); k.second = k.highlight; k.title = "Harbor Lamp"
            var full = 0
            for t in stride(from: 1.2, to: 5.5, by: 0.5) { let q = Stage.at(t, LyricsView.sample, k, size: small, beat: 0.3); if !q.words.isEmpty || !q.marks.isEmpty { full += 1 } }
            let d = Drawing(Stage.at(3.2, LyricsView.sample, k, size: small, beat: 0.3), k, beat: 0.3, detail: 96, now: true, backing: .solid)
            expect(full >= 7 && save(Painter.shared?.snapshot(d, small, scale: 2, over: MTLClearColor(red: 0.13, green: 0.12, blue: 0.14, alpha: 1)), "\(dir)/tile-\(s.rawValue).png"), "\(s.rawValue) moves in its tile")
        }
        set.lyricPlace = "both"; set.screenStyle = .record; set.screenOpen = false
        let again = Settings(store: UserDefaults(suiteName: suite)!)
        expect(again.lyricPlace == "both" && again.screenStyle == .record && again.screenLayout == "Side" && !again.screenOpen, "remembers the lyrics window")
        // Wams opens on its lyrics window: also after it was closed, but not over a wish for the desktop, for no lyrics, or before a player is linked.
        func opens(_ change: (UserDefaults) -> Void) -> Bool {
            let name = "wams.opens", d = UserDefaults(suiteName: name)!; d.removePersistentDomain(forName: name); defer { d.removePersistentDomain(forName: name) }
            d.set(true, forKey: "playerLinked"); d.set(false, forKey: "screenOpen"); change(d); return AppController(store: d).opensScreen
        }
        expect(opens { _ in } && opens { $0.set("both", forKey: "lyricPlace") } && !opens { $0.set("desktop", forKey: "lyricPlace") } && !opens { $0.set(false, forKey: "lyricsOn") } && !opens { $0.set(false, forKey: "playerLinked") }, "opens on the lyrics window, unless asked not to")
        // Every line can be found again from where it is drawn, so clicking one goes to it.
        let l = LyricsView.sample, st = Stage.at(l.lines[1].start + 0.2, l, set.lyricLook.with(.flow), size: CGSize(width: 600, height: 700), beat: 0)
        let ys = Dictionary(grouping: st.words, by: \.line).mapValues { $0.map(\.at.y).reduce(0, +) / Double($0.count) }
        expect(ys[-1] == nil && (ys[0] ?? 9e9) < (ys[1] ?? 0) && (ys[1] ?? 9e9) < (ys[2] ?? 0), "lines know which they are, top to bottom")
    }
    // A word can be read when it is sung: half visible within a moment of its start, once the style's lead is counted.
    do {
        let l = LyricsView.sample, w = l.lines[0].words[2]; var worst = (name: "", late: -9.0)
        for s in LyricStyle.allCases where ![.flow, .reveal, .subtitle, .silk].contains(s) {
            func seen(_ t: Double) -> Double { Stage.at(t, l, LyricLook().with(s), size: CGSize(width: 1180, height: 740)).words.filter { $0.owner == w.text }
                .map { $0.alpha * max($0.wipe, 0) * max(0, 1 - $0.blur / max($0.points * 0.12, 1)) }.reduce(0, +) }
            let most = (0...25).map { seen(w.start + Double($0) * 0.04) }.max()!
            guard most > 0, let at = (-30...60).map({ Double($0) * 0.01 }).first(where: { seen(w.start + $0) >= most / 2 }) else { continue }
            if at - s.lead > worst.late { worst = (s.rawValue, at - s.lead) }
        }
        expect(worst.late < 0.1, "words can be read as they are sung; the latest style is \(worst.name) at \(Int(worst.late * 1000)) ms")
    }
    // Tabs are kept once built, are as tall as the one on show, and draw nothing while hidden.
    do {
        final class Count { var made: [String: Int] = [:] }
        let count = Count(), views = ["A": PacedView(frame: .zero), "B": PacedView(frame: .zero)]
        struct Hold: NSViewRepresentable { let v: NSView; func makeNSView(context: Context) -> NSView { v }; func updateNSView(_ v: NSView, context: Context) {} }
        let stack = TabStack(["A", "B"], { n in count.made[n, default: 0] += 1; return AnyView(Hold(v: views[n]!).frame(width: 100, height: n == "A" ? 80 : 300)) }, fills: false)
        stack.frame = NSRect(x: 0, y: 0, width: 100, height: 300)
        stack.show("A"); stack.layoutSubtreeIfNeeded(); let a = stack.tall.height
        stack.show("B"); stack.layoutSubtreeIfNeeded(); let b = stack.tall.height
        let hid = views["A"]!.isHiddenOrHasHiddenAncestor && !views["B"]!.isHiddenOrHasHiddenAncestor
        stack.show("A"); stack.show("B"); stack.show("A")
        expect(a == 80 && b == 300 && stack.tall.height == 80, "a tab is as tall as what is in it: \(Int(a)) and \(Int(b)) points")
        expect(hid && !views["A"]!.isHiddenOrHasHiddenAncestor && views["B"]!.isHiddenOrHasHiddenAncestor, "only the tab on show is drawn")
        expect(count.made == ["A": 1, "B": 1], "each tab is built once, however often it is opened")
        let set = Settings(store: UserDefaults(suiteName: suite)!); var all = 0, few = 0
        let w1 = set.objectWillChange.sink { all += 1 }, w2 = set.switches.objectWillChange.sink { few += 1 }
        set.on.toggle(); set.lyricsOn.toggle(); set.lockScreen.toggle(); set.section = "Lock"
        let kept = Settings(store: UserDefaults(suiteName: suite)!)
        expect(all == 0 && few == 4 && kept.on == set.on && kept.lyricsOn == set.lyricsOn && kept.lockScreen == set.lockScreen && kept.section == "Lock", "a switch is remembered and redraws only what depends on it")
        set.on.toggle(); set.lyricsOn.toggle(); set.lockScreen.toggle(); set.section = "Light"; _ = (w1, w2)
    }
    // Motion: the interface's curves and the light's.
    do {
        // A phone card glides like the reel's: half way in about a tenth of a second, nearly there by a quarter, never past the end.
        let at = { Stage.spring($0, 19) }, steps = (0...60).map { at(Double($0) / 60) }
        expect(abs(at(0.1) - 0.56) < 0.06 && at(0.25) > 0.93 && zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 } && steps.last! <= 1, "phone cards glide: \(Int(at(0.1) * 100))% by 0.1 s, \(Int(at(0.25) * 100))% by 0.25 s, no bounce")
        // A song on a phone or speaker keeps the light on; a paused one, or one heard here, doesn't count.
        expect(["com.spotify.client", "com.spotify.client.helper", "com.apple.Music"].allSatisfy(SystemAudio.isMusic)
            && !["com.google.Chrome.helper", "com.brave.Browser.helper", "com.apple.WebKit.GPU", "com.apple.QuickTimePlayerX", "com.apple.TV", "us.zoom.xos", "com.apple.MusicUIService", "com.spotify.clientx", ""].contains(where: SystemAudio.isMusic), "listens to Spotify and Music, never to videos, calls or browsers")
        expect(AppController.elsewhere(listening: true, playing: true, silence: 1e9) && !AppController.elsewhere(listening: true, playing: false, silence: 1e9)
            && !AppController.elsewhere(listening: true, playing: true, silence: 0.1) && !AppController.elsewhere(listening: false, playing: true, silence: 1e9), "the light stays on for a song playing on another device")
        let far = BeatClock(); var most = 0.0, least = 9.0
        for i in 0..<600 { let now = Double(i) / 60; far.advance(to: now, tempo: nil, sung: Sung(count: Int(now * 2.5), voiced: true, song: 1), lapBeats: 4, freeSpeed: nil); if now > 2 { most = max(most, far.speed); least = min(least, far.speed) } }
        expect(far.laps > 1.5 && least > 0.03 && most > least * 1.5, "with only words to go by it still turns: \(String(format: "%.2f", far.laps)) laps in 10 s")
        // From dancing to standing still and back, the speed never jumps.
        let c = BeatClock(); var now = 0.0, was = 0.0, worst = 0.0, sharp = 0.0, gain = 0.0
        func go(_ s: Double, _ free: Double?) { for _ in 0..<Int(s * 60) { now += 1 / 60
            c.advance(to: now, tempo: free == nil ? Tempo(bpm: 120, lastBeat: 0) : nil, hit: Hit(), sung: free == nil ? Sung(count: Int(now * 3), voiced: true, song: 1) : nil, lapBeats: 4, freeSpeed: free)
            let g = c.speed - was; worst = max(worst, abs(g)); if now > 1 { sharp = max(sharp, abs(g - gain)) }; gain = g; was = c.speed } }
        go(4, nil); go(2, 0.3); go(3, 0); let rest = c.speed; go(2, 0.2); go(3, nil)
        expect(rest == 0 && worst < 0.3 && sharp < 0.2, "the light coasts between Dance, Drift and Still: largest change in one frame \(String(format: "%.3f", worst)) laps a second")
    }
    // The app goes quiet for a quarter of a second, as when a menu opens. The light must keep turning evenly and never step back.
    do {
        let s = LightState(); var was = 0.0, steps: [Double] = []
        for i in 0..<240 {
            let now = 10 + Double(i) / 60, true_ = 0.5 * (now - 10)
            if !(100..<115).contains(i) { var u = Uniforms(); u.phase = Float(true_.truncatingRemainder(dividingBy: 1)); s.set(u, true, at: now, speed: 0.5) }
            let p = Double(s.get(now).0.phase); var d = p - was; if d < -0.5 { d += 1 }; was = p
            if i > 5 { steps.append(d * 60) }
        }
        expect(steps.min()! > 0.15 && steps.max()! < 1.6, "the light keeps turning while the app is busy: \(String(format: "%.2f to %.2f", steps.min()!, steps.max()!)) laps a second around 0.50")
    }
    UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)

    print("NOTE lock screen drawing is \(LockSpace.works ? "available" : "not available") on this Mac")
    let icon = ImageRenderer(content: IconArt())
    expect(save(icon.cgImage, "\(dir)/icon.png"), "drew the icon")
    var small = CGRect(x: 0, y: 0, width: 18, height: 18)
    expect(Logo.menuBar.isTemplate && save(Logo.menuBar.cgImage(forProposedRect: &small, context: nil, hints: [.ctm: AffineTransform(scale: 2)]), "\(dir)/menubar.png"), "drew the menu bar W")
    return ok
}

/// The W glowing white on black.
private struct IconArt: View {
    var body: some View {
        ZStack {
            Color.black
            Logo.w.fill(.white).blur(radius: 80).opacity(0.6)
            Logo.w.fill(.white).blur(radius: 26).opacity(0.45)
            Logo.w.fill(.white)
        }
        .frame(width: 1024, height: 1024)
        .mask(RoundedRectangle(cornerRadius: 185, style: .continuous).frame(width: 824, height: 824))
    }
}
#endif
