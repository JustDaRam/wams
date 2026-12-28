import SwiftUI

/// Large lines on a soft spring. The line being sung is sharp and fills word by word; the others wait, dim and out of focus.
/// Like every style it is worked out from the song's position alone, so skipping and pausing always land in the right place.
extension Stage {
    /// How far a spring with no bounce has travelled, from 0 to 1, a time after being let go.
    static func spring(_ t: Double, _ stiff: Double = 8.5) -> Double { t <= 0 ? 0 : 1 - (1 + stiff * t) * exp(-stiff * t) }

    private struct Row { var line: Int, enters: Double, until: Double, rest: Bool }

    /// Lines near `now`, with a row of dots wherever the singing stops for a while.
    private static func rows(near now: Int, _ l: Lyrics) -> [Row] {
        var out: [Row] = []
        if now < 5, l.enters(0) > 3 { out.append(Row(line: -1, enters: 0, until: l.enters(0), rest: true)) }
        for i in Swift.max(0, now - 5)...Swift.min(l.lines.count - 1, now + 6) {
            let enters = l.enters(i), done = Swift.max(l.lines[i].end, l.lines[i].words.last!.start + 0.6) + 0.4
            out.append(Row(line: i, enters: enters, until: done, rest: false))
            if i + 1 < l.lines.count, l.enters(i + 1) - done > 3.5 { out.append(Row(line: i, enters: done, until: l.enters(i + 1), rest: true)) }
        }
        return out
    }

    static func flow(_ t: Double, _ lyrics: Lyrics, _ look: LyricLook, size: CGSize, beat: Double) -> Stage {
        var s = Stage()
        let last = lyrics.lines.count - 1, over = lyrics.leaves(last) + 1.5
        let seen = smooth(t / 0.6) * (1 - smooth((t - over) / 1.2))
        guard t >= 0, seen > 0, size.width > 1 else { return s }
        let now = lyrics.line(at: t) ?? 0, rows = rows(near: now, lyrics), here = rows.lastIndex { $0.enters <= t } ?? 0
        let unit = size.height / 900, p = look.size * unit, room = Swift.min(size.width * 0.82, p * 13), left = size.width * look.x - room / 2, step = p * 1.17

        // Where each row would sit if nothing moved.
        var cues: [Int: Cue] = [:], blocks: [Int: (at: [CGPoint], width: Double, height: Double)] = [:], sizes: [Int: [Double]] = [:], middle: [Double] = [], y = 0.0
        for (k, r) in rows.enumerated() {
            var h = p * 0.9
            if !r.rest {
                let q = Cue(r.line, lyrics, t, look, size, beat, come: 1, go: 0), fit = q.texts.map { q.fit($0, p, room) }
                let b = leftRows(zip(q.texts, fit).map { q.w($0, $1) }, gap: p * 0.265, max: room, step: step)
                cues[k] = q; sizes[k] = fit; blocks[k] = b; h = b.height
            }
            middle.append(y + h / 2); y += h + p * 0.52
        }

        for (k, r) in rows.enumerated() {
            // Rows below set off a moment later than the ones above, so the page moves like something soft.
            let late = Double(Swift.min(Swift.max(k - here + 1, 0), 6)) * 0.035, stiff = 8.5 * look.speed
            var focus = middle[0]
            for j in rows.indices.dropFirst() where rows[j].enters < t { focus += (middle[j] - middle[j - 1]) * spring(t - rows[j].enters - late, stiff) }
            let come = k == 0 && r.enters <= 0 ? 1 : spring(t - r.enters, stiff), next = k + 1 < rows.count ? spring(t - rows[k + 1].enters, stiff) : 0
            let active = come * (1 - next), away = middle[k] - focus, top = size.height * look.y + away
            let edge = smooth(1.35 - abs(away) / (size.height * 0.34)) * seen
            guard edge > 0.01 else { continue }

            if r.rest {
                // Three dots breathe and fill until the singing comes back.
                let k = Swift.min(Swift.max((t - r.enters) / Swift.max(r.until - r.enters - 0.3, 0.1), 0), 1), breath = 1 + 0.12 * sin(t * 2.4) + 0.06 * beat
                for d in 0..<3 {
                    let lit = smooth(k * 3 - Double(d))
                    s.marks.append(Mark(from: CGPoint(x: left + p * (0.2 + 0.42 * Double(d)), y: top), to: nil, size: p * 0.115 * breath * (0.5 + 0.5 * active), alpha: edge * active * (0.28 + 0.72 * lit), lit: 1, ink: look.text, plain: true))
                }
                continue
            }
            let q = cues[k]!, block = blocks[k]!, scale = 0.955 + 0.045 * active
            let blur = (1 - active) * Swift.min(abs(away) / step, 4) * p * 0.02
            for i in q.texts.indices {
                let start = q.words[i].start, long = Swift.max(q.next(i) - start, 0.12), fill = Swift.min(Swift.max((t - start) / Swift.min(long, 2.4), 0), 1)
                let x = left + (block.at[i].x + block.width / 2) * scale, yy = top + block.at[i].y * scale, size = sizes[k]![i]
                let under = 0.34, held = long > 0.95 && (2...9).contains(q.texts[i].parts.count)
                // A sung word rises a little and stays up until its line is over.
                let rise = smooth((t - start) / Swift.min(long, 0.7)) * active * p * 0.045
                if held, active > 0.02, t >= start - 0.05, t < start + long + 0.5 {
                    // A held note swells through the word one letter at a time.
                    let n = Double(q.texts[i].parts.count), swell = Swift.min((long - 0.95) / 1.2, 1) * 0.5 + 0.5
                    for (j, var v) in q.letters(i, 0, 0, size).enumerated() {
                        let f = Swift.min(Swift.max(fill * n - Double(j), 0), 1), reach = Double(j) / n * long * 0.75
                        let wave = smooth((t - start - reach) / 0.35) * (1 - smooth((t - start - reach - 0.3) / Swift.max(long * 0.5, 0.35)))
                        v.at = CGPoint(x: x + (v.at.x - q.here.x) * scale * (1 + 0.035 * swell * wave), y: yy - rise - wave * swell * p * 0.05)
                        v.scale = scale * (1 + 0.09 * swell * wave); v.wipe = f; v.under = under; v.ink = look.text; v.glow = wave * swell * active * 0.75
                        v.alpha = edge; v.blur = blur; v.soft = true; v.id += r.line * 1000; v.line = r.line
                        s.words.append(v)
                    }
                } else {
                    var v = q.word(i, 0, 0, size)
                    v.at = CGPoint(x: x, y: yy - rise); v.scale = scale; v.ink = look.text; v.glow = 0; v.blur = blur; v.id = r.line * 1000 + i + 1000; v.line = r.line; v.soft = true
                    // Leaving lines fade as a whole; a line being sung fills word by word.
                    v.wipe = fill; v.under = under; v.alpha = edge * (0.62 + 0.38 * active)
                    if fill >= 1 { v.under = nil; v.alpha = edge * (0.3 + 0.7 * active) }
                    s.words.append(v)
                }
            }
        }
        return s
    }
}
