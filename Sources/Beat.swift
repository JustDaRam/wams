import Foundation

struct Tempo { var bpm: Double, lastBeat: TimeInterval }

/// Works out a song's tempo from how its loudness jumps over the last eight seconds.
final class BeatTracker {
    static let rate = 100.0                      // loudness readings per second
    private let span = 800
    private var history: [Float] = [], low: [Float] = []    // all bands, and the bass on its own
    private var sinceCheck = 0, strikes = 0, misses = 0
    private(set) var tempo: Tempo?

    func reset() {
        history.removeAll(keepingCapacity: true); low.removeAll(keepingCapacity: true)
        sinceCheck = 0; strikes = 0; misses = 0; tempo = nil
    }

    /// One reading of how much the sound just rose, overall and in the bass.
    func push(rise: Float, low bass: Float, at time: TimeInterval) {
        history.append(rise)
        low.append(bass * 2 + rise * 0.3)
        if history.count > span { history.removeFirst(history.count - span); low.removeFirst(low.count - span) }
        sinceCheck += 1
        if sinceCheck >= 50, history.count >= 450 { sinceCheck = 0; check(at: time) }
    }

    private func check(at time: TimeInterval) {
        let n = history.count
        // Mostly the bass drum: hi-hats often run at twice the speed people tap to.
        let mix = zip(history, low).map { $0 * 0.3 + $1 }
        var x = mix
        for i in 1..<(n - 1) { x[i] = 0.25 * mix[i - 1] + 0.5 * mix[i] + 0.25 * mix[i + 1] }
        let mean = x.reduce(0, +) / Float(n)
        for i in 0..<n { x[i] -= mean }

        // How well the song lines up with itself after each delay.
        let longest = min(380, n - 60)
        var match = [Float](repeating: 0, count: longest + 1)
        x.withUnsafeBufferPointer { p in
            for k in 0...longest {
                var s: Float = 0
                for i in 0..<(n - k) { s += p[i] * p[i + k] }
                match[k] = s / Float(n - k)
            }
        }
        guard match[0] > 1e-6 else { return miss() }
        func at(_ a: [Float], _ i: Double) -> Float {
            let k = Int(i), f = Float(i - Double(k))
            return k + 1 < a.count && k >= 0 ? a[k] * (1 - f) + a[k + 1] * f : 0
        }

        func fit(_ bpm: Double) -> Float {
            let lag = 60 * Self.rate / bpm
            var sum: Float = 0, weight: Float = 0
            for m in 1...4 where lag * Double(m) < Double(longest) {
                sum += at(match, lag * Double(m)) / Float(m); weight += 1 / Float(m)
            }
            return sum / weight / match[0]
        }
        var best = (bpm: 0.0, score: -Float.infinity, fit: Float(0))
        for bpm in stride(from: 65.0, through: 185, by: 0.25) {
            let fit = fit(bpm)
            let octaves = log2(bpm / 120)
            let score = fit * Float(exp(-0.5 * octaves * octaves / 0.81))   // prefer everyday tempos
            if score > best.score { best = (bpm, score, fit) }
        }
        // Songs often fit two related speeds, like 80 and 120. Stay with the current one while it still fits.
        if let old = tempo?.bpm, abs(best.bpm / old - 1) >= 0.04 {
            var near = (bpm: old, fit: -Float.infinity)
            for bpm in stride(from: old * 0.97, through: old * 1.03, by: 0.25) {
                let f = fit(bpm)
                if f > near.fit { near = (bpm, f) }
            }
            if near.fit > 0.1, near.fit > best.fit * 0.6 { best = (near.bpm, 0, max(near.fit, 0.17)) }
        }
        guard best.fit > 0.16 else { return miss() }
        misses = 0

        if let old = tempo?.bpm {
            if abs(best.bpm / old - 1) < 0.04 {
                strikes = 0
                best.bpm = old + (best.bpm - old) * 0.35
            } else {
                strikes += 1                       // one odd reading shouldn't throw the light off
                if strikes < 5 { return }
                strikes = 0
            }
        }

        // Slide a comb of beats over the recent past to find where they land.
        var drums = low
        for i in 1..<(n - 1) { drums[i] = 0.25 * low[i - 1] + 0.5 * low[i] + 0.25 * low[i + 1] }
        let lag = 60 * Self.rate / best.bpm
        func land(_ offset: Double) -> Float {
            var s: Float = 0, i = Double(n - 2) - offset, w: Float = 1
            while i >= 0 { s += at(drums, i) * w; w *= 0.9; i -= lag }
            return s
        }
        var top = (offset: 0.0, score: -Float.infinity)
        for offset in stride(from: 0, to: lag, by: 0.5) {
            let s = land(offset)
            if s > top.score { top = (offset, s) }
        }
        // Two spots can fit almost equally well. Keep the one in use unless another is clearly better.
        if let old = tempo, abs(old.bpm / best.bpm - 1) < 0.04 {
            let held = ((time - old.lastBeat) * Self.rate - 1.5).truncatingRemainder(dividingBy: lag)
            var near = (offset: 0.0, score: -Float.infinity)
            for nudge in stride(from: -6.0, through: 6, by: 0.5) {
                let o = (held + nudge + lag).truncatingRemainder(dividingBy: lag), s = land(o)
                if s > near.score { near = (o, s) }
            }
            if top.score < near.score * 1.25 { top = near }
        }
        tempo = Tempo(bpm: best.bpm, lastBeat: time - (top.offset + 1.5) / Self.rate)
    }

    private func miss() {
        misses += 1
        if misses >= 16 { tempo = nil }          // eight seconds: long enough to ride out a break
    }
}

/// A drum hit heard in the sound. `strength` is about 1 for this song's usual hit.
struct Hit { var count = 0, strength = 0.0 }

/// The light as a thing with momentum: every hit shoves it, and it coasts in between.
/// Shared by every display so they stay together.
final class BeatClock {
    private(set) var phase = 0.0                 // laps around the screen, 0 to 1
    private(set) var beats = 0.0                 // beats passed; whole numbers land on the beat
    private(set) var laps = 0.0                  // total travelled
    private(set) var speed = 0.0                 // laps per second right now
    private(set) var rush = 1.0                  // speed against this song's average pace
    private var push = 0.0, flash = 0.0, load = 0.0      // load: pushes over the last few seconds
    private var last: TimeInterval?
    private var turn = 0.0                       // travel still owed to recent syllables and beats, in laps
    private var cruise = 0.0                     // the part of that travel paid out slowly, so the light coasts between hits and never stalls
    private var pull = 0.0                       // the speed being eased toward; easing twice means even the acceleration never jumps
    private func give(_ travel: Double) { turn += travel * 0.72; cruise += travel * 0.28 }
    private var heardSung: Int?, heardSong = 0
    private(set) var sinceSung = 100.0           // seconds since the last syllable
    private var run = 0                          // syllables in a row with no long gap
    private(set) var singing = false
    private var drums = 1.0                      // how much the beat turns the light: 0 while someone sings, 1 when nobody does
    private var steady = false, sinceStep = 100.0        // whether the drums sit on the beat well enough to step on it
    static let glide = 0.06                      // laps per second when nobody is singing, so the light never looks stuck
    private var lastBPM = 110.0                  // keeps the light travelling while a song's tempo is being found
    private var seen = 0
    private var accents = [1.0, 1, 1, 1]         // how hard each beat of the bar has been landing
    private(set) var trust = 0.55                 // how often real drums land on the predicted beat
    private var hitOn = -1                       // the last beat that had a drum on it
    private(set) var misses: [Double] = []       // seconds between recent drums and the predicted beat, for tuning
    func clearMisses() { misses.removeAll() }

    /// How far a beat turns the light: a hard one clearly further than a soft one.
    private static func weight(_ strength: Double) -> Double { 0.3 + 0.55 * pow(min(max(strength, 0), 1.25), 1.4) }

    private func shove(_ size: Double, lapBeats: Int, decay: Double) {
        // A busy song shares its travel between more pushes, so it gets livelier without racing.
        load += size
        let share = 1 / max(1, load / (4 * lastBPM / 60))
        push += size * share * 0.8 / Double(lapBeats) * decay      // adds exactly this much travel as it fades
        flash = max(flash, min(size, 1.5))
    }

    /// Moves to `now`. Returns the beat's flash, 0 to 1.5. A `freeSpeed` ignores the music.
    /// With `sung`, every syllable turns the light one step. The beat turns it only while nobody is singing; it always makes the light flash.
    @discardableResult
    func advance(to now: TimeInterval, tempo: Tempo?, hit: Hit = Hit(), sung: Sung? = nil, lapBeats: Int, lapSyllables: Int = 6, freeSpeed: Double?) -> Float {
        let dt = min(max(now - (last ?? now), 0), 0.25)
        last = now
        flash *= exp(-dt / 0.16); load *= exp(-dt / 4)
        let fresh = hit.count != seen
        seen = hit.count

        if let freeSpeed {
            push = 0; turn = 0; cruise = 0
            // Coming from the music, or stopping, it coasts into its new pace.
            pull += (freeSpeed - pull) * (1 - exp(-dt / 0.3)); speed += (pull - speed) * (1 - exp(-dt / 0.12))
            if freeSpeed == 0, speed < 0.0008 { speed = 0; pull = 0 }
            rush += (1 - rush) * (1 - exp(-dt / 0.3))
            beats += freeSpeed * dt * Double(lapBeats)
        } else {
            if let tempo { lastBPM = tempo.bpm }
            // 0 when the drums ignore the steady beat, 1 when they sit on it.
            let sure = min(max((trust - 0.55) / 0.2, 0), 1)       // chance alone gives about 0.4
            // With nobody singing, each beat is one long glide, the same kind a syllable makes. Drums that ignore the steady beat are followed one by one.
            var beatStep = 0.0
            sinceStep += dt
            steady = tempo != nil && trust > (steady ? 0.5 : 0.62)
            let perSecond = lastBPM / 60, decay = 3.2 * perSecond, before = beats.rounded(.down)
            if let tempo {
                var off = (now - tempo.lastBeat) * perSecond - beats
                off -= off.rounded()
                beats += max(0, dt * perSecond + off * min(1, dt * 4))   // steer onto the beat, never backwards
                // Push on the predicted beat, as hard as that beat of the bar usually lands.
                if beats.rounded(.down) > before {
                    let n = Int(beats), was = (n + 3) % 4
                    if hitOn < n - 1 { accents[was] += (0.05 - accents[was]) * 0.7 }     // no drum there: expect less
                    // Unsteady drums lead the way, but if they fall silent for a beat or so the steady beat fills in.
                    if steady || sinceStep * perSecond > 1.3 { beatStep = Self.weight(accents[n % 4]) }
                    shove((0.15 + 0.85 * pow(accents[n % 4], 1.7)) * sure, lapBeats: lapBeats, decay: decay)
                }
            } else {
                beats += dt * perSecond
            }
            if fresh {
                // Close drums share a beat's travel, so a busy part doesn't race.
                if !steady, hit.strength > 0.5, sinceStep > 0.25 { beatStep = min(max(sinceStep * perSecond, 0.3), 1) * Self.weight(hit.strength) }
                let n = Int(beats.rounded()), away = beats - Double(n)
                if tempo == nil {
                    shove(0.7 * pow(hit.strength, 1.7), lapBeats: lapBeats, decay: decay)
                } else if abs(away) < 0.2 {
                    // Already pushed for this one; add only what makes it bigger than expected.
                    let more = pow(hit.strength, 1.7) - pow(accents[n % 4], 1.7) * sure
                    if more > 0.2, sure < 0.6 { shove(0.85 * more, lapBeats: lapBeats, decay: decay) }
                    accents[n % 4] += (hit.strength - accents[n % 4]) * 0.4
                    hitOn = n
                } else {
                    shove((0.25 + 0.75 * (1 - sure)) * pow(hit.strength, 1.4), lapBeats: lapBeats, decay: decay)
                }
                if tempo != nil { trust += ((abs(away) < 0.2 ? 1 : 0) - trust) * 0.1 * min(hit.strength, 1.5) }     // loud drums say more than hats
                if tempo != nil { misses.append(away / perSecond); if misses.count > 64 { misses.removeFirst() } }
            }
            push *= exp(-dt * decay)
            let pace = perSecond / Double(lapBeats)
            var wanted = pace * (tempo == nil ? 0.9 : 0.2) + push, usual = pace
            if let sung {
                var new = max(0, sung.count - (heardSung ?? sung.count))
                let words = sung.song > 0
                if sung.song != heardSong || (words && new > 3) { new = 0 }      // another song, or a skip within it
                sinceSung += dt
                if new > 0 { run = sinceSung < 1.2 ? run + new : new; sinceSung = 0 }
                // Three syllables close together make singing; one or two may be drums. Once it is clearly singing, a held note keeps it going.
                singing = words ? sung.voiced : singing ? sinceSung < 1 || (sung.voiced && run > 5 && sinceSung < 8) : run > 2 && sinceSung < 1
                drums += ((singing ? 0 : 1) - drums) * (1 - exp(-dt / (singing ? 0.12 : 0.3)))
                if singing { give(Double(min(new, 3)) * min(max(sung.strength, 0.7), 1.35) / Double(lapSyllables)) }      // a stray drum moves nothing
                if beatStep > 0 { sinceStep = 0; give(beatStep * drums / Double(lapBeats)) }
                let quick = turn * (1 - exp(-dt / 0.2)), slow = cruise * (1 - exp(-dt / 1.1)), step = quick + slow      // a long glide that runs into the next one
                turn -= quick; cruise -= slow
                wanted = Self.glide + (dt > 0 ? step / dt : 0)
                usual = pace * drums + 3.5 / Double(lapSyllables) * (1 - drums)      // singing runs at three or four syllables a second
            } else { turn = 0; cruise = 0; sinceSung = 100; run = 0; singing = false; drums = 1 }
            pull += (wanted - pull) * (1 - exp(-dt / 0.022)); speed += (pull - speed) * (1 - exp(-dt / 0.022))
            rush = speed / usual
        }
        heardSung = sung?.count; heardSong = sung?.song ?? 0
        laps += speed * dt
        phase = (phase + speed * dt).truncatingRemainder(dividingBy: 1)
        return Float(flash)
    }
}
