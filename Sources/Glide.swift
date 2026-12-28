import SwiftUI

/// Short phrases that come into focus letter by letter. When the next phrase starts, the last one lifts out of its way and melts.
extension Stage {
    private struct Phrase { var line: Int, words: Range<Int>, enters: Double, rests: Double }

    /// Two or three words at a time, split where the singer pauses.
    private static func phrases(near now: Int, _ l: Lyrics) -> [Phrase] {
        var out: [Phrase] = []
        for n in Swift.max(0, now - 1)...Swift.min(l.lines.count - 1, now + 1) {
            let w = l.lines[n].words
            var a = 0
            while a < w.count {
                var b = a + 1, long = w[a].text.weight
                while b < w.count, b - a < 3, long + w[b].text.weight <= 15, w[b].start - w[b - 1].start < 1.1 { long += w[b].text.weight; b += 1 }
                let end = b < w.count ? w[b].start : Swift.max(l.lines[n].end, w[b - 1].start + 0.5)
                out.append(Phrase(line: n, words: a..<b, enters: w[a].start - 0.2, rests: end + 1)); a = b
            }
        }
        return out
    }

    static func glide(_ t: Double, _ lyrics: Lyrics, _ look: LyricLook, size: CGSize) -> Stage {
        var s = Stage()
        guard size.width > 1, let now = lyrics.line(at: t) else { return s }
        let all = phrases(near: now, lyrics), pace = look.speed
        for (k, ph) in all.enumerated() where t > ph.enters - 0.1 {
            let after = all[(k + 1)...], up = after.reduce(0) { $0 + spring((t - $1.enters) * pace, 16) }
            let gone = after.first.map { smooth(((t - $0.enters) * pace - 0.4) / 0.7) } ?? 0, rest = smooth((t - ph.rests) / 0.6)
            let show = (1 - 0.22 * Swift.min(up, 1)) * (1 - gone) * (1 - rest) * (1 - smooth((up - 1) / 0.7))
            guard show > 0.01 else { continue }
            let c = Cue(ph.line, lyrics, t, look, size, 0, come: 1, go: 0)

            // One row, set out in full from the start so nothing shifts as words join it.
            func row(_ p: Double) -> (items: [(word: Int, icon: String?, x: Double, wide: Double)], wide: Double) {
                var x = 0.0, items: [(Int, String?, Double, Double)] = []
                for i in ph.words {
                    if i > ph.words.lowerBound { x += p * 0.27 }
                    if let name = Icon.of(c.texts[i]) { let w = c.w(name, p * 0.8); items.append((i, name, x + w / 2, w)); x += w + p * 0.16 }
                    let w = c.w(c.texts[i], p); items.append((i, nil, x + w / 2, w)); x += w
                }
                return (items, x)
            }
            var p = c.points * 1.2, r = row(p)
            if r.wide > c.wide * 0.9 { p *= c.wide * 0.9 / r.wide; r = row(p) }
            let zoom = 1 - 0.13 * Swift.min(up, 1), lift = -up * p * 1.24, haze = Swift.max(gone, rest) * p * 0.09

            for item in r.items {
                let i = item.word, start = c.words[i].start, count = Double(c.texts[i].parts.count) + 1
                let step = Swift.min(0.034, (c.next(i) - start) * 0.55 / count), pictured = Icon.of(c.texts[i]) != nil
                func arrive(_ v: Placed, _ j: Double, _ x: Double) -> Placed? {
                    let begin = start - 0.07 + j * step, k = spring((t - begin) * pace, 15)
                    guard k > 0 else { return nil }
                    var v = v
                    v.at = CGPoint(x: c.here.x + x * zoom + (1 - k) * p * 0.2, y: c.here.y + lift + (1 - k) * p * 0.12)
                    v.scale = zoom * (0.94 + 0.06 * k); v.blur = (1 - k) * p * 0.15 + haze; v.alpha = smooth(k * 1.25) * show
                    // A light runs through the letters just after they land.
                    let since = t - begin, light = smooth(since / 0.1) * (1 - smooth((since - 0.16) / 0.5))
                    if v.ink == nil { v.ink = look.text + (look.highlight - look.text) * Float(light) }
                    v.glow = light * 0.22; v.soft = true; v.id += ph.line * 10000
                    return v
                }
                if let name = item.icon {
                    if let v = arrive(c.icon(name, 0, 0, p * 0.8, id: i, alpha: 1), 0, item.x - r.wide / 2) { s.words.append(v) }
                } else {
                    for (j, v) in c.letters(i, 0, 0, p).enumerated() {
                        if let q = arrive(v, Double(j) + (pictured ? 1.5 : 0), item.x - r.wide / 2 + v.at.x - c.here.x) { s.words.append(q) }
                    }
                }
            }
        }
        return s
    }
}
