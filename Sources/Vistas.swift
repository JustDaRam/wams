import SwiftUI

/// Places to look at rather than things to read: a city at night, and space.
/// All of it is drawn here from plain shapes. The only words are the song's.
extension Film {
    // MARK: Shapes

    /// How far the room reaches from its middle, in the scene's own measure.
    private var half: CGSize { CGSize(width: r.width / 2 / cam.z, height: max(r.midY - all.minY, all.maxY - r.midY) / cam.z) }

    /// A solid shape around `x`, `y`. It never fades at the top or bottom, so it can be part of the view itself.
    private mutating func solid(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ ink: SIMD4<Float>, _ a: Double = 1, corner: Double = 0, far: Double = 1, turn: Double = 0) {
        let at = screen(x, y, far: far), W = w * cam.z, H = h * cam.z, v = a * show
        var box = CGRect(x: at.x - W / 2, y: at.y - H / 2, width: W, height: H); let room = all
        guard v > 0.004, box.intersects(room) else { return }
        if corner == 0, turn == 0 { box = box.intersection(room) }
        else if !c.look.full, box.minX < room.minX || box.maxX > room.maxX || at.y < room.minY || at.y > room.maxY { return }    // a card has no room for half a shape
        s.panes.append(Pane(at: CGPoint(x: box.midX, y: box.midY), size: box.size, corner: corner * cam.z, color: SIMD4(ink.x, ink.y, ink.z, Float(v)), turn: turn))
    }
    private mutating func disc(_ x: Double, _ y: Double, _ radius: Double, _ ink: SIMD4<Float>, _ a: Double = 1, far: Double = 1) {
        solid(x, y, radius * 2, radius * 2, ink, a, corner: radius, far: far)
    }
    /// Light around a point: thin discs laid over each other, bright in the middle and gone at the rim.
    private mutating func shine(_ x: Double, _ y: Double, _ radius: Double, _ ink: SIMD4<Float>, _ a: Double, far: Double = 1) {
        for i in 0..<24 { let q = Double(i) / 24; disc(x, y, radius * (1 - q), ink, a * (0.012 + 0.064 * q), far: far) }
    }
    /// The same small thing scattered without end: one for every square of a grid, each with its own number.
    private func scatter(_ cell: Double, far: Double, _ seed: Int) -> [(x: Double, y: Double, id: Int)] {
        let cx = cam.x * far, cy = cam.y * far, h = half
        var out: [(Double, Double, Int)] = []
        for i in Int(((cx - h.width) / cell).rounded(.down))...Int(((cx + h.width) / cell).rounded(.up)) {
            for j in Int(((cy - h.height) / cell).rounded(.down))...Int(((cy + h.height) / cell).rounded(.up)) {
                let id = i * 131 + j * 17 + seed; out.append(((Double(i) + Stage.chance(id, 1)) * cell, (Double(j) + Stage.chance(id, 2)) * cell, id))
            }
        }
        return out
    }
    private static func hex(_ v: UInt32) -> SIMD4<Float> { SIMD4(Float(v >> 16 & 255) / 255, Float(v >> 8 & 255) / 255, Float(v & 255) / 255, 1) }

    /// A soft copy of the last word placed, behind it, in a color of its own.
    private mutating func halo(_ ink: SIMD4<Float>, _ a: Double) {
        guard let last = s.words.indices.last else { return }
        var h = s.words[last]; h.ink = ink; h.blur = h.points; h.alpha *= a; h.glow = nil; h.flat = true; h.lit = 0; h.whole = ""; h.id += 50_000
        s.words.insert(h, at: last)
    }

    // MARK: Skyline

    /// A city at night. Every word is a sign on a roof, and singing it switches on the lights below.
    mutating func skyline() {
        let p = 150 * k, font = "Avenir Next"; s.mood = SIMD4(0.22, 0.2, 0.62, 1)
        var spots: [CGPoint] = [], wide: [Double] = [], x = 0.0
        for i in c.texts.indices { let w = c.w(c.texts[i], p, font); wide.append(w); spots.append(CGPoint(x: x, y: (Stage.chance(n, i) - 0.5) * 300 * k)); x += w + 190 * k }
        aim(c.texts.indices.map { i in (spots[i].x + wide[i] / 2, spots[i].y * 0.8 + 90 * k, min([1, 1.12, 0.9][(i + n) % 3], r.width * 0.66 / wide[i])) })
        let amber = Self.hex(0xFFC46B), cool = Self.hex(0x9FD8FF), h = half
        for q in scatter(120 * k, far: 0.06, 5) { disc(q.x, q.y, (0.8 + 1.3 * Stage.chance(q.id, 3)) * k, Self.white, (0.3 + 0.5 * Stage.chance(q.id, 4)) * (0.75 + 0.25 * sin(t * 1.7 + Double(q.id))), far: 0.06) }
        // The moon, with a few gray seas.
        let mx = 400 * k, my = -190 * k, pale = Self.hex(0xF4EBD3)
        shine(mx, my, 230 * k, Self.hex(0xB9B4FF), 0.28, far: 0.06); disc(mx, my, 62 * k, pale, 0.96, far: 0.06)
        for (dx, dy, m) in [(-20.0, -14.0, 14.0), (16, 8, 18), (-10, 24, 9), (22, -26, 8)] { disc(mx + dx * k, my + dy * k, m * k, Self.hex(0xD8CDB4), 0.75, far: 0.06) }
        // Two rows of towers behind, paler the further they are.
        for (far, pitch, base, tall, wall, bright, seed) in [(0.28, 118.0, 110.0, 260.0, Self.hex(0x2A2C66), 0.34, 300), (0.55, 168.0, 210.0, 270.0, Self.hex(0x1A1B47), 0.55, 700)] {
            let cx = cam.x * far, low = cam.y * far + h.height + 40 * k
            for j in Int((cx - h.width) / (pitch * k)) - 2...Int((cx + h.width) / (pitch * k)) + 2 {
                let w = pitch * (0.72 + 0.4 * Stage.chance(j, seed)) * k, mid = (Double(j) + 0.5) * pitch * k, top = (base - tall * Stage.chance(j, seed + 1)) * k
                guard low > top else { continue }
                solid(mid, (top + low) / 2, w, low - top, wall, far: far)
                if Stage.chance(j, seed + 2) > 0.6 { solid(mid, top - 20 * k, 3 * k, 40 * k, wall, far: far); disc(mid, top - 40 * k, 3 * k, Self.hex(0xFF5A5A), 0.35 + 0.6 * Stage.smooth(sin(t * 2.2 + Double(j)) * 2), far: far) }
                let cols = max(2, Int(w / (26 * k))), step = w / Double(cols)
                for a in 0..<cols { for b in 0..<Int(min(12, (low - top) / (32 * k))) {
                    let id = j * 97 + a * 13 + b * 7 + seed; guard Stage.chance(id, 5) > 0.52 else { continue }
                    let breath = 0.55 + 0.45 * Stage.smooth(sin(t * 0.35 + Double(id)) * 2 + 0.7)
                    solid(mid + (Double(a) + 0.5 - Double(cols) / 2) * step, top + (Double(b) + 0.7) * 32 * k, step * 0.44, 15 * k, Stage.chance(id, 6) > 0.8 ? cool : amber, bright * breath, far: far)
                } }
            }
        }
        // The towers that carry the words.
        let wall = Self.hex(0x0B0C24), low = cam.y + h.height + 40 * k
        for i in c.texts.indices {
            let w = wide[i] + 84 * k, mid = spots[i].x + wide[i] / 2, top = spots[i].y + p * 0.62, age = t - c.words[i].start, lit = c.lit(i)
            guard low > top else { continue }
            solid(mid, (top + low) / 2, w, low - top, wall); solid(mid, top + 5 * k, w + 22 * k, 10 * k, Self.hex(0x24265A))
            for d in [-0.36, 0.36] { solid(mid + wide[i] * d, top - 14 * k, 5 * k, 30 * k, Self.hex(0x24265A)) }
            let cols = max(2, Int(w / (52 * k))), step = w / Double(cols)
            for a in 0..<cols { for b in 0..<Int(min(11, (low - top) / (50 * k))) {
                let id = i * 211 + a * 19 + b * 5 + n * 37, on = Stage.chance(id, 8)
                // Lights go on floor by floor, from the sign down.
                let wave = Stage.smooth((age - Double(b) * 0.055 - on * 0.1) / 0.12), a_ = (on > 0.72 ? 0.5 : 0.07) * (1 - wave) + wave * (on > 0.24 ? 0.72 + 0.28 * lit : 0.12)
                solid(mid + (Double(a) + 0.5 - Double(cols) / 2) * step, top + (Double(b) + 0.85) * 50 * k, step * 0.5, 25 * k, on > 0.85 ? cool : amber, a_)
            } }
            let sung = age >= 0, power = !sung ? 0 : age < 0.05 ? 1 : age < 0.08 ? 0.45 : 1
            if sung { put(c.texts[i], spots[i].x, spots[i].y, p, Self.hex(0xFFE3B0) + (Self.white - Self.hex(0xFFE3B0)) * Float(lit), 0.55 + 0.45 * power, font: font, glow: 0.15 * lit, lit: lit, whole: c.texts[i], sung: true); halo(Self.hex(0xFF9A3D), (0.45 + 0.25 * lit + 0.1 * beat * lit) * power) }
            else { put("ol:" + c.texts[i], spots[i].x, spots[i].y, p, Self.hex(0x8C8FD0), 0.28, font: font, whole: c.texts[i]) }
        }
    }

    // MARK: Space

    /// A flight past planets, one for every word. Each comes out of the dark as its word is sung.
    mutating func space() {
        let p = 158 * k, font = "System"; s.mood = SIMD4(0.12, 0.13, 0.42, 1)
        let suns = [0xFF8A5C, 0x5CC8FF, 0xC78BFF, 0xFFD166, 0x6FE3A8, 0xFF7FB0].map(Self.hex)
        var spots: [CGPoint] = [], wide: [Double] = [], x = 0.0
        for i in c.texts.indices { let w = c.w(c.texts[i], p, font); wide.append(w); spots.append(CGPoint(x: x + w / 2, y: ((i + n) % 2 == 0 ? 1 : -1) * (70 + 90 * Stage.chance(n, i)) * k)); x += max(w / 2 + 170 * k + (i + 1 < c.texts.count ? c.w(c.texts[i + 1], p, font) / 2 : 0), 430 * k) }      // short words still leave their planets room
        aim(c.texts.indices.map { i in (spots[i].x, spots[i].y, min([1, 1.18, 0.88][(i + n) % 3], r.width * 0.7 / wide[i])) })
        for q in scatter(760 * k, far: 0.12, 60) { shine(q.x, q.y, (300 + 160 * Stage.chance(q.id, 3)) * k, [Self.hex(0x7A3CFF), Self.hex(0x1FA2C9), Self.hex(0xD0407E)][abs(q.id) % 3], 0.42, far: 0.12) }
        for (cell, far, size, seed) in [(74.0, 0.1, 0.9, 100), (128, 0.26, 1.5, 200), (240, 0.5, 2.3, 300)] {
            for q in scatter(cell * k, far: far, seed) {
                let v = Stage.chance(q.id, 4), ink = v > 0.85 ? suns[1] : v > 0.72 ? suns[3] : Self.white
                disc(q.x, q.y, size * (0.6 + 0.7 * v) * k, ink, (0.35 + 0.6 * v) * (0.8 + 0.2 * sin(t * (1 + v * 2) + Double(q.id))), far: far)
            }
        }
        for i in c.texts.indices {
            let id = i + n * 7, R = (120 + 62 * Stage.chance(id, 11)) * k, ink = suns[(i * 5 + n) % 6], age = t - c.words[i].start, lit = c.lit(i), day = 0.16 + 0.84 * Stage.smooth((age + 0.06) / 0.3)
            let at = CGPoint(x: spots[i].x + (Stage.chance(id, 12) - 0.5) * 60 * k, y: spots[i].y - 26 * k), dark = ink * 0.16 + Self.hex(0x080A20) * 0.84, ringed = id % 3 == 0
            shine(at.x, at.y, R * 1.75, ink, 0.3 * day + 0.12 * beat * lit)
            // A ball: ever smaller discs, each a little nearer the light.
            disc(at.x, at.y, R, SIMD4(dark.x, dark.y, dark.z, 1))
            for q in 1..<16 { let u = Double(q) / 16; disc(at.x - R * 0.44 * u, at.y - R * 0.44 * u, R * (1 - 0.66 * u), ink, 0.095 * day) }
            // A ring of dust with the near half in front, or a small moon going around.
            let lean = -0.32 + 0.5 * Stage.chance(id, 13)
            func orbit(_ a: Double, _ size: Double) -> (CGPoint, Bool) {
                let u = cos(a) * size, v = sin(a) * size * 0.24, q = CGPoint(x: at.x + u * cos(lean) - v * sin(lean), y: at.y + u * sin(lean) + v * cos(lean))
                return (q, sin(a) > 0 || hypot(q.x - at.x, q.y - at.y) > R)
            }
            if ringed {
                for (ring, many) in [(1.42, 110), (1.56, 120), (1.7, 130)] { for d in 0..<many {
                    let (q, seen) = orbit((Double(d) + Stage.chance(d, 14) * 0.7) / Double(many) * 2 * .pi + t * 0.16, R * ring)
                    if seen { disc(q.x, q.y, (1.3 + 1.7 * Stage.chance(d, 15)) * k, ink * 0.5 + Self.white * 0.5, (0.3 + 0.5 * Stage.chance(d, 16)) * day) }
                } }
            } else {
                let (q, seen) = orbit(t * 0.8 + Double(id), R * 1.5); if seen { disc(q.x, q.y, 15 * k, Self.hex(0x4B4E6E), 1); disc(q.x - 3 * k, q.y - 3 * k, 11 * k, Self.hex(0xE6E4F2), 0.25 + 0.65 * day) }
            }
            guard age >= 0 else { put("ol:" + c.texts[i], spots[i].x - wide[i] / 2, spots[i].y, p, ink, 0.24, font: font, whole: c.texts[i]); continue }
            put(c.texts[i], spots[i].x - wide[i] / 2, spots[i].y, p, Self.white, min(1, 0.3 + age / 0.08), font: font, glow: 0.1 * lit, lit: lit, whole: c.texts[i], sung: true)
            if let m = s.words.indices.last, s.words[m].whole == c.texts[i] { s.words[m].scale *= 1 + 0.12 * exp(-age * 13) }
            halo(Self.hex(0x05061A), 0.85); halo(ink, 0.25 + 0.35 * lit)
        }
        // Something falls past as each line begins.
        let go = since / 0.75; if go > 0.05, go < 1 {
            let a = CGPoint(x: r.midX + (Stage.chance(n, 21) * 0.5 + 0.35 - go * 0.62) * r.width * 0.8, y: all.minY + (0.08 + 0.2 * Stage.chance(n, 22) + go * 0.26) * r.height)
            for q in 0..<9 { let u = Double(q) / 9; s.marks.append(Mark(from: CGPoint(x: a.x + u * 120 * k, y: a.y - u * 50 * k), to: CGPoint(x: a.x + (u + 0.12) * 120 * k, y: a.y - (u + 0.12) * 50 * k), size: 2.4 * k * (1 - u), alpha: 0.9 * (1 - u) * sin(.pi * go) * show, ink: Self.white, plain: true)) }
        }
    }
}
