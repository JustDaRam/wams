import SwiftUI

/// The lyrics as a quick motion-graphics edit: every line gets another view, on paper white or near black.
/// Hard cuts, one purple, one blue, one red. Only the song's own words are ever text.
extension Film {
    private static func hex(_ v: UInt32) -> SIMD4<Float> { SIMD4(Float(v >> 16 & 255) / 255, Float(v >> 8 & 255) / 255, Float(v & 255) / 255, 1) }
    private static let paper = hex(0xEDEBED), night = hex(0x100E12), ink = hex(0x0F0D11), gray = hex(0xB3B1B5)
    private static let purple = hex(0x5B21E6), lilac = hex(0xD3C5EB), deep = hex(0x3C1C8C), blue = hex(0x1F62F0), red = hex(0xF0143C)
    static let symbols = ["sf:arrow.right", "sf:arrow.up", "sf:drop.fill", "sf:circle.fill"]
    /// The views, in the order they come. Each has its own fonts.
    enum View: CaseIterable { case selection, typing, map, television, wall, handwriting, wheel, pinboard, chat, camera }
    static func view(_ n: Int) -> View { View.allCases[n % View.allCases.count] }
    /// Only what the lines about to come need is drawn ahead, so ten views don't fill the memory.
    static func ahead(_ l: Lyrics, _ n: Int) -> [(words: [String], font: String, big: Bool)] {
        var out: [(words: [String], font: String, big: Bool)] = [(symbols, "System", true)]
        for i in max(0, n)...min(n + 2, l.lines.count - 1) {
            let own = l.lines[i].words.map(\.text)
            switch view(i) {
            case .typing: out += [(own, "Strong", true), (keys.flatMap { $0 }, "Plain", false)]
            case .television: out.append((own.map { $0.uppercased() }, "Impact", true))
            case .handwriting: out += [(own, "Snell Roundhand", true), (own, "Baskerville", false)]
            case .pinboard: out.append((own, "Baskerville", true))
            case .wall: let old = l.lines[max(0, i - 1)].words.map(\.text); out += [(own + old, "System", true), (old, "Plain", true)]
            default: out += [(own, "System", true), (own, "Code", false)]
            }
        }
        return out
    }
    /// A color for the whole room, used exactly as it is. The 2 tells it from a tint.
    private static func room(_ c: SIMD4<Float>) -> SIMD4<Float> { SIMD4(c.x, c.y, c.z, 2) }
    private static func mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ k: Double) -> SIMD4<Float> { a + (b - a) * Float(min(max(k, 0), 1)) }

    mutating func showreel(_ lyrics: Lyrics) {
        // Each cut lands a little close and settles, then creeps in.
        let s0 = max(0, since)
        cam = (0, 0, (1 + 0.14 * exp(-s0 * 9)) * (1 + 0.035 * (1 - exp(-s0 / 3))) * (1 + 0.01 * beat))
        switch Self.view(n) {
        case .selection: selection()
        case .typing: typing()
        case .map: map()
        case .television: television()
        case .wall: wall(lyrics)
        case .handwriting: handwriting()
        case .wheel: wheel()
        case .pinboard: pinboard()
        case .chat: chat()
        case .camera: camera()
        }
        for i in s.words.indices { s.words[i].clipped = true }
        for i in s.panes.indices { s.panes[i].clipped = true }
        for i in s.marks.indices { s.marks[i].clipped = true }
    }

    // MARK: Pieces

    private func age(_ i: Int) -> Double { t - c.words[i].start }
    /// The words now on stage, a few at a time.
    private func chunk(_ size: Int = 3) -> Range<Int> { let l = max(c.last, 0), a = l / size * size; return a..<l + 1 }
    /// Small running text along the bottom: the line so far.
    private mutating func caption(_ color: SIMD4<Float>) {
        guard c.last >= 0, c.look.full else { return }
        let words = Array(c.texts[0...c.last]), full = words.joined(separator: " "), p = c.fit(full, 19 * k, r.width * 0.8, "Code"), gap = c.w("m", p, "Code")
        // Centered on what is there, sliding rather than jumping as words are added.
        var x = -words.indices.reduce(-gap) { v, i in v + (c.w(words[i], p, "Code") + gap) * (i == 0 ? 1 : Stage.spring(age(i) + 0.05, 16)) } / 2
        for (i, w) in words.enumerated() {
            let had = s.words.count; put(w, x, r.height / 2 - 108 * k, p, color, 0.62, sung: true); x += c.w(w, p, "Code") + gap
            if s.words.count > had { s.words[had].id = 60_000 + n * 100_000 + i }       // its own names, apart from the large words
        }
    }
    /// Words side by side, centered on `x`, each uncovered from the left as it is sung. Returns where each one starts, its width, and the size.
    @discardableResult private mutating func say(_ range: Range<Int>, _ x: Double, _ y: Double, _ size: Double, room: Double, _ color: SIMD4<Float>, left: Bool = false, over: Bool = false) -> (at: [Double], wide: [Double], p: Double) {
        let p = min(size, size * room / max(c.w(c.texts[range].joined(separator: " "), size, "System"), 1)), gap = p * 0.25
        let wide = range.map { c.w(c.texts[$0], p, "System") }; var at: [Double] = [], from = left ? x : x - (wide.reduce(0, +) + gap * Double(wide.count - 1)) / 2
        for (j, i) in range.enumerated() {
            at.append(from)
            let before = s.words.count
            if age(i) >= -0.02 { put(c.texts[i], from, y, p, color, 1, font: "System", lit: c.lit(i), whole: c.texts[i], wipe: min(1, 0.3 + max(0, age(i)) / 0.1), sung: true) }
            if over { for m in before..<s.words.count { s.words[m].over = true } }
            from += wide[j] + gap
        }
        return (at, wide, p)
    }
    private mutating func disc(_ x: Double, _ y: Double, _ d: Double, _ color: SIMD4<Float>, _ a: Double = 1, front: Bool = false) { slab(x - d / 2, y, d, d, color, a, corner: d / 2, front: front) }
    /// A filled shape anywhere in the room, over the lines if asked.
    private mutating func slab(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: SIMD4<Float>, _ a: Double = 1, corner: Double = 0, front: Bool = false) {
        guard w > 0, h > 0, a > 0.004 else { return }
        s.panes.append(Pane(at: screen(x + w / 2, y), size: CGSize(width: w * cam.z, height: h * cam.z), corner: corner * cam.z, color: SIMD4(color.x, color.y, color.z, Float(a * show)), front: front))
    }
    private mutating func symbol(_ name: String, _ x: Double, _ y: Double, _ p: Double, _ color: SIMD4<Float>, turn: Double = 0) {
        let had = s.words.count; put(name, x - c.w(name, p, "System") / 2, y, p, color, 1, font: "System", turn: turn)
        if s.words.count > had { s.words[had].over = true }
    }
    /// 0 where the clock and the sign-in hint are on the lock screen, 1 well clear of them.
    private func clear(_ y: Double) -> Double {
        guard c.look.full else { return 1 }
        let q = (y - r.minY) / r.height; return Stage.smooth((q - 0.27) / 0.12) * Stage.smooth((0.87 - q) / 0.1)
    }
    private func blink(_ i: Int) -> Bool { i < 0 || age(i) < 0.35 || (t * 1.7).truncatingRemainder(dividingBy: 1) < 0.55 }

    // MARK: Views

    /// Typed out, with the word being sung selected. Halfway the lights go out.
    private mutating func selection() {
        // Six words at a time, so a long line stays large.
        let last = c.last, first = max(last, 0) / 6 * 6, all = first..<min(first + 6, c.texts.count), dark = all.count > 2 && last >= first + (all.count + 1) / 2
        s.mood = Self.room(dark ? Self.night : Self.paper)
        let color = dark ? Self.white : Self.ink
        // One row when it stays large, else two.
        let one = c.w(c.texts[all].joined(separator: " "), 132 * k, "System") <= r.width * 0.8 || all.count < 2, cut = one ? all.upperBound : first + (all.count + 1) / 2
        for (row, part) in [all.lowerBound..<cut, cut..<all.upperBound].enumerated() where !part.isEmpty && last >= part.lowerBound {
            let sung = part.lowerBound..<min(part.upperBound, last + 1)
            // The row stays centered as it grows, sliding rather than jumping.
            let size = min(132 * k, 132 * k * r.width * 0.8 / max(c.w(c.texts[part].joined(separator: " "), 132 * k, "System"), 1)), gap = size * 0.25
            let full = part.reduce(-gap) { v, i in v + (c.w(c.texts[i], size, "System") + gap) * (i == part.lowerBound ? 1 : Stage.spring(age(i) + 0.05, 16)) }
            let y = one ? 0 : (Double(row) - 0.5) * size * 1.35, said = say(sung, -full / 2, y, size, room: .infinity, color, left: true)
            guard let i = sung.last, i == last else { continue }
            let x = said.at.last!, w = said.wide.last!, grow = Stage.spring(age(i) + 0.04, 26), pad = size * 0.07, tall = size * 1.22, line = max(2, 5 * k)
            let L = x - pad, R = x - pad + (w + pad * 2) * grow
            slab(L, y, R - L, tall, dark ? Self.deep : Self.lilac)
            slab(L - line / 2, y, line, tall, Self.purple); slab(R - line / 2, y, line, tall, Self.purple)
            disc(L, y - tall / 2 - 4 * k, 22 * k, Self.purple); disc(R, y + tall / 2 + 4 * k, 22 * k, Self.purple)
            if last == c.texts.count - 1, age(i) > 0.12 {
                let pop = Stage.spring(age(i) - 0.12, 18), d = 92 * k * pop, bx = R + 92 * k
                if bx + 60 * k < r.width / 2 { disc(bx, y, d, Self.blue); symbol("sf:arrow.right", bx, y, 46 * k * pop, Self.white) }
            }
        }
        caption(color)
    }

    /// A walk across a purple city at night, one stretch for every word, ending at a pin.
    private mutating func map() {
        s.mood = Self.room(Self.hex(0x14111B))
        let ground = Self.hex(0x14111B), block = 230 * k, tilt = -0.11, count = c.texts.count
        // The way runs along the streets, turning at every other corner.
        var way = [CGPoint.zero]
        for i in 0..<count { let l = way.last!; way.append(i % 2 == 0 ? CGPoint(x: l.x + block, y: l.y) : CGPoint(x: l.x, y: l.y - block)) }
        var me = way[0]
        for i in 0..<count { let g = Stage.spring(age(i) + 0.06, 13); me.x += (way[i + 1].x - way[i].x) * g; me.y += (way[i + 1].y - way[i].y) * g }
        let lift = -50 * k
        func place(_ p: CGPoint) -> CGPoint { let x = p.x - me.x, y = p.y - me.y; return screen(x * cos(tilt) - y * sin(tilt), x * sin(tilt) + y * cos(tilt) + lift) }
        var lines: [Mark] = []
        // Short pieces, so the streets can sink into the dark before they reach the clock.
        func street(_ a: CGPoint, _ b: CGPoint, _ size: Double, _ color: SIMD4<Float>, _ to: inout [Mark]) {
            let steps = max(1, Int((hypot(b.x - a.x, b.y - a.y) / (block / 8)).rounded(.up)))
            for j in 0..<steps {
                func at(_ v: Int) -> CGPoint { let q = Double(v) / Double(steps); return place(CGPoint(x: a.x + (b.x - a.x) * q, y: a.y + (b.y - a.y) * q)) }
                let p = at(j), q = at(j + 1), top = min(p.y, q.y) - r.minY
                if top < (c.look.full ? r.height * 0.25 : 6 * k) || (c.look.full ? max(p.y, q.y) - r.minY > r.height * 0.905 : top > r.height + block) || max(p.x, q.x) < r.minX || min(p.x, q.x) > r.maxX { continue }
                to.append(Mark(from: p, to: q, size: size * cam.z, alpha: show, lit: 0, ink: Self.mix(ground, color, c.look.full ? Stage.smooth((top / r.height - 0.25) / 0.2) * Stage.smooth((0.9 - top / r.height) / 0.16) : 1), plain: true))
            }
        }
        let across = Int(r.width / block / 2) + 2, up = Int(r.height / block / 2) + 2, cx = Int((me.x / block).rounded()), cy = Int((me.y / block).rounded())
        let small = Self.hex(0x272138), big = Self.hex(0x46307F)
        for pass in 0..<2 {
            for i in cx - across...cx + across {
                let main = Stage.chance(i, 41) > 0.66; if main != (pass == 1) { continue }
                let x = Double(i) * block; street(CGPoint(x: x, y: Double(cy - up) * block), CGPoint(x: x, y: Double(cy + up) * block), (main ? 20 : 9) * k, main ? big : small, &lines)
                if !main { street(CGPoint(x: x + block / 2, y: Double(cy - up) * block), CGPoint(x: x + block / 2, y: Double(cy + up) * block), 6 * k, small, &lines) }
            }
            for i in cy - up...cy + up {
                let main = Stage.chance(i, 87) > 0.62; if main != (pass == 1) { continue }
                let y = Double(i) * block; street(CGPoint(x: Double(cx - across) * block, y: y), CGPoint(x: Double(cx + across) * block, y: y), (main ? 20 : 9) * k, main ? big : small, &lines)
            }
        }
        // Behind: the way so far.
        for i in 0..<count where age(i) > -0.06 { let g = Stage.spring(age(i) + 0.06, 13); street(way[i], CGPoint(x: way[i].x + (way[i + 1].x - way[i].x) * g, y: way[i].y + (way[i + 1].y - way[i].y) * g), 17 * k, Self.hex(0x8D5CFF), &lines) }
        s.marks += lines
        disc(0, lift, (150 + 16 * sin(t * 3)) * k, Self.blue, 0.26, front: true); disc(0, lift, 50 * k, Self.white, front: true); disc(0, lift, 32 * k, Self.blue, front: true)
        if c.last == count - 1, age(count - 1) > 0.1 {
            let drop = Stage.spring(age(count - 1) - 0.1, 15), y = lift - 78 * k - (1 - drop) * 170 * k
            symbol("sf:drop.fill", 0, y, 120 * k * min(1, drop * 2), Self.red, turn: .pi); symbol("sf:circle.fill", 0, y - 14 * k, 34 * k * min(1, drop * 2), Self.white)
        }
        guard c.last >= 0 else { return }
        // The words, on a card in the corner.
        let part = chunk(), size = 92 * k, room = r.width * 0.62, p = min(size, size * room / max(c.w(c.texts[part].joined(separator: " "), size, "System"), 1))
        let w = part.reduce(-p * 0.25) { v, i in v + (c.w(c.texts[i], p, "System") + p * 0.25) * (i == part.lowerBound ? 1 : Stage.spring(age(i) + 0.05, 16)) }
        let x = -r.width / 2 + 90 * k, y = r.height / 2 - 205 * k
        slab(x - 34 * k, y, w + 68 * k, size * 1.55, Self.hex(0x1C1628), 0.94, corner: 26 * k, front: true)
        say(part, x, y, p, room: .infinity, Self.white, left: true, over: true); caption(Self.white)
    }

    /// The line before, over and over in slanted rows, with the new words on a purple label.
    private mutating func wall(_ lyrics: Lyrics) {
        s.mood = Self.room(Self.paper)
        let old = lyrics.lines[max(0, n - 1)].words.map(\.text), p = 128 * k, step = p * 1.16, tilt = -0.13, rows = Int(r.height / step / 2) + 2
        let looks: [(font: String, color: SIMD4<Float>)] = [("System", Self.ink), ("Plain", Self.gray), ("Plain", Self.ink), ("System", Self.gray)]
        for i in -rows...rows {
            let look = looks[((i % 4) + 4) % 4], gap = p * 0.26, wide = old.map { c.w($0, p, look.font) }, once = wide.reduce(0, +) + gap * Double(old.count) + p * 0.42
            let slide = (t * (i % 2 == 0 ? 46 : -46) * k + Stage.chance(i, 5) * once), y = Double(i) * step, half = r.width * 0.58 / cam.z
            var x = -half - once + (slide - (slide / once).rounded(.down) * once)
            func spot(_ x: Double) -> (Double, Double) { (x * cos(tilt) - y * sin(tilt), x * sin(tilt) + y * cos(tilt)) }
            while x < half {
                for (j, w) in old.enumerated() {
                    let (mx, my) = spot(x + wide[j] / 2)
                    if x + wide[j] > -half, x < half, abs(my) < r.height / 2 { putOnWall(w, mx, my, p, look.font, look.color, tilt, id: (i + rows) * 400 + Int((x + half + once) / (p * 0.2))) }
                    x += wide[j] + (j == old.count - 1 ? p * 0.04 : gap)
                }
                let (dx, dy) = spot(x + p * 0.08), at = screen(dx, dy + p * 0.27)
                if abs(dx) < half, clear(at.y) > 0.01 { s.marks.append(Mark(from: at, to: nil, size: p * 0.085 * cam.z, alpha: show * clear(at.y), lit: 1, ink: Self.red, plain: true)) }
                x += p * 0.42 + gap - p * 0.04
            }
        }
        guard c.last >= 0 else { return }
        let part = chunk(), size = 124 * k, q = min(size, size * r.width * 0.72 / max(c.w(c.texts[part].joined(separator: " "), size, "System"), 1))
        let w = part.reduce(-q * 0.25) { v, i in v + (c.w(c.texts[i], q, "System") + q * 0.25) * (i == part.lowerBound ? 1 : Stage.spring(age(i) + 0.05, 16)) }, h = size * 1.5 * (0.7 + 0.3 * Stage.spring(age(part.lowerBound) + 0.05, 22))
        for g in 1...5 { let e = Double(g) * 9 * k; slab(-w / 2 - 56 * k - e, 14 * k, w + 112 * k + e * 2, h + e * 2, Self.ink, 0.035, corner: h / 2 + e, front: true) }
        slab(-w / 2 - 56 * k, 0, w + 112 * k, h, Self.purple, corner: h / 2, front: true)
        say(part, -w / 2, 0, q, room: .infinity, Self.white, left: true, over: true)
    }
    private mutating func putOnWall(_ text: String, _ x: Double, _ y: Double, _ p: Double, _ font: String, _ color: SIMD4<Float>, _ turn: Double, id: Int) {
        let at = screen(x, y), w = c.w(text, p, font), a = show * clear(at.y)
        guard a > 0.01 else { return }
        s.words.append(Placed(text: text, at: at, points: p, width: w, scale: cam.z, turn: turn, alpha: a, id: 60_000 + n * 100_000 + id, ink: color, font: font, flat: true))
    }

    /// Each word spins into place like a picker, with its neighbors above and below.
    private mutating func wheel() {
        s.mood = Self.room(Self.paper)
        guard c.last >= 0 else { return }
        let part = chunk(), size = 138 * k, all = part.lowerBound..<min(part.lowerBound + 3, c.texts.count)
        let p = min(size, size * r.width * 0.74 / max(c.w(c.texts[all].joined(separator: " "), size, "System"), 1)), gap = p * 0.42, last = c.last
        let full = part.reduce(-gap) { v, i in v + (c.w(c.texts[i], p, "System") + gap) * (i == part.lowerBound ? 1 : Stage.spring(age(i) + 0.05, 16)) }
        var x = -full / 2
        for i in part {
            let w = c.w(c.texts[i], p, "System"), held = i == last ? 1 : 1 - Stage.smooth(age(last) / 0.16), roll = 1 - Stage.spring(age(i) + 0.07, 16)
            if held > 0.01 {
                slab(x - p * 0.17, 0, w + p * 0.34, p * 1.32, Self.lilac, held, corner: p * 0.16)
                for (side, near) in [(-1.0, i - 1), (1.0, i + 1)] where c.texts.indices.contains(near) {
                    let q = c.fit(c.texts[near], p * 0.72, w + p * 0.9, "System"), y = side * p * 1.12 + roll * p * 0.9
                    put(c.texts[near], x + w / 2 - c.w(c.texts[near], q, "System") / 2, y, q, Self.gray, held * (1 - 0.6 * roll), font: "System", blur: roll * p * 0.1)
                }
            }
            put(c.texts[i], x, roll * p * 0.75, p, Self.ink, min(1, 1.25 - roll), font: "System", blur: roll * p * 0.1, lit: c.lit(i), whole: c.texts[i], sung: true)
            x += w + gap
        }
        caption(Self.ink)
    }

    /// A chat: the words are typed into the box at the bottom, then sent up as bubbles.
    private mutating func chat() {
        s.mood = Self.room(Self.paper)
        guard c.last >= 0 else { return }
        let part = chunk(), now = part.lowerBound / 3, sent = now == 0 ? 1 : Stage.spring(age(part.lowerBound) + 0.06, 15), wide = min(1020 * k, r.width * 0.86), field = 118 * k
        for j in 0..<now {
            let words = j * 3..<min(j * 3 + 3, c.texts.count), text = c.texts[words].joined(separator: " "), mine = j % 2 == 0, p = c.fit(text, 66 * k, wide * 0.7, "System"), w = c.w(text, p, "System"), h = 104 * k
            let y = field - (Double(now - j) - 1 + sent) * 150 * k, a = j == now - 1 ? min(1, sent * 1.6) : 1
            guard y > -r.height / 2 + h * 0.7 else { continue }
            let x = mine ? wide / 2 - w - 40 * k : -wide / 2 + 40 * k
            slab(x - 40 * k, y, w + 80 * k, h, mine ? Self.blue : Self.hex(0xCFD5D6), a, corner: h / 2)
            var at = x; for i in words { put(c.texts[i], at, y, p, mine ? Self.white : Self.ink, a, font: "System", sung: true); at += c.w(c.texts[i], p, "System") + p * 0.25 }
        }
        // The box being typed in: a gray outline is one shape inside another.
        let h = 142 * k, line = max(1.5, 3 * k)
        slab(-wide / 2, field, wide, h, Self.gray, corner: h / 2); slab(-wide / 2 + line, field, wide - line * 2, h - line * 2, Self.paper, corner: h / 2 - line)
        let from = -wide / 2 + 56 * k, said = say(part, from, field, 88 * k, room: wide - 250 * k, Self.ink, left: true), end = said.at.last! + said.wide.last! * min(1, 0.3 + max(0, age(c.last)) / 0.1)
        if blink(c.last) { slab(end + 8 * k, field, max(2, 5 * k), said.p * 1.05, Self.blue) }
        let push = 1 - 0.14 * exp(-max(0, age(part.lowerBound)) * 14)
        disc(wide / 2 - 72 * k, field, 96 * k * push, Self.blue); symbol("sf:arrow.up", wide / 2 - 72 * k, field, 48 * k * push, Self.white); caption(Self.ink)
    }

    /// A camera pointed at a city at night. The words are written across the picture.
    private mutating func camera() {
        s.mood = Self.room(Self.night)
        let side = min(560 * k, r.height * (c.look.full ? 0.5 : 0.72)), top = r.height * (c.look.full ? -0.05 : -0.07), W = side * 1.35, base = top + side / 2
        slab(-W / 2, top, W, side, Self.hex(0x2B2931), corner: 92 * k)
        disc(W * 0.27, top - side * 0.24, side * 0.17, Self.hex(0xD9D6DC), 0.9)
        for i in 0..<11 {
            let w = W * 0.066, x = -W * 0.363 + Double(i) * w, tall = side * (0.16 + 0.3 * Stage.chance(i, 3)), color = Self.hex(i % 2 == 0 ? 0x17151B : 0x1C1A21)
            slab(x, base - tall / 2, w + 0.6, tall, color)
            for a in 0..<3 { for b in 0..<Int(tall / (side * 0.055)) where Stage.chance(i * 7 + a, b) > 0.62 { slab(x + w * (0.2 + 0.24 * Double(a)), base - tall + side * (0.03 + 0.055 * Double(b)), w * 0.12, side * 0.018, Self.hex(0xF3E3C2), 0.35 + 0.5 * Stage.chance(a + i, b + 9)) } }
        }
        // The focus frame hunts, then holds on each word.
        let grip = c.last < 0 ? 0 : exp(-max(0, age(c.last)) * 9), f = side * (0.34 + 0.05 * grip), line = max(1.5, 3 * k)
        for v in [-1.0, 1] { slab(-f / 2, top + v * f / 2, f, line, Self.hex(0x7A45FF)); slab(v * f / 2 - line / 2, top, line, f, Self.hex(0x7A45FF)) }
        let snap = 1 - 0.18 * grip, y = base + 74 * k
        disc(0, y, 104 * k, Self.white); disc(0, y, 92 * k, Self.night); disc(0, y, 80 * k * snap, Self.white)
        for x in [-150.0, 150] { disc(x * k, y, 52 * k, Self.hex(0x2B2931)) }; disc(-150 * k, y, 16 * k, Self.red); disc(150 * k, y, 16 * k, Self.white)
        guard c.last >= 0 else { return }
        let part = chunk(2)
        for (j, i) in part.enumerated() {
            let p = c.fit(c.texts[i], 150 * k, W * 0.72, "System"), w = c.w(c.texts[i], p, "System"), g = Stage.spring(age(i) + 0.05, 20), lean = j == 0 ? -0.1 : 0.05
            let x = c.texts.count == 1 ? 0 : (j == 0 ? -1.0 : 1) * max(0, W * 0.42 - w / 2) * 0.55
            put(c.texts[i], x - w / 2, top + (j == 0 ? -1.0 : 1) * side * 0.19 + (1 - g) * 30 * k, p, Self.white, min(1, g * 1.5), font: "System", turn: lean, lit: c.lit(i), whole: c.texts[i], wipe: min(1, 0.4 + max(0, age(i)) / 0.12), sung: true)
        }
    }
}
