import SwiftUI

/// A scene seen through a camera. Everything is placed in the scene's own space; the camera decides where that lands on screen.
/// It snaps to each word as it is sung, creeps closer while it waits, and whips across to the next scene.
struct Film {
    typealias Aim = (x: Double, y: Double, z: Double)
    var s = Stage()
    let c: Cue, r: CGRect, k: Double, show: Double, since: Double, push: CGVector, beat: Double
    var cam: Aim = (0, 0, 1)
    private var id: Int
    var n: Int { c.n }
    /// The room with the part behind the clock, for what fills the wall.
    var all: CGRect { c.look.full ? CGRect(x: r.minX, y: 0, width: r.width, height: r.maxY) : r }
    var t: Double { c.t }
    static let white = SIMD4<Float>(1, 1, 1, 1)

    init(_ c: Cue, _ r: CGRect, _ k: Double, show: Double, since: Double, push: CGVector, beat: Double) {
        self.c = c; self.r = r; self.k = k; self.show = show; self.since = since; self.push = push; self.beat = beat; id = 20_000 + c.n * 100_000
    }

    /// Follows one aim per word. Each word adds its own quick push, so fast singing blends into one sweep.
    mutating func aim(_ a: [Aim]) {
        func at(_ t: Double, _ since: Double) -> Aim {
            var v = a[0]
            for i in 1..<max(a.count, 1) where i < c.words.count {
                let g = Stage.spring(t - c.words[i].start + 0.06, 21)
                v.x += (a[i].x - a[i - 1].x) * g; v.y += (a[i].y - a[i - 1].y) * g; v.z += (a[i].z - a[i - 1].z) * g
            }
            v.z *= 1 + 0.07 * (1 - exp(-max(0, since) / 2.2)); return v
        }
        cam = at(t, since); let was = at(t - 1 / 60, since - 1 / 60)
        s.smear.dx += (was.x - cam.x) * cam.z; s.smear.dy += (was.y - cam.y) * cam.z
        cam.z *= 1 + 0.012 * beat
    }
    func screen(_ x: Double, _ y: Double, far: Double = 1) -> CGPoint { CGPoint(x: r.midX + (x - cam.x * far) * cam.z + push.dx, y: r.midY + (y - cam.y * far) * cam.z + push.dy) }
    /// Things fade just before the edge of the room, so nothing is ever cut in half.
    func edge(_ p: CGPoint, _ w: Double, _ h: Double) -> Double {
        Stage.smooth((min(p.x - r.minX, r.maxX - p.x) - w / 2) / (r.width * 0.035)) * Stage.smooth((min(p.y - r.minY, r.maxY - p.y) - h / 2) / (r.height * 0.1))
    }

    /// One piece of text whose left end is at `x`.
    mutating func put(_ text: String, _ x: Double, _ y: Double, _ p: Double, _ ink: SIMD4<Float>?, _ alpha: Double, font: String = "Code", blur: Double = 0, far: Double = 1,
                      turn: Double = 0, glow: Double? = nil, lit: Double = 0, whole: String = "", wipe: Double = 1, sung: Bool = false) {
        id += 1
        let w = c.w(text.hasPrefix("ol:") ? String(text.dropFirst(3)) : text, p, font), at = screen(x + w / 2, y, far: far)
        guard abs(at.x - r.midX) < r.width, abs(at.y - r.midY) < r.height else { return }
        let a = alpha * show * edge(at, whole.isEmpty ? w * cam.z : min(w * cam.z, r.width * 0.6), p * cam.z * 0.5)
        guard a > 0.01 else { return }
        s.words.append(Placed(text: text, at: at, points: p, width: w, scale: cam.z, turn: turn, alpha: a, blur: blur, lit: lit, wipe: wipe, sung: sung, whole: whole, id: id, ink: ink, font: font, under: wipe < 1 ? 0 : nil, glow: glow, flat: glow == nil))
    }
    mutating func row(_ pieces: [Code.Piece], _ x: Double, _ y: Double, _ p: Double, ink: SIMD4<Float>? = nil, alpha: Double = 0.7, blur: Double = 0, far: Double = 1) {
        let em = c.w("m", p, "Code"); for q in pieces { put(q.text, x + Double(q.col) * em, y, p, ink ?? q.ink, alpha, blur: blur, far: far) }
    }
    mutating func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: SIMD4<Float>, _ a: Double, corner: Double = 0, far: Double = 1) {
        let at = screen(x + w / 2, y, far: far), W = w * cam.z, H = h * cam.z
        guard abs(at.x - r.midX) < r.width / 2 + W / 2, abs(at.y - r.midY) < r.height / 2 + H / 2 else { return }
        // Cut to the room's sides, then fade towards its top and bottom.
        let left = max(at.x - W / 2, r.minX), right = min(at.x + W / 2, r.maxX), v = a * show * Stage.smooth((min(at.y - r.minY, r.maxY - at.y) - H * 0.2) / (r.height * 0.1))
        if right > left, v > 0.01 { s.panes.append(Pane(at: CGPoint(x: (left + right) / 2, y: at.y), size: CGSize(width: right - left, height: H), corner: corner * cam.z, color: SIMD4(color.x, color.y, color.z, Float(v)))) }
    }
    /// A stripe across the whole room.
    mutating func band(_ y: Double, _ h: Double, _ color: SIMD4<Float>, _ a: Double) {
        let at = CGPoint(x: r.midX, y: screen(0, y).y), H = h * cam.z, v = a * show * Stage.smooth((min(at.y - r.minY, r.maxY - at.y) - H * 0.3) / (r.height * 0.1))
        if v > 0.01 { s.panes.append(Pane(at: at, size: CGSize(width: r.width - (c.look.full ? 0 : 4), height: H), color: SIMD4(color.x, color.y, color.z, Float(v)))) }
    }
    /// A straight line, level or upright, cut to the room.
    mutating func rule(_ a: CGPoint, _ b: CGPoint, _ size: Double, _ ink: SIMD4<Float>, _ alpha: Double, far: Double = 1) {
        var p = screen(a.x, a.y, far: far), q = screen(b.x, b.y, far: far)
        if (abs(p.y - q.y) < 0.01 && (p.y < all.minY || p.y > all.maxY)) || (abs(p.x - q.x) < 0.01 && (p.x < r.minX || p.x > r.maxX)) { return }
        p = CGPoint(x: min(max(p.x, r.minX), r.maxX), y: min(max(p.y, all.minY), all.maxY)); q = CGPoint(x: min(max(q.x, r.minX), r.maxX), y: min(max(q.y, all.minY), all.maxY))
        if hypot(p.x - q.x, p.y - q.y) > 0.5 { s.marks.append(Mark(from: p, to: q, size: size * cam.z, alpha: alpha * show, lit: 0, ink: ink, plain: true)) }
    }

    /// Where each word ends when the line is typed at `x`, in letters.
    var ends: [Double] { var n = 0.0; return c.texts.map { n += c.w($0, 100, "Code") / c.w("m", 100, "Code") + 1; return n - 1 } }

    /// The line being sung, letter by letter, with its cursor. Returns how many letters are there.
    @discardableResult mutating func type(_ x: Double, _ y: Double, _ p: Double, ink: SIMD4<Float>? = nil, font: String = "Code", late: Double = 0, cursor: Double = 0.12, outline: Bool = false, hot: SIMD4<Float>? = nil) -> Double {
        var at = x, col = 0.0, end = x, last = -9.0, room = c.w("m", p, font); let gap = font == "Code" ? room : p * 0.28; room *= cursor
        for i in c.texts.indices {
            let letters = c.texts[i].letters, start = c.words[i].start + late, pace = min(0.045, (c.next(i) - c.words[i].start) * 0.7 / Double(letters.count)) / c.look.speed
            for (j, l) in letters.enumerated() {
                let w = c.w(l, p, font), when = start + Double(j) * pace
                if t >= when {
                    // Each letter lands a touch large and bright, then settles.
                    let fresh = exp(-(t - when) * 11), was = cam.z, lit = c.lit(i)
                    let base = ink ?? Self.white, color = hot.map { base + ($0 - base) * Float(max(lit, fresh)) } ?? base
                    put(outline ? "ol:" + l : l, at, y, p, color, 1, font: font, glow: outline ? 0.35 + 0.45 * lit : 0.1 + 0.45 * max(lit, fresh * 0.8), lit: lit, whole: c.texts[i], sung: true)
                    if let m = s.words.indices.last, s.words[m].whole == c.texts[i] { s.words[m].scale = was * (1 + 0.16 * fresh) }
                    end = at + w; last = when; col += 1
                } else { put("", at, y, p, nil, 0) }
                at += w
            }
            at += gap; if t >= start { col += 1 }
        }
        if t - last < 0.3 || (t * 1.7).truncatingRemainder(dividingBy: 1) < 0.55 { box(end + p * 0.03, y, room, p * 1.12, hot ?? ink ?? c.look.highlight, 1) }
        return end
    }

    // MARK: What each style needs drawn ahead of time

    static func props(_ l: Lyrics, _ n: Int, _ style: LyricStyle) -> [(words: [String], font: String, big: Bool)] {
        let near = l.lines[max(0, n - 3)...min(n + 2, l.lines.count - 1)].flatMap { $0.words.map(\.text) }, letters = Array(Set(near.flatMap(\.letters)))
        switch style {
        case .code: return [(marks + near + Array(Set((n...min(n + 1, l.lines.count - 1)).flatMap(Code.near))), "Code", false), (n % 7 == 3 || n % 7 == 4 ? Code.notes + Code.places : [], "Plain", false), (letters.map { "ol:" + $0 } + ["say(\"", "\")", "('", "')"], "Code", true), (letters, "Plain", true)]
        case .board: return [(alphabet + letters.filter { $0.utf8.count > 1 }, "Code", true)]
        case .plan: return [(near.map { "ol:" + $0 } + near, "Strong", true)]
        case .neon: return [(near.map { "ol:" + $0 }, "Rounded", true)]
        case .showreel: return ahead(l, n)
        case .skyline: return [(near.map { "ol:" + $0 } + near, "Avenir Next", true)]
        case .space: return [(near.map { "ol:" + $0 } + near, "System", true)]
        default: return [(near, "Strong", true)]
        }
    }
    static let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:'".map(String.init)
    /// The few bits of program that hold the lyric itself.
    static let marks = ["say(\"", "\")", "line", "=", "\"", "+", "-", ">", "verse.0:", "verse.1:", "verse.2:"]
}

extension Stage {
    static func film(_ t: Double, _ lyrics: Lyrics, _ look: LyricLook, size: CGSize, beat: Double) -> Stage {
        var out = Stage()
        guard size.width > 1, let n = lyrics.line(at: t) else { return out }
        // On the desktop it is a card where the lyrics go. Anywhere else it fills the room it is given.
        let grow = look.size / 56, W = size.width, H = size.height
        var r = CGRect(x: 0, y: max(0, look.y * 2 - 1) * H, width: W, height: 0); r.size.height = H - r.minY
        var k = min(W / 1440, r.height / 760) * grow
        if !look.full {
            let w = min(W * 0.9, 760 * H / 900 * grow), h = min(w * 0.46, H * 0.9)
            r = CGRect(x: min(max(W * look.x - w / 2, 8), W - w - 8), y: min(max(H * look.y - h / 2, 8), H - h - 8), width: w, height: h); k = w / 1100
        }
        // The cut: the old scene is thrown off one side as the new one is thrown on from the other.
        let since = t - lyrics.enters(n), whip = look.style != .studio && look.style != .showreel && look.full, ways = [CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1)]
        let way = ways[n % 4], reach = way.dx != 0 ? r.width : r.height
        func arrive(_ v: Double) -> Double { v <= 0 ? 1 : exp(-v * 17) * (1 + v * 6) }
        func leave(_ v: Double) -> Double { let q = min(max(v / 0.09, 0), 1); return q * q }
        func scene(_ i: Int, _ shift: Double, _ speed: Double, _ show: Double) {
            let c = Cue(i, lyrics, t, look, size, beat, come: 1, go: 0)
            var f = Film(c, r, k, show: show, since: t - lyrics.enters(i), push: CGVector(dx: way.dx * reach * shift, dy: way.dy * reach * shift), beat: beat)
            switch look.style {
            case .board: f.board(lyrics)
            case .plan: f.plan()
            case .studio: f.studio(lyrics)
            case .neon: f.neon()
            case .showreel: f.showreel(lyrics)
            case .skyline: f.skyline()
            case .space: f.space()
            default: f.code(lyrics)
            }
            out.words += f.s.words; out.panes += f.s.panes; out.marks += f.s.marks
            if i == n { out.mood = f.s.mood; out.smear = CGVector(dx: f.s.smear.dx + way.dx * reach * speed, dy: f.s.smear.dy + way.dy * reach * speed) }
        }
        let rest = look.full ? 1 : 1 - smooth((t - lyrics.leaves(n)) / 0.4)
        guard rest > 0 else { return out }
        if !look.full { out.panes.append(Pane(at: CGPoint(x: r.midX, y: r.midY), size: r.size, corner: 26 * k, color: SIMD4(0.075, 0.08, 0.105, Float(0.9 * rest)), glass: 0.7 * rest)) }
        if whip, n > 0, since < 0.09 { scene(n - 1, leave(since), 0, 1 - 0.8 * leave(since)) }
        let come = whip ? 0.55 * arrive(since) : 0, was = whip ? 0.55 * arrive(since - 1 / 60) : 0
        scene(n, -come, was - come, whip ? min(1, max(0, since / 0.07)) : look.full ? 1 : rest * min(1, max(0, since / 0.12)))
        if look.full, look.style == .showreel { out.clip = CGRect(origin: .zero, size: size) }
        if !look.full {
            if let p = out.paper { out.panes[0].color = SIMD4(p.x, p.y, p.z, Float(0.97 * rest)) }
            // Nothing leaves the card, blur included.
            out.clip = r; out.clipCorner = 26 * k
            for i in out.words.indices { out.words[i].clipped = true }
            for i in out.panes.indices.dropFirst() { out.panes[i].clipped = true }
            for i in out.marks.indices { out.marks[i].clipped = true }
        }
        return out
    }
}

// MARK: Code

extension Film {
    mutating func code(_ lyrics: Lyrics) {
        let n = self.n, r = self.r, c = self.c, look = c.look, k = self.k
        let base = 30 * k, em = c.w("m", base, "Code"), step = base * 1.62, W = r.width, white = Self.white, ends = ends
        /// On the lock screen the lowest rows make way for the hint on how to sign in.
        func low(_ f: Film, _ y: Double, far: Double = 1) -> Double { look.full ? 1 - Stage.smooth((f.screen(0, y, far: far).y - r.maxY + r.height * 0.17) / (r.height * 0.06)) : 1 }
        /// The program around the lyric: numbered, colored, with a guide for every step it is set in.
        func filler(_ f: inout Film, skip: ClosedRange<Int>, alpha: Double, far: Double = 1, size: Double = 1, blur: Double = 0) {
            let many = Int(r.height / 2 / (step * size)) + 2, p = base * size
            for i in -many...many {
                let y = Double(i) * step * size, row = Code.place(n, i), sung = skip.contains(i)
                let alpha = alpha * low(f, y, far: far)
                if blur == 0 {
                    for (d, digit) in Code.number(row).enumerated() { f.put(String(digit), Double(d - 6) * em, y, p, sung ? white : Code.note, sung ? 0.6 : alpha * 0.7) }
                    if !sung { for d in 0..<Code.depth[row] { f.box((Double(d * 4) + 0.15) * em, y, 1.2 * k, step, Code.sign, 0.13) } }
                }
                if !sung { f.row(Code.rows[row], 0, y, p, alpha: alpha, blur: blur, far: far) }
            }
        }
        func words(_ i: Int) -> String { lyrics.lines[i].words.map(\.text).joined(separator: " ") }
        /// Keeps the end of each word in view, closing in as the line goes on.
        func follow(_ from: Double, _ letter: Double, _ near: Double, _ tight: Double, y: Double = 0) -> [Aim] {
            c.texts.indices.map { i in
                let z = near + (tight - near) * min(1, Double(i) / Double(max(2, min(c.texts.count - 1, 5)))), end = from + ends[i] * letter
                return (max(W * 0.34 / z, end - W * 0.22 / z), y, z)
            }
        }
        /// Very large type: one word at a time to the middle, each at its own distance.
        func large(_ letter: Double, _ before: Double) -> [Aim] {
            c.texts.indices.map { i in
                let end = (before + ends[i]) * letter, wide = c.w(c.texts[i], 100, "Code") / c.w("m", 100, "Code") * letter
                let z = min([1, 1.16, 0.92, 1.08][(i + n) % 4], W * 0.78 / wide)          // a long word is seen from further away
                return (end - wide / 2, 0, z)
            }
        }
        switch n % 7 {
        case 0:                                  // in the editor
            s.mood = SIMD4(0.52, 0.47, 0.62, 1); aim(follow(9 * em, em, 1.2, 1.75))
            band(0, step, white, 0.12); filler(&self, skip: 0...0, alpha: 0.58)
            put("say(\"", 4 * em, 0, base, Code.call, 1)
            let end = type(9 * em, 0, base, ink: Code.quote, hot: white); put("\")", end + em * 0.25, 0, base, Code.call, 1)
        case 1:                                  // one enormous line
            s.mood = SIMD4(0.56, 0.54, 0.6, 1); let p = 128 * k, one = c.w("m", p, "Code"); aim(large(one, 5))
            filler(&self, skip: 99...99, alpha: 0.2, far: 0.3, size: 1.35, blur: base * 0.12)
            band(0, p * 1.65, white, 0.1)
            put("say(\"", 0, 0, p, Code.call, 0.9, glow: 0.1)
            let end = type(5 * one, 0, p, hot: c.look.highlight); put("\")", end + one * 0.25, 0, p, Code.call, 0.9, glow: 0.1)
        case 2:                                  // a change: the last line out, this one in
            s.mood = SIMD4(0.38, 0.42, 0.6, 1); aim(follow(9 * em, em, 1.7, 1.25, y: -step * 0.5))
            let red = SIMD4<Float>(0.86, 0.1, 0.16, 1), green = SIMD4<Float>(0.08, 0.62, 0.2, 1), old = n > 0 ? words(n - 1) : ""
            for (i, color) in [(-1, red), (0, green), (3, red), (4, green), (-5, green)] { band(Double(i) * step, step, color, 0.72); put(color == red ? "-" : "+", -2 * em, Double(i) * step, base, white, 0.9) }
            filler(&self, skip: -1...0, alpha: 0.7)
            row(Code.cut("line = \"" + old + "\""), 0, -step, base, ink: SIMD4(1, 0.82, 0.82, 1), alpha: 0.8)
            put("line", 0, 0, base, white, 0.95); put("=", 5 * em, 0, base, white, 0.95); put("\"", 7 * em, 0, base, white, 0.95)
            let end = type(8 * em, 0, base, ink: white, hot: white); put("\"", end + em * 0.25, 0, base, white, 0.95)
        case 3:                                  // neon outlines, with the program out of focus far behind
            s.mood = SIMD4(0.36, 0.3, 0.66, 1); let p = 215 * k, one = c.w("m", p, "Code"); aim(large(one, 2))
            filler(&self, skip: 99...99, alpha: 0.32, far: 0.3, size: 1.35, blur: base * 0.1)
            let glowing = SIMD4<Float>(0.7, 1, 0.8, 1)
            put("('", 0, 0, p, glowing, 0.95, glow: 0.45); let end = type(2 * one, 0, p, ink: glowing, cursor: 0.06, outline: true, hot: white); put("')", end + one * 0.15, 0, p, glowing, 0.95, glow: 0.45)
        case 4:                                  // a list of complaints, one of them the song
            s.mood = SIMD4(0.5, 0.52, 0.58, 1); let far = c.w(c.texts.joined(separator: " "), base * 1.1, "Plain"), whole = max(ends.last ?? 1, 1)
            aim(c.texts.indices.map { i in let z = 1.15 + 0.5 * Double(i) / Double(max(c.texts.count - 1, 1)), end = 3 * em + far * ends[i] / whole; return (max(W * 0.36 / z, end - W * 0.2 / z), 0, z) })
            band(0, step * 1.05, SIMD4(0.12, 0.45, 0.9, 1), 0.95)
            for i in -7...7 where i != 0 {
                let y = Double(i) * step * 1.05, m = ((n + i) % 8 + 8) % 8, note = Code.notes[m], bad = i % 3 == 0, v = low(self, y)
                if i % 2 == 0 { band(y, step * 1.05, white, 0.025) }
                box(em * 0.6, y, base * 0.5, base * 0.5, bad ? Code.quote : Code.note, 0.85 * v, corner: base * (bad ? 0.12 : 0.25))
                put(note, 3 * em, y, base * 1.1, Code.plain, 0.6 * v, font: "Plain")
                put(Code.places[m % 4], 3 * em + c.w(note, base * 1.1, "Plain") + em * 1.4, y, base * 0.85, Code.note, 0.6 * v, font: "Plain")
            }
            box(em * 0.6, 0, base * 0.5, base * 0.5, white, 0.95, corner: base * 0.25)
            type(3 * em, 0, base * 1.1, ink: white, font: "Plain", hot: white)
        case 5:                                  // at the prompt
            s.mood = SIMD4(0.32, 0.4, 0.42, 1); aim(follow(2 * em, em, 1.35, 1.8, y: -step * 0.8)); let up = min(4, n)
            row(Code.cut(Code.prompt), 0, -Double(up + 1) * step, base, ink: Code.note, alpha: 0.9)
            for (i, line) in Code.log.enumerated() { let y = -Double(up + 6 - i) * step; row(Code.cut(line), 2 * em, y, base, ink: Code.note, alpha: 0.6); put("ok", 24 * em, y, base, Code.green, 0.5) }
            // A second pane under the prompt, with needles that swing with the song.
            box(0, 1.35 * step, 44 * em, 1.5 * k, Code.note, 0.4)
            for (i, name) in Code.meters.enumerated() {
                let y = (2.2 + Double(i)) * step, v = low(self, y), level = i == 3 ? 0.25 + 0.7 * beat : 0.55 + 0.4 * sin(t * (0.7 + 0.35 * Double(i)) + Double(i) * 1.9)
                put(name, 2 * em, y, base, Code.note, 0.75 * v)
                for d in 0..<24 { let on = min(max(level * 24 - Double(d), 0), 1); box((9 + Double(d) * 1.1) * em, y, em * 0.72, base * 0.6, d > 18 ? Code.quote : Code.green, (0.1 + 0.45 * on) * v, corner: 2 * k) }
            }
            for i in 0..<up { row(Code.cut(words(n - up + i)), 2 * em, Double(i - up) * step, base, ink: Code.green, alpha: 0.4 + 0.12 * Double(i)) }
            put(">", 0, 0, base, white, 0.95); type(2 * em, 0, base, ink: Code.green, cursor: 0.62)
        default:                                 // the same words three times over, a moment apart
            s.mood = SIMD4(0.62, 0.57, 0.36, 1); aim(follow(10 * em, em, 1.55, 1.2)); band(0, step * 3, Code.quote, 0.2); filler(&self, skip: -1...1, alpha: 0.55)
            for i in 0..<3 { let y = Double(i - 1) * step; put("verse.\(i):", 0, y, base, Code.key, 1); type(10 * em, y, base, ink: Code.quote, late: Double(i) * 0.09, hot: i == 0 ? white : nil) }
        }
    }

    // MARK: Departures

    /// A station's split-flap board. Every letter clatters through others before it settles.
    mutating func board(_ lyrics: Lyrics) {
        // Wide letters get wide flaps, and clatter through the line's own letters.
        let roomy = c.texts.contains { $0.weight > Double($0.count) * 1.2 || Script.of($0) != nil }, w = (roomy ? 80 : 46) * k, h = 74 * k, gap = 5 * k, wide = roomy ? 12 : 20
        let flaps = roomy ? Array(Set(c.texts.flatMap(\.letters))).sorted() : Self.alphabet, amber = SIMD4<Float>(1, 0.8, 0.36, 1); s.mood = SIMD4(0.3, 0.3, 0.34, 1)
        func lay(_ texts: [String]) -> [(row: Int, col: Int)] {
            var row = 0, col = 0
            return texts.map { let n = $0.letters.count; if col > 0, col + n > wide { row += 1; col = 0 }; defer { col += n + 1 }; return (row, col) }
        }
        func x(_ col: Int) -> Double { Double(col) * (w + gap) }
        func y(_ row: Int) -> Double { Double(row) * (h + gap * 2.4) }
        let spots = lay(c.texts), rows = (spots.last?.row ?? 0) + 1
        aim(c.texts.indices.map { i in
            let z = [1.0, 1.22, 1.1][(i + n) % 3], mid = x(spots[i].col) + Double(c.texts[i].letters.count) * (w + gap) / 2, half = r.width / 2 / z
            return (min(max(mid, half * 0.84), max(x(wide) - half * 0.84, half * 0.84)), y(spots[i].row), z)
        })
        for row in -5...(rows + 5) {
            for col in 0..<wide {
                box(x(col), y(row), w, h, SIMD4(0.17, 0.175, 0.2, 1), 0.96, corner: 6 * k)
            }
        }
        for i in c.texts.indices {
            for (j, l) in c.texts[i].uppercased().letters.enumerated() {
                let age = t - c.words[i].start - Double(j) * 0.022, slot = spots[i].col + j
                guard age >= 0, slot < 40 else { continue }
                let turns = 3 + Int(Stage.chance(i, j) * 4), turn = Int(age / 0.042), done = turn >= turns, flap = done ? 1 : (age / 0.042).truncatingRemainder(dividingBy: 1)
                let shown = done ? l : flaps[Int(Stage.chance(i * 40 + j, turn + n) * (roomy ? Double(flaps.count) - 0.01 : 25.9))], p = roomy ? c.fit(shown, h * 0.74, w - 6 * k, "Code") : h * 0.74, lit = c.lit(i)
                put(shown, x(slot) + w / 2 - c.w(shown, p, "Code") / 2, y(spots[i].row), p, done ? amber + (Self.white - amber) * Float(0.5 * lit) : Self.white, done ? 1 : 0.8, glow: 0.35 * lit, lit: lit, whole: c.texts[i], sung: true)
                // The flap itself, falling across the letter.
                if !done { box(x(slot), y(spots[i].row) + h * (flap - 0.5) * 0.5, w, h * 0.5 * abs(1 - 2 * flap) + k, SIMD4(0.2, 0.2, 0.23, 1), 0.9, corner: 4 * k) }
            }
        }
        for row in -5...(rows + 5) where screen(0, y(row)).y > r.minY + r.height * 0.1 { rule(CGPoint(x: 0, y: y(row)), CGPoint(x: x(wide) - gap, y: y(row)), 1.6 * k, SIMD4(0, 0, 0, 1), 0.7) }
    }

    // MARK: Blueprint

    mutating func plan() {
        let p = 190 * k, chalk = SIMD4<Float>(0.8, 0.92, 1, 1); s.mood = SIMD4(0.1, 0.36, 0.95, 1)
        var spots: [CGPoint] = [], wide: [Double] = [], x = 0.0
        for i in c.texts.indices { let w = c.w(c.texts[i], p, "Strong"); wide.append(w); spots.append(CGPoint(x: x, y: [0, 210, -170, 90, -230][(i + n) % 5] * k)); x += w + 150 * k }
        aim(c.texts.indices.map { i in (spots[i].x + wide[i] / 2, spots[i].y, min(1.15, r.width * 0.62 / wide[i]) * [1, 0.86, 1.08][i % 3]) })
        // Squared paper, a heavier line every fifth square.
        let cell = 46 * k, half = CGSize(width: r.width / 2 / cam.z, height: (r.midY - all.minY) / cam.z)
        for i in Int((cam.x - half.width) / cell)...Int((cam.x + half.width) / cell) + 1 { let v = Double(i) * cell; rule(CGPoint(x: v, y: cam.y - half.height), CGPoint(x: v, y: cam.y + half.height), k * (i % 5 == 0 ? 1.6 : 0.8), chalk, i % 5 == 0 ? 0.2 : 0.09) }
        for i in Int((cam.y - half.height) / cell) - 1...Int((cam.y + half.height) / cell) + 1 { let v = Double(i) * cell; rule(CGPoint(x: cam.x - half.width, y: v), CGPoint(x: cam.x + half.width, y: v), k * (i % 5 == 0 ? 1.6 : 0.8), chalk, i % 5 == 0 ? 0.2 : 0.09) }
        for i in c.texts.indices {
            let since = t - c.words[i].start, a = spots[i], b = CGPoint(x: a.x + wide[i], y: a.y), draw = c.into(i, 0.3), top = a.y - p * 0.5, low = a.y + p * 0.56, pen = 2.2 * k
            guard since > -0.3 else { continue }
            let early = Stage.smooth((since + 0.3) / 0.3)
            // Guide lines come first, then the outline, and singing fills it in.
            for v in [top, low] { rule(CGPoint(x: a.x - 40 * k, y: v), CGPoint(x: a.x - 40 * k + (wide[i] + 80 * k) * early, y: v), k, chalk, 0.4) }
            for v in [a.x, b.x] { rule(CGPoint(x: v, y: top - 34 * k), CGPoint(x: v, y: top - 34 * k + (low - top + 100 * k) * early), k, chalk, 0.4) }
            guard since >= 0 else { continue }
            put("ol:" + c.texts[i], a.x, a.y, p, chalk, 1, font: "Strong", glow: 0.25 * c.lit(i), lit: c.lit(i), whole: c.texts[i], sung: true)
            put(c.texts[i], a.x, a.y, p, Self.white, 0.9, font: "Strong", wipe: c.fill(i))
            let ruler = low + 44 * k, mid = (a.x + b.x) / 2, half = wide[i] / 2 * draw
            rule(CGPoint(x: mid - half, y: ruler), CGPoint(x: mid + half, y: ruler), pen, chalk, 0.85)
            for v in [mid - half, mid + half] { rule(CGPoint(x: v, y: ruler - 10 * k), CGPoint(x: v, y: ruler + 10 * k), pen, chalk, 0.85) }
            for (dx, dy) in [(-1.0, -1.0), (1, 1)] {            // corner marks
                let q = CGPoint(x: dx < 0 ? a.x - 22 * k : b.x + 22 * k, y: dy < 0 ? top - 16 * k : low + 16 * k)
                rule(q, CGPoint(x: q.x - dx * 26 * k * draw, y: q.y), pen, chalk, 0.9); rule(q, CGPoint(x: q.x, y: q.y - dy * 26 * k * draw), pen, chalk, 0.9)
            }
        }
    }

    // MARK: Studio

    /// The song on a studio's timeline, sliding under the playhead. It never cuts; the view only moves closer or further between lines.
    mutating func studio(_ lyrics: Lyrics) {
        let speed = 330 * k, lane = 150 * k, sizes = [1.0, 1.14, 0.86, 1.07], z0 = sizes[(n + 3) % 4], z1 = sizes[n % 4], g = Stage.spring(since, 9)
        let room = min(1, r.height / (690 * k))
        cam = (t * speed, 0, room * (n == 0 ? z1 : z0 + (z1 - z0) * g) * (1 + 0.015 * beat)); s.mood = SIMD4(0.34, 0.27, 0.5, 1)
        let inks: [SIMD4<Float>] = [SIMD4(0.98, 0.42, 0.55, 1), SIMD4(0.36, 0.72, 1, 1), SIMD4(0.45, 0.88, 0.6, 1), SIMD4(1, 0.74, 0.32, 1)], half = r.width / 2 / cam.z
        for i in 0..<4 { let y = (Double(i) - 1.5) * lane; band(y, lane - 8 * k, Self.white, i % 2 == 0 ? 0.045 : 0.025) }
        let first = Int(((cam.x - half) / speed * 4).rounded(.down)), last = Int(((cam.x + half) / speed * 4).rounded(.up))
        for q in first...last { rule(CGPoint(x: Double(q) / 4 * speed, y: -2.32 * lane), CGPoint(x: Double(q) / 4 * speed, y: (q % 4 == 0 ? -2.12 : -2.24) * lane), 1.5 * k, Self.white, q % 4 == 0 ? 0.6 : 0.25) }
        for m in max(0, n - 2)...min(n + 2, lyrics.lines.count - 1) {
            let line = lyrics.lines[m], q = m == n ? c : Cue(m, lyrics, t, c.look, c.size, beat, come: 1, go: 0)
            for i in line.words.indices {
                let w = line.words[i], x0 = w.start * speed, long = max(min(q.next(i) - w.start, 1.6) * speed - 6 * k, 46 * k), track = (i + m) % 4, y = (Double(track) - 1.5) * lane
                guard x0 + long > cam.x - half * 1.3, x0 < cam.x + half * 1.1 else { continue }
                let lit = q.lit(i), on = t >= w.start, ink = inks[track], h = lane - 20 * k, pop = lit * 5 * k
                box(x0, y, long, h + pop, ink, on ? 0.34 + 0.4 * lit : 0.17, corner: 14 * k); box(x0, y - h / 2 + 15 * k - pop / 2, long, 30 * k, ink, on ? 0.75 : 0.35, corner: 14 * k)
                // Its sound, drawn as bars that light up as the playhead passes.
                let bars = Int(long / (9 * k))
                for b in 0..<max(bars, 1) {
                    let u = (Double(b) + 0.7) / Double(max(bars, 1)), tall = (0.12 + 0.88 * Stage.chance(m * 31 + i, b)) * sin(.pi * min(1, 0.12 + u)) * h * 0.3, bx = x0 + u * long, passed = bx < cam.x
                    let mid = y + 36 * k; box(bx - 2 * k, mid, 4 * k, tall * (passed ? 1 + 0.35 * beat * lit : 1), passed ? Self.white : ink, passed ? 0.75 : 0.45, corner: 2 * k)
                }
                let p = q.fit(w.text, 52 * k, max(long - 24 * k, 40 * k), "Strong"); put(w.text, x0 + 12 * k, y - 8 * k, p, Self.white, on ? 1 : 0.42, font: "Strong", glow: 0.55 * lit, lit: lit, whole: w.text, sung: on)
            }
        }
        rule(CGPoint(x: cam.x, y: -2.35 * lane), CGPoint(x: cam.x, y: 2.05 * lane), 3 * k, Self.white, 0.95); box(cam.x - 9 * k, -2.35 * lane, 18 * k, 18 * k, Self.white, 1, corner: 9 * k)
    }

    // MARK: Neon

    mutating func neon() {
        let p = 190 * k; s.mood = SIMD4(0.42, 0.2, 0.4, 1)
        let tubes: [SIMD4<Float>] = [SIMD4(1, 0.36, 0.62, 1), SIMD4(0.35, 0.9, 1, 1), SIMD4(1, 0.78, 0.35, 1), SIMD4(0.72, 0.52, 1, 1), SIMD4(0.45, 1, 0.68, 1)]
        var spots: [CGPoint] = [], wide: [Double] = [], x = 0.0
        for i in c.texts.indices { let w = c.w(c.texts[i], p, "Rounded"); wide.append(w); spots.append(CGPoint(x: x, y: (Stage.chance(n, i) - 0.5) * 330 * k)); x += w * 0.92 + 70 * k }
        aim(c.texts.indices.map { i in (spots[i].x + wide[i] / 2, spots[i].y * 0.8, min([1, 1.14, 0.9][(i + n) % 3], r.width * 0.7 / wide[i])) })
        // Bricks, a little further back, lit by whatever is on.
        let tall = 52 * k, long = 150 * k, far = 0.7, half = CGSize(width: r.width / 2 / cam.z, height: (r.midY - all.minY) / cam.z), cx = cam.x * far, cy = cam.y * far, mortar = SIMD4<Float>(0.9, 0.7, 0.85, 1)
        for i in Int((cy - half.height) / tall) - 1...Int((cy + half.height) / tall) + 1 {
            let y = Double(i) * tall; rule(CGPoint(x: cx - half.width, y: y), CGPoint(x: cx + half.width, y: y), 2 * k, mortar, 0.12, far: far)
            for j in Int((cx - half.width) / long) - 1...Int((cx + half.width) / long) + 1 { let bx = (Double(j) + (i % 2 == 0 ? 0 : 0.5)) * long; rule(CGPoint(x: bx, y: y), CGPoint(x: bx, y: y + tall), 2 * k, mortar, 0.12, far: far) }
        }
        for i in c.texts.indices {
            let age = t - c.words[i].start, on = age >= 0, lit = c.lit(i), ink = tubes[(i + n * 2) % 5], turn = (Stage.chance(i, n + 9) - 0.5) * 0.13
            // Unlit glass until its word; then a stutter, and it holds with a faint hum.
            let power = !on ? 0 : age < 0.05 ? 1 : age < 0.085 ? 0.3 : age < 0.12 ? 0.9 : age < 0.145 ? 0.45 : 0.94 + 0.06 * sin(t * 47 + Double(i))
            put("ol:" + c.texts[i], spots[i].x, spots[i].y, p, on ? ink + (Self.white - ink) * Float(0.35 + 0.4 * lit) : mortar, on ? 0.35 + 0.65 * power : 0.13, font: "Rounded", turn: turn, glow: on ? power * (0.75 + 0.25 * beat * lit) : 0, lit: lit, whole: c.texts[i], sung: on)
            if on, let last = s.words.indices.last, s.words[last].whole == c.texts[i] {
                // The light it throws on the wall, in its own color.
                var haze = s.words[last]; haze.text = c.texts[i]; haze.ink = ink; haze.blur = haze.points; haze.alpha *= 0.5 * power; haze.glow = nil; haze.flat = true; haze.lit = 0; haze.whole = ""; haze.id += 50_000
                s.words.insert(haze, at: last)
            }
        }
    }
}
