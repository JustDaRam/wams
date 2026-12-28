import SwiftUI

/// How lyrics move. Every style is worked out from the song's position alone, so pausing and skipping always look right.
enum LyricStyle: String, CaseIterable {
    case flow = "Flow"
    case kinetic = "Kinetic", stack = "Word by word", reveal = "Reveal", depth = "Depth"
    case spray = "Spray", stars = "Constellation", formation = "Formations", subtitle = "Subtitles"
    case billboard = "Billboard", lens = "Lens", icons = "Pictures", lensIcons = "Lens with pictures", wall = "Rising wall", glide = "Glide", reels = "Reels", silk = "Soft focus"
    case code = "Code", board = "Departures", plan = "Blueprint", studio = "Studio", neon = "Neon", showreel = "Showreel"
    case skyline = "Skyline", space = "Space"
    case typed = "Typed", typedIcons = "Typed with pictures", branches = "Branches", web = "Web"
    case messages = "Messages", payments = "Payments", map = "City walk", alerts = "Notifications"
    case record = "Record", rose = "Rose"
}
enum WordEffect: String, CaseIterable { case fade = "Fade", rise = "Rise", pop = "Pop", focus = "Focus" }

struct LyricLook: Equatable {
    var style = LyricStyle.kinetic, effect = WordEffect.rise
    var font = "Rounded", size = 56.0            // points on a screen 900 points tall
    var x = 0.5, y = 0.5
    var text = SIMD4<Float>(1, 1, 1, 1), highlight = SIMD4<Float>(1, 0.48, 0.35, 1), second = SIMD4<Float>(0.07, 0.79, 0.7, 1)
    var speed = 1.0, backdrop = 0.0
    var full = true                              // whether scenes may fill the whole room, or keep to a card
    var title = ""                               // the song, for screens that name it

    /// The same hue, lightened until it can be read over anything dark.
    static func readable(_ c: SIMD4<Float>) -> SIMD4<Float> {
        func light(_ c: SIMD4<Float>) -> Float { 0.3 * c.x + 0.59 * c.y + 0.11 * c.z }
        let top = max(c.x, c.y, c.z, 0.01)
        var out = c / top; out.w = 1             // full strength first, then toward white
        let l = light(out), want: Float = 0.62
        if l < want { out += (SIMD4(1, 1, 1, 1) - out) * ((want - l) / (1 - l)) }
        return out
    }

    func with(_ s: LyricStyle) -> LyricLook { var l = self; l.style = s; return l }
    static let fonts = ["Rounded", "System", "Serif", "Avenir Next", "Futura", "Didot", "Helvetica Neue", "Georgia", "American Typewriter", "Menlo"]
    private static var made: [String: NSFont] = [:]
    /// The font at 100 points, kept, since making one is slow.
    var face100: NSFont {
        if let f = Self.made[font] { return f }
        let f = face(100); Self.made[font] = f; return f
    }
    /// The font at the size `text` needs to sit well beside English words.
    func face(for text: String) -> NSFont {
        guard let k = Script.of(text)?.scale else { return face100 }
        let key = "\(font)|\(k)"
        if let f = Self.made[key] { return f }
        let f = NSFont(descriptor: face100.fontDescriptor, size: 100 * k) ?? face100; Self.made[key] = f; return f
    }
    private func face(_ points: Double) -> NSFont {
        let base = NSFont.systemFont(ofSize: points, weight: .bold)
        func design(_ d: NSFontDescriptor.SystemDesign) -> NSFont { base.fontDescriptor.withDesign(d).flatMap { NSFont(descriptor: $0, size: points) } ?? base }
        switch font {
        case "System": return base
        case "Plain": return .systemFont(ofSize: points, weight: .medium)
        case "Strong": return .systemFont(ofSize: points, weight: .semibold)
        case "Code": return .monospacedSystemFont(ofSize: points, weight: .medium)
        case "Rounded": return design(.rounded)
        case "Serif": return design(.serif)
        default: return NSFontManager.shared.font(withFamily: font, traits: .boldFontMask, weight: 9, size: points) ?? NSFont(name: font, size: points) ?? base
        }
    }
}

/// One word, placed for one frame.
struct Placed: Equatable {
    var text: String, at: CGPoint, points: Double, width: Double
    var scale = 1.0, turn = 0.0, alpha = 1.0, blur = 0.0
    var lit = 0.0                                // 1 while it is being sung
    var wipe = 1.0                               // how much of it has been uncovered, left to right
    var yaw = 0.0
    var sung = false
    var whole = "", id = 0                       // the word a single letter belongs to, and which copy this is
    var ink: SIMD4<Float>?, font: String?        // its own color and font, when the style sets them
    var under: Double?, glow: Double?            // how visible the part not yet uncovered is; its own strength of glow
    var soft = false                             // a lighter shadow, for large quiet type
    var line = -1                                // which line it belongs to, for clicking
    var flat = false, clipped = false            // no shadow or glow; cut off at the stage's clip
    var over = false                             // clipped, yet drawn above the panes in front
    var owner: String { whole.isEmpty ? text : whole }
}
/// A filled, rounded rectangle behind everything else.
struct Pane: Equatable { var at: CGPoint, size: CGSize, corner = 0.0, color = SIMD4<Float>(), clipped = false
    var glass = 0.0                              // how strongly its edges catch the light
    var real = false, front = false              // backed by macOS's own glass; drawn over the clipped things
    var turn = 0.0
}
/// Dots and lines drawn behind the words.
struct Mark: Equatable { var from: CGPoint, to: CGPoint?, size = 2.0, alpha = 1.0, lit = 1.0, ink: SIMD4<Float>? = nil, clipped = false, plain = false }

struct Stage {
    var words: [Placed] = [], marks: [Mark] = [], panes: [Pane] = []
    var clip: CGRect?, clipCorner = 0.0
    var smear = CGVector.zero                    // how far the camera moved this frame, drawn as motion blur
    var mood: SIMD4<Float>?                      // the color of the room, for styles that fill the screen
    /// Some scenes want an exact color all over instead of a tint in the dark; those say so with a 2 at the end.
    var paper: SIMD4<Float>? { Self.paper(mood) }
    static func paper(_ m: SIMD4<Float>?) -> SIMD4<Float>? { m.flatMap { $0.w > 1.5 ? SIMD4($0.x, $0.y, $0.z, 1) : nil } }

    static func smooth(_ x: Double) -> Double { let k = min(max(x, 0), 1); return k * k * (3 - 2 * k) }
    static func out(_ x: Double) -> Double { let k = 1 - min(max(x, 0), 1); return 1 - k * k * k }
    /// Something set down gently: soft at the start, soft at the end, there by 1.
    static func land(_ x: Double) -> Double { x <= 0 ? 0 : Swift.min(1, 1.012 * (1 - (1 + 6.4 * x) * exp(-6.4 * x))) }
    /// A steady made-up number from 0 to 1 for each seed.
    static func chance(_ a: Int, _ b: Int = 0) -> Double { let v = sin(Double(a) * 127.1 + Double(b) * 311.7) * 43758.5453; return v - v.rounded(.down) }

    private static var widths: [String: Double] = [:]
    static func width(_ s: String, _ look: LyricLook, _ points: Double) -> Double {
        let key = look.font + "|" + s
        if let w = widths[key] { return w * points / 100 }
        if widths.count > 4000 { widths.removeAll() }
        let w = s.hasPrefix("sf:") ? Double(Icon.picture(s, 100)?.size.width ?? 100) : Double((s as NSString).size(withAttributes: [.font: look.face(for: s)]).width)
        widths[key] = w
        return w * points / 100
    }

    private static var outlines: [String: [CGPoint]] = [:]
    /// Points spread along a word's letters, measured from its center, for a font size of 1.
    static func outline(_ s: String, _ look: LyricLook, count: Int = 90) -> [CGPoint] {
        let key = "\(count)|\(look.font)|\(s)"
        if let p = outlines[key] { return p }
        if outlines.count > 600 { outlines.removeAll() }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: look.face(for: s)]))
        var all: [CGPoint] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run), font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &at)
            for i in 0..<n {
                var pen = CGPoint.zero
                func go(_ to: CGPoint) {
                    let steps = max(1, Int(hypot(to.x - pen.x, to.y - pen.y) / 4))
                    for k in 1...steps { let f = Double(k) / Double(steps); all.append(CGPoint(x: at[i].x + pen.x + (to.x - pen.x) * f, y: -(pen.y + (to.y - pen.y) * f))) }
                    pen = to
                }
                CTFontCreatePathForGlyph(font, glyphs[i], nil)?.applyWithBlock { e in
                    let p = e.pointee.points
                    switch e.pointee.type {
                    case .moveToPoint: pen = p[0]
                    case .addLineToPoint: go(p[0])
                    case .addQuadCurveToPoint: go(p[1])
                    case .addCurveToPoint: go(p[2])
                    default: break
                    }
                }
            }
        }
        let wide = CTLineGetTypographicBounds(line, nil, nil, nil)
        let pick = all.isEmpty ? [] : (0..<count).map { all[Int(chance($0, 7) * Double(all.count - 1))] }
        let points = pick.map { CGPoint(x: ($0.x - wide / 2) / 100, y: ($0.y + 35) / 100) }
        outlines[key] = points
        return points
    }

    /// Rows of words, centered on zero.
    static func rows(_ words: [String], _ look: LyricLook, _ points: [Double], max wide: Double, leading: Double) -> [(CGPoint, Double, Double)] {
        var rows: [[Int]] = [[]], used = 0.0
        let sizes = words.indices.map { i -> Double in min(points[i], points[i] * wide / Swift.max(width(words[i], look, points[i]), 1)) }
        let w = words.indices.map { width(words[$0], look, sizes[$0]) }
        for i in words.indices {
            let gap = sizes[i] * 0.3
            if used > 0, used + gap + w[i] > wide { rows.append([]); used = 0 }
            used += (used > 0 ? gap : 0) + w[i]; rows[rows.count - 1].append(i)
        }
        var out = [(CGPoint, Double, Double)](repeating: (.zero, 0, 0), count: words.count)
        let heights = rows.map { r in (r.map { sizes[$0] }.max() ?? 0) * leading }
        var y = -heights.reduce(0, +) / 2
        for (r, h) in zip(rows, heights) {
            var x = -(r.reduce(0) { $0 + w[$1] } + r.dropFirst().reduce(0) { $0 + sizes[$1] * 0.3 }) / 2
            for (k, i) in r.enumerated() {
                if k > 0 { x += sizes[i] * 0.3 }
                out[i] = (CGPoint(x: x + w[i] / 2, y: y + h / 2), sizes[i], w[i]); x += w[i]
            }
            y += h
        }
        return out
    }

    /// Everything on stage when the song is at `t`. `beat` is 0 to 1.
    static func at(_ t: Double, _ lyrics: Lyrics, _ look: LyricLook, size: CGSize, beat: Double = 0, pointer: CGPoint? = nil) -> Stage {
        var s = Stage()
        if look.style == .flow { return flow(t, lyrics, look, size: size, beat: beat) }
        if look.style.film { return film(t, lyrics, look, size: size, beat: beat) }
        if look.style == .glide { return glide(t, lyrics, look, size: size) }
        guard let now = lyrics.line(at: t), size.width > 1 else { return s }
        if look.style.lasting { return scene(now, lyrics, t, look, size, beat, pointer) }
        for i in Swift.max(0, now - 1)...now {
            let come = (t - lyrics.enters(i)) / 0.4 * look.speed, go = (t - lyrics.leaves(i)) / 0.4 * look.speed
            if go < 1 { s.add(i, lyrics, t, look, size, beat, smooth(come), smooth(go)) }
        }
        return s
    }

    private mutating func add(_ n: Int, _ lyrics: Lyrics, _ t: Double, _ look: LyricLook, _ size: CGSize, _ beat: Double, _ come: Double, _ go: Double) {
        let line = lyrics.lines[n], words = line.words, texts = words.map(\.text)
        let unit = size.height / 900, points = look.size * unit, wide = size.width * 0.82
        let here = CGPoint(x: size.width * look.x, y: size.height * look.y), show = come * (1 - go)
        /// How far into a word's entrance we are, and whether it is the one being sung.
        func into(_ i: Int, _ seconds: Double = 0.28) -> Double { Self.land((t - words[i].start) / seconds * look.speed) }
        func next(_ i: Int) -> Double { i + 1 < words.count ? words[i + 1].start : Swift.max(line.end, words[i].start + 0.4) }
        func lit(_ i: Int) -> Double { Self.smooth((t - words[i].start) / 0.09) * (1 - Self.smooth((t - next(i)) / 0.25)) }
        func place(_ i: Int, _ at: CGPoint, _ p: Double, _ w: Double) -> Placed {
            Placed(text: texts[i], at: CGPoint(x: here.x + at.x, y: here.y + at.y), points: p, width: w, lit: lit(i), sung: t >= words[i].start)
        }
        /// The chosen word effect, for styles whose words arrive as they are sung.
        func arrive(_ w: inout Placed, _ k: Double) {
            w.alpha *= Swift.min(1, k * 1.6); w.blur += (1 - k) * w.points * 0.09
            switch look.effect {
            case .fade: break
            case .rise: w.at.y += (1 - k) * w.points * 0.55
            case .pop: w.scale *= 1 + 0.55 * (1 - k)
            case .focus: w.blur += (1 - k) * w.points * 0.22
            }
        }

        switch look.style {
        case .kinetic:
            // Held words are set larger. Each lands as it is sung, a little askew, and kicks with the beat.
            let sizes = words.indices.map { i in points * (0.85 + 1.5 * Swift.min(Swift.max(next(i) - words[i].start - 0.18, 0), 0.75)) * (Self.chance(n, i + 20) > 0.6 ? 1.35 : 1) }
            let spots = Self.rows(texts, look, sizes, max: Swift.min(wide * 0.8, points * 7.5), leading: 0.98)
            for i in words.indices where t >= words[i].start {
                var w = place(i, spots[i].0, spots[i].1, spots[i].2)
                let k = into(i, 0.22)
                w.turn = (Self.chance(n, i) - 0.5) * 0.07
                w.scale = 1 + 0.2 * (1 - k) + 0.03 * beat * w.lit
                arrive(&w, k)
                w.alpha *= show; w.at.y -= go * points * 0.9; w.scale *= 1 + 0.12 * go
                self.words.append(w)
            }

        case .stack:
            // A column of single words climbs one place per word; the middle one is the word being sung.
            let climb = Cue.climb(words, t, look.speed)
            for i in words.indices where abs(Double(i) - climb) < 1.9 {
                let d = Double(i) - climb, off = abs(d), near = Swift.max(0, 1 - off)
                let p = Swift.min(points * 1.75, points * 1.75 * wide / Swift.max(Self.width(texts[i], look, points * 1.75), 1))
                var w = place(i, CGPoint(x: 0, y: d * points * (1.42 - 0.08 * off) - go * points * 0.8), p, Self.width(texts[i], look, p))
                w.scale = 0.52 + 0.48 * Self.smooth(near) - 0.1 * Swift.max(0, off - 1)
                w.alpha = show * (0.6 + 0.4 * near) * (1 - Self.smooth((off - 1) / 0.75))
                w.blur = (Swift.max(0, off - 1) * 0.16 + go * 0.1) * p; w.soft = true
                self.words.append(w)
            }

        case .reveal:
            // The line waits, barely there, and each word is uncovered for as long as it is sung.
            let spots = Self.rows(texts, look, texts.map { _ in points }, max: wide, leading: 1.24)
            for i in words.indices {
                var w = place(i, spots[i].0, spots[i].1, spots[i].2)
                let long = Swift.min(Swift.max(next(i) - words[i].start, 0.12), 1.4)
                w.wipe = Swift.min(Swift.max((t - words[i].start) / long, 0), 1)
                w.alpha = show; w.at.y += (1 - come) * points * 0.95 - go * points * 0.95
                self.words.append(w)
            }

        case .depth:
            // Words fly in from far behind the glass; the whole line swings slowly and then passes the viewer.
            let spots = Self.rows(texts, look, texts.map { _ in points * 1.1 }, max: wide * 0.8, leading: 1.2)
            let swing = sin(t * 0.55 * look.speed + Double(n) * 1.7) * 0.5
            for i in words.indices {
                let k = into(i, 0.45), far = (1 - k) * 5 + (t < words[i].start ? 1.5 : 0) - go * 0.55
                let x = spots[i].0.x * cos(swing), z = 1 + far + spots[i].0.x / size.width * sin(swing) * 0.9
                let zoom = 1 / Swift.max(z, 0.2), pull = zoom > 1 ? 1 : 0.3
                var w = place(i, CGPoint(x: x * (1 + (zoom - 1) * pull), y: spots[i].0.y * (1 + (zoom - 1) * pull) - (1 - Swift.min(zoom, 1)) * points * 1.1), spots[i].1, spots[i].2)
                w.scale = zoom; w.yaw = swing
                w.alpha = show * Swift.min(1, k * 1.3 + 0.0)
                w.blur = Swift.max(0, far - 0.4) * points * 0.03
                self.words.append(w)
            }

        case .spray:
            // Drops gather into each word as it is sung, and blow away when the line is over.
            let spots = Self.rows(texts, look, texts.map { _ in points * 1.1 }, max: wide * 0.85, leading: 1.2)
            for i in words.indices {
                let gather = Self.out((t - words[i].start + 0.3) / 0.42 * look.speed)
                guard gather > 0 else { continue }
                var w = place(i, spots[i].0, spots[i].1, spots[i].2)
                w.alpha = Self.smooth((gather - 0.72) / 0.28) * (1 - Self.smooth(go * 2.2)) * come
                let loose = (1 - gather) + go * go, fade = (gather < 1 ? 0.95 : 0) + (go > 0 ? 0.95 : 0) + 0.28 * w.lit
                if fade > 0.01 {
                    for (k, p) in Self.outline(texts[i], look).enumerated() {
                        let a = Self.chance(k, i + n * 31) * 2 * .pi, r = (0.4 + 1.9 * Self.chance(k, i + 99)) * points * 2.4
                        let shimmer = w.lit * points * 0.05 * (1 + beat * 2) * sin(t * 7 + Double(k))
                        self.marks.append(Mark(from: CGPoint(x: w.at.x + p.x * spots[i].1 + cos(a) * (r * loose + shimmer),
                                                             y: w.at.y + p.y * spots[i].1 + sin(a) * (r * loose * 0.8 + shimmer) - go * points * 1.2),
                                               to: nil, size: points * (0.032 + 0.045 * Self.chance(k, 3)), alpha: Swift.min(1, fade) * (1 - go) * Swift.min(1, gather * 2), lit: Self.chance(k, 5)))
                    }
                }
                self.words.append(w)
            }

        case .stars:
            // Each word is a star. Singing it lights the star and draws the line that joins it to the last.
            let count = words.count, span = Swift.min(wide, Double(count) * points * 3.4), perRow = Swift.max(2, Swift.min(count, 6)), rowCount = (count + perRow - 1) / perRow
            func star(_ i: Int) -> CGPoint {
                let r = i / perRow, inRow = Swift.min(perRow, count - r * perRow), c = i % perRow
                let across = inRow > 1 ? Double(c) / Double(inRow - 1) - 0.5 : 0
                return CGPoint(x: (r % 2 == 0 ? across : -across) * span * 0.84,
                               y: (Double(r) - Double(rowCount - 1) / 2) * points * 2.7 + (c % 2 == 0 ? -0.42 : 0.42) * points + (Self.chance(n, i) - 0.5) * points * 0.4)
            }
            let drift = CGPoint(x: sin(t * 0.3) * points * 0.12, y: cos(t * 0.23) * points * 0.12)
            func real(_ p: CGPoint) -> CGPoint { CGPoint(x: here.x + p.x + drift.x, y: here.y + p.y + drift.y) }
            for i in words.indices {
                let p = real(star(i)), k = into(i), twinkle = 0.75 + 0.25 * sin(t * 3 + Double(i) * 2.1)
                if i > 0, k > 0 {
                    let q = real(star(i - 1))
                    self.marks.append(Mark(from: q, to: CGPoint(x: q.x + (p.x - q.x) * k, y: q.y + (p.y - q.y) * k), size: 1.6 * unit, alpha: show * 0.7, lit: 0.6))
                }
                self.marks.append(Mark(from: p, to: nil, size: points * (0.045 + 0.075 * k + 0.07 * beat * lit(i)), alpha: show * (0.3 * twinkle + 0.7 * k), lit: k))
                guard k > 0 else { continue }
                let room = span * 0.84 / Double(Swift.max(1, perRow - 1)) * 1.45, full = Self.width(texts[i], look, points * 0.92)
                let size = points * 0.92 * Swift.min(1, room / Swift.max(full, 1))
                var w = Placed(text: texts[i], at: CGPoint(x: p.x, y: p.y + (i % perRow % 2 == 0 ? -1 : 1) * points * 0.72), points: size, width: Self.width(texts[i], look, size), lit: lit(i), sung: true)
                arrive(&w, k); w.alpha *= show
                self.words.append(w)
            }
            for k in 0..<26 {
                let p = CGPoint(x: here.x + (Self.chance(k, n) - 0.5) * span * 1.15, y: here.y + (Self.chance(k, n + 50) - 0.5) * points * (3.6 + 2.4 * Double(rowCount)))
                self.marks.append(Mark(from: p, to: nil, size: points * 0.02 * (0.6 + Self.chance(k, 9)), alpha: show * (0.25 + 0.3 * sin(t * 2 + Double(k))), lit: 0.2))
            }

        case .formation:
            // Words step out of a plain row into a shape, a new one for every line.
            var p = points, w = texts.map { Self.width($0, look, p) }
            let row = w.reduce(0, +) + Double(words.count - 1) * p * 0.34
            if row > wide { p *= wide / row; w = w.map { $0 * wide / row } }
            let full = Swift.min(row, wide)
            var x = -full / 2
            for i in words.indices {
                let mid = x + w[i] / 2, f = mid / Swift.max(full / 2, 1); x += w[i] + p * 0.34
                var to = CGPoint(x: mid, y: 0), turn = 0.0
                let tall = Swift.min(full * 0.2, points * 3)
                switch n % 5 {
                case 0: to.y = (f * f - 0.5) * tall; turn = atan(4 * f * tall / Swift.max(full, 1))                          // arch
                case 1: to.y = sin(f * .pi * 1.5 + t * 1.2 * look.speed) * tall * 0.4; turn = 0.12 * cos(f * .pi * 1.5 + t * 1.2 * look.speed)   // wave
                case 2: to.y = f * tall * 0.75                                                                            // stairs
                case 3: to.y = (0.5 - f * f) * tall; turn = -atan(4 * f * tall / Swift.max(full, 1))                         // bowl
                default: to.y = (i % 2 == 0 ? -1 : 1) * p * 0.75                                                          // zigzag
                }
                let k = into(i, 0.4)
                var word = place(i, CGPoint(x: mid * (1 + 0.15 * go), y: to.y * k + (1 - come) * points * 1.4 - go * points * 1.2), p, w[i])
                word.turn = turn * k; word.scale = 1 + 0.16 * word.lit * (1 + 0.4 * beat)
                word.alpha = show * (0.28 + 0.72 * k)
                self.words.append(word)
            }

        case .subtitle:
            let spots = Self.rows(texts, look, texts.map { _ in points * 0.62 }, max: wide * 0.8, leading: 1.3)
            for i in words.indices {
                var w = place(i, spots[i].0, spots[i].1, spots[i].2)
                w.alpha = show; w.under = 0.5; w.wipe = Swift.min(Swift.max((t - words[i].start) / Swift.min(Swift.max(next(i) - words[i].start, 0.12), 1.4), 0), 1)
                self.words.append(w)
            }

        case .flow: break
        default: perform(Cue(n, lyrics, t, look, size, beat, come: come, go: go))
        }
    }

    /// The area the words cover.
    var bounds: CGRect? {
        let r = words.filter { $0.alpha > 0.02 }.map { w -> CGRect in
            let a = w.width * w.scale, b = w.points * w.scale * 1.15
            return CGRect(x: w.at.x - a / 2, y: w.at.y - b / 2, width: a, height: b)
        }
        return r.first.map { f in r.dropFirst().reduce(f) { $0.union($1) } }
    }
}
