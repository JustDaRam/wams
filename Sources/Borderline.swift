import SwiftUI

/// More views for Showreel: a phone keyboard, an old television, handwriting and a pinboard, in royal blue, cream and yellow.
extension Film {
    private static func hex(_ v: UInt32) -> SIMD4<Float> { SIMD4(Float(v >> 16 & 255) / 255, Float(v >> 8 & 255) / 255, Float(v & 255) / 255, 1) }
    private static let royal = hex(0x2E45F5), cream = hex(0xE0D1BE), pale = hex(0xEFEBE8), sand = hex(0xDCCBB0), pen = hex(0x1B1830), yellow = hex(0xF5CF5B), coral = hex(0xF0523C)
    /// The keys, row by row.
    static let keys = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { $0.map(String.init) }

    private func since(_ i: Int) -> Double { t - c.words[i].start }
    private func now(_ size: Int) -> Range<Int> { let l = max(c.last, 0), a = l / size * size; return a..<l + 1 }
    /// A filled shape by its middle, turned about `about` if that is given.
    private mutating func shape(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: SIMD4<Float>, _ a: Double = 1, corner: Double = 0, turn: Double = 0) {
        guard w > 0, h > 0, a > 0.004 else { return }
        s.panes.append(Pane(at: screen(x, y), size: CGSize(width: w * cam.z, height: h * cam.z), corner: corner * cam.z, color: SIMD4(color.x, color.y, color.z, Float(a * show)), turn: turn))
    }
    /// Soft shade under a thing, in a few steps.
    private mutating func shade(_ x: Double, _ y: Double, _ w: Double, _ h: Double, corner: Double, turn: Double = 0, _ a: Double = 0.07) {
        for g in 1...4 { let e = Double(g) * 11 * k; shape(x, y + 12 * k, w + e, h + e, Self.pen, a, corner: corner + e / 2, turn: turn) }
    }
    private func dim(_ y: Double) -> Double {        // clear of the clock and the hint on the lock screen
        guard c.look.full else { return 1 }
        let q = (y - r.minY) / r.height; return Stage.smooth((q - 0.1) / 0.14) * Stage.smooth((0.9 - q) / 0.08)
    }

    // MARK: Keyboard

    private static var typedAs: [String: [String]] = [:]
    /// The keys struck for a word. Other scripts are typed by sound, the way most people do on a phone.
    private static func keyed(_ word: String) -> [String] {
        if word.utf8.count == word.unicodeScalars.count { return word.lowercased().map(String.init) }
        if let k = typedAs[word] { return k }
        if typedAs.count > 2000 { typedAs.removeAll() }
        let k = (word.applyingTransform(.toLatin, reverse: false) ?? word).folding(options: .diacriticInsensitive, locale: nil).lowercased().filter(\.isLetter).map(String.init)
        typedAs[word] = k; return k
    }
    /// The words typed on a phone, each key lighting up as it is struck.
    mutating func typing() {
        let q = k * (c.look.full ? 0.9 : 0.84), up = 1 - Stage.spring(max(0, since), 11), wide = 1010 * q, key = 88 * q, gap = 12 * q, tall = 580 * q, y = -12 * q * (c.look.full ? 1 : 0) + up * 280 * q
        s.mood = SIMD4(Self.royal.x, Self.royal.y, Self.royal.z, 2)
        shade(0, y, wide, tall, corner: 60 * q); shape(0, y, wide + 14 * q, tall + 14 * q, Self.hex(0xB9B6B4), corner: 66 * q)
        shape(0, y, wide, tall, Self.hex(0xD3CEC9), corner: 60 * q); shape(0, y - tall / 2 + 82 * q, wide, 164 * q, Self.pale, corner: 60 * q); shape(0, y - tall / 2 + 122 * q, wide, 84 * q, Self.pale)
        // When each letter of the word being sung is struck.
        var struck: [String: Double] = [:]
        if c.last >= 0 {
            for i in max(0, c.last - 1)...c.last {
                let l = Self.keyed(c.texts[i]), pace = min(0.06, (c.next(i) - c.words[i].start) * 0.7 / Double(max(l.count, 1)))
                for (j, v) in l.enumerated() { let age = since(i) - Double(j) * pace; if age >= 0 { struck[v] = min(struck[v] ?? 9, age) } }
                let space = since(i) - Double(l.count) * pace; if space >= 0 { struck[" "] = min(struck[" "] ?? 9, space) }
            }
        }
        func hot(_ v: String) -> Double { 1 - Stage.smooth(((struck[v] ?? 9) - 0.08) / 0.2) }
        let first = y - tall / 2 + 164 * q + 22 * q + key / 2
        for (row, line) in Self.keys.enumerated() {
            for (j, v) in line.enumerated() {
                let x = (Double(j) - Double(line.count - 1) / 2) * (key + gap), ky = first + Double(row) * (key + gap), on = hot(v)
                shape(x, ky + 3 * q, key, key, Self.hex(0xA9A4A0), corner: 15 * q); shape(x, ky + 2 * q * on, key, key, Self.pale + (Self.yellow - Self.pale) * Float(on), corner: 15 * q)
                put(v, x - c.w(v, 42 * q, "Plain") / 2, ky + 2 * q * on, 42 * q, Self.pen, 1, font: "Plain")
            }
        }
        let bar = first + 3 * (key + gap) - 14 * q, on = hot(" ")
        shape(0, bar + 3 * q, 520 * q, 60 * q, Self.hex(0xA9A4A0), corner: 15 * q); shape(0, bar, 520 * q, 60 * q, Self.pale + (Self.yellow - Self.pale) * Float(on), corner: 15 * q)
        // The box with the words, and the button to send them.
        let field = y - tall / 2 + 84 * q, left = -wide / 2 + 40 * q
        shape(-48 * q, field, wide - 176 * q, 114 * q, Self.hex(0xC4BFBB), corner: 57 * q); shape(-48 * q, field, wide - 181 * q, 109 * q, Self.white, corner: 55 * q)
        shape(wide / 2 - 78 * q, field, 92 * q, 92 * q, Self.royal, corner: 46 * q); put("sf:arrow.up", wide / 2 - 78 * q - c.w("sf:arrow.up", 46 * q, "System") / 2, field, 46 * q, Self.white, 1, font: "System")
        guard c.last >= 0 else { return }
        let end = words(now(4), left + 44 * q, field, 74 * q, room: wide - 290 * q, font: "Strong", Self.pen, left: true, hold: 4)
        if since(c.last) < 0.35 || (t * 1.7).truncatingRemainder(dividingBy: 1) < 0.55 { shape(end + 9 * q, field, 5 * q, 76 * q, Self.royal) }
    }

    /// Words side by side in one font, each uncovered as it is sung. `hold` keeps room for that many, so nothing shifts. Returns the right end.
    @discardableResult private mutating func words(_ part: Range<Int>, _ x: Double, _ y: Double, _ size: Double, room: Double, font: String, _ color: SIMD4<Float>, left: Bool = false, hold: Int, loud: Bool = false, back: SIMD4<Float>? = nil, slow: Double = 0.1) -> Double {
        func text(_ i: Int) -> String { loud ? c.texts[i].uppercased() : c.texts[i] }
        let all = part.lowerBound..<min(part.lowerBound + hold, c.texts.count), at100 = all.map { c.w(text($0), size, font) }, space = size * (loud ? 0.2 : 0.27)
        let p = size * min(1, room / max(at100.reduce(0, +) + space * Double(all.count - 1), 1)), gap = space * p / size, full = part.reduce(-gap) { $0 + c.w(text($1), p, font) + gap }
        var from = left ? x : x - full / 2, end = from
        for i in part {
            let w = c.w(text(i), p, font), age = max(0, since(i)), wipe = min(1, 0.35 + age / slow)
            if let back { for d in [0.045, 0.025] { put(text(i), from + p * d, y + p * d, p, back, 1, font: font, wipe: wipe) } }
            put(text(i), from, y, p, color, 1, font: font, lit: c.lit(i), whole: c.texts[i], wipe: wipe, sung: true)
            end = from + w * wipe; from += w + gap
        }
        return end
    }

    // MARK: Television

    /// An old television in front of a blue curtain. Every word changes the channel.
    mutating func television() {
        s.mood = SIMD4(0.045, 0.055, 0.26, 2)
        let q = c.look.full ? k : k * 0.86, y = c.look.full ? -28 * q : -8 * q, W = 730 * q, H = 560 * q
        // The curtain: folds, brighter behind the set.
        let fold = 46 * k, half = r.width / 2 / cam.z, many = Int(half / fold) + 2, top = (all.minY - r.midY) / cam.z, low = r.height / 2 / cam.z
        for i in -many...many {
            let x = Double(i) * fold, near = exp(-pow(x / (560 * k), 2)), wave = 0.5 + 0.5 * sin(Double(i) * 2.4 + 0.25 * sin(t * 0.5 + Double(i) * 0.4))
            shape(x, (top + low) / 2, fold + 1, low - top + 40 * k, Self.royal, 0.05 + 0.2 * near * wave)
        }
        shape(0, low - 10 * k, half * 2 + 40 * k, 150 * k, Self.hex(0x080A33), 0.3)
        shade(0, y, W, H, corner: 62 * q, 0.12); shape(0, y, W, H, Self.hex(0xA79F8D), corner: 62 * q); shape(0, y - 4 * q, W - 8 * q, H - 12 * q, Self.hex(0xD6CEBC), corner: 58 * q)
        let sw = 620 * q, sh = 410 * q, sy = y - 44 * q, i = max(c.last, 0), age = c.last < 0 ? 9 : since(i)
        shape(0, sy, sw + 34 * q, sh + 34 * q, Self.hex(0x23243A), corner: 48 * q); shape(0, sy, sw, sh, Self.hex(0x090C45), corner: 36 * q)
        channel(i + n, 0, sy, sw - 30 * q, sh - 30 * q, q)
        for j in 0..<20 { shape(0, sy + (Double(j) - 9.5) * sh / 21, sw - 12 * q, 3 * q, Self.hex(0x05062A), 0.2) }
        // A flash as the channel changes, and a bright line rolling down.
        shape(0, sy, sw, sh, Self.pale, 0.45 * exp(-age * 16), corner: 36 * q)
        shape(0, sy - sh * 0.42 + (t * 0.23).truncatingRemainder(dividingBy: 1) * sh * 0.84, sw - 10 * q, 26 * q, Self.pale, 0.05)
        for j in 0..<8 { shape(30 * q + Double(j) * 17 * q, y + H / 2 - 44 * q, 9 * q, 36 * q, Self.hex(0x8E8776), corner: 3 * q) }
        for x in [245.0, 303] { shape(x * q, y + H / 2 - 42 * q, 40 * q, 40 * q, Self.hex(0x8E8776), corner: 20 * q); shape(x * q - 2 * q, y + H / 2 - 45 * q, 34 * q, 34 * q, Self.hex(0xEBE5D8), corner: 17 * q) }
        shape(-W / 2 + 80 * q, y + H / 2 - 42 * q, 16 * q, 16 * q, Self.coral, 0.6 + 0.4 * beat, corner: 8 * q)
        guard c.last >= 0 else { return }
        words(now(2), 0, sy, 200 * q, room: sw * 0.86, font: "Impact", Self.hex(0xEFE8D8), hold: 2, loud: true, back: Self.royal, slow: 0.08)
    }
    /// What is on: an eye, a moon over water, bars that dance, or a tunnel. All of it stays inside the glass.
    private mutating func channel(_ n: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ q: Double) {
        let glow = Self.hex(0x6173FF)          // light enough to shine, dark enough for the words
        switch n % 4 {
        case 0:
            let look = sin(t * 0.9) * w * 0.05
            for (d, a) in [(0.98, 0.16), (0.84, 0.3), (0.7, 0.5)] { shape(x, y, w * 0.92 * d, h * 0.86 * d, Self.royal, a, corner: h * 0.43 * d) }
            shape(x, y, w * 0.6, h * 0.5, glow, 0.9, corner: h * 0.25); shape(x + look, y, h * 0.46, h * 0.46, Self.hex(0x1B2BB5), corner: h * 0.23); shape(x + look, y, h * 0.22, h * 0.22, Self.hex(0x070934), corner: h * 0.11)
            shape(x + look + h * 0.09, y - h * 0.1, h * 0.08, h * 0.08, Self.white, 0.9, corner: h * 0.04)
        case 1:
            shape(x, y, w + 30 * q, h + 30 * q, Self.royal, 0.32, corner: 36 * q); let sea = h * 0.32, floor = y + h / 2 + 15 * q
            shape(x, floor - sea / 2, w + 30 * q, sea, Self.hex(0x0D1366), corner: 36 * q); shape(x, floor - sea * 0.75, w + 30 * q, sea / 2, Self.hex(0x0D1366))
            for (d, a) in [(0.66, 0.14), (0.54, 0.25), (0.4, 0.95)] { shape(x + w * 0.2, y - h * 0.12, h * d, h * d, glow, a, corner: h * d / 2) }
            for j in 0..<6 { let wave = sin(t * 1.6 + Double(j)); shape(x + w * 0.2 + wave * w * 0.02, y + h * (0.27 + 0.037 * Double(j)), w * (0.4 - 0.045 * Double(j)), 6 * q, Self.pale, 0.7 - 0.09 * Double(j), corner: 3 * q) }
        case 2:
            let bars = 19
            for j in 0..<bars {
                let v = 0.18 + 0.7 * abs(sin(t * (1.5 + 2 * Stage.chance(j, 7)) + Double(j) * 1.7)) * (0.7 + 0.3 * beat), b = w / Double(bars)
                shape(x + (Double(j) - Double(bars - 1) / 2) * b, y + h * 0.48 - h * v * 0.48, b * 0.7, h * v * 0.96, j % 3 == 0 ? glow : Self.royal, j % 3 == 0 ? 0.55 : 0.9, corner: b * 0.16)
            }
        default:
            for j in (0..<6).reversed() { let d = (Double(j) + (t * 0.8).truncatingRemainder(dividingBy: 1)) / 6; shape(x, y, w * d, h * d, j % 2 == Int(t * 0.8) % 2 ? Self.royal : Self.hex(0x141C8F), 0.62, corner: h * d * 0.3) }
        }
    }

    // MARK: Handwriting

    /// Written with a pen on cream paper, the line so far in small print beneath.
    mutating func handwriting() {
        s.mood = SIMD4(Self.cream.x, Self.cream.y, Self.cream.z, 2)
        for i in 0..<70 {        // the grain of the paper
            let x = (Stage.chance(i, 1) - 0.5) * r.width, y = (Stage.chance(i, 2) - 0.5) * r.height, long = (6 + 26 * Stage.chance(i, 3)) * k
            shape(x, y, long, 1.6 * k, i % 2 == 0 ? Self.white : Self.hex(0xA8927A), 0.3 * dim(screen(x, y).y), turn: Stage.chance(i, 4) * 3)
        }
        guard c.last >= 0 else { return }
        words(now(3), 0, -50 * k, 230 * k, room: r.width * 0.76, font: "Snell Roundhand", Self.pen, hold: 3, slow: 0.16)
        // Small print, broken into rows that never change once written.
        let p = 34 * k, room = min(r.width * 0.72, 820 * k), gap = p * 0.26
        var rows: [[Int]] = [[]], x = 0.0
        for i in c.texts.indices { let w = c.w(c.texts[i], p, "Baskerville"); if x > 0, x + w > room { rows.append([]); x = 0 }; rows[rows.count - 1].append(i); x += w + gap }
        let at = max(0, (rows.firstIndex { $0.contains(c.last) } ?? 0) - 1)
        for (j, row) in rows[at..<min(at + 2, rows.count)].enumerated() {
            var x = -(row.reduce(-gap) { $0 + c.w(c.texts[$1], p, "Baskerville") + gap }) / 2
            for i in row { if i <= c.last { put(c.texts[i], x, 146 * k + Double(j) * p * 1.35, p, Self.pen, 0.8 * min(1, 0.3 + since(i) / 0.25), font: "Baskerville", sung: true) }; x += c.w(c.texts[i], p, "Baskerville") + gap }
        }
    }

    // MARK: Pinboard

    /// A blue wall of paper scraps. The words are pinned to it on labels of their own.
    mutating func pinboard() {
        let wall = Self.hex(0x2836A6); s.mood = SIMD4(wall.x, wall.y, wall.z, 2)
        let cell = 205 * k, step = 172 * k, half = CGSize(width: r.width / 2 / cam.z, height: r.height / 2 / cam.z), nx = Int(half.width / cell) + 2, ny = Int(half.height / step) + 1, drift = since * 9 * k
        for i in -nx...nx { for j in -ny...ny {
            let id = (i + 40) * 97 + j + 40 + n * 13, x = (Double(i) + (j % 2 == 0 ? 0 : 0.5) + 0.3 * (Stage.chance(id, 1) - 0.5)) * cell - drift, y = (Double(j) + 0.3 * (Stage.chance(id, 2) - 0.5)) * step
            scrap(id, x, y, (Stage.chance(id, 3) - 0.5) * 0.5)
        } }
        guard c.last >= 0 else { return }
        // Three labels to a group, set out for the whole group at once so none has to move.
        let first = max(c.last, 0) / 3 * 3, group = first..<min(first + 3, c.texts.count), wide = group.map { c.w(c.texts[$0], 142 * k, "Baskerville") + 84 * k }
        let q = min(1, r.width * 0.86 / max(wide.reduce(0, +) + 26 * k * Double(group.count - 1), 1)), p = 142 * k * q
        var x = -(wide.reduce(0, +) + 26 * k * Double(group.count - 1)) * q / 2
        for (j, i) in group.enumerated() {
            let w = wide[j] * q, mid = x + w / 2, lean = [-0.055, 0.04, -0.03][(j + n) % 3], y = [-62.0, 34, -24][(j + n) % 3] * k; x += w + 26 * k * q
            guard since(i) >= -0.02 else { continue }
            let land = Stage.spring(since(i) + 0.05, 24), big = 1.12 - 0.12 * land, h = p * 1.42
            shade(mid, y, w * big, h * big, corner: 3 * k, turn: lean); shape(mid, y, w * big, h * big, Self.sand, corner: 3 * k, turn: lean)
            shape(mid - sin(lean) * -h * 0.5, y - h * 0.5 * big, 96 * k, 30 * k, Self.pale, 0.6, turn: lean - 0.04)          // tape
            put(c.texts[i], mid - c.w(c.texts[i], p, "Baskerville") / 2, y, p, Self.pen, 1, font: "Baskerville", turn: lean, lit: c.lit(i), whole: c.texts[i], sung: true)
        }
    }
    /// One scrap of paper: a barcode, a ticket, a yellow note, a photo, a star or tape. Lines stand in for print, so nothing can be read.
    private mutating func scrap(_ id: Int, _ x: Double, _ y: Double, _ turn: Double) {
        let a = dim(screen(x, y).y); guard a > 0.01 else { return }
        func part(_ dx: Double, _ dy: Double, _ w: Double, _ h: Double, _ color: SIMD4<Float>, _ v: Double = 1, corner: Double = 0) {
            let X = dx * k, Y = dy * k; shape(x + X * cos(turn) - Y * sin(turn), y + X * sin(turn) + Y * cos(turn), w * k, h * k, color, a * v, corner: corner * k, turn: turn)
        }
        let dull = Self.hex(0xC9B797)
        switch Int(Stage.chance(id, 5) * 7) {
        case 0:
            part(3, 6, 150, 78, Self.pen, 0.3); part(0, 0, 150, 78, dull); var at = -62.0, j = 0
            while at < 60 { let w = 2 + 5 * Stage.chance(id, 20 + j); part(at + w / 2, -5, w, 48, Self.pen, 0.9); at += w + 2 + 4 * Stage.chance(id, 60 + j); j += 1 }
        case 2:
            part(3, 6, 168, 74, Self.pen, 0.3); part(0, 0, 168, 74, dull); part(-68, 0, 32, 74, Self.coral)
            part(18, -12, 104, 15, Self.pen, 0.85); part(4, 14, 76, 5, Self.pen, 0.5)
        case 3:
            part(3, 7, 118, 124, Self.pen, 0.3); part(0, 0, 118, 124, Self.hex(0xE0AE3E)); for j in 0..<4 { part(-6, -34 + Double(j) * 19, 86 - 12 * Double(j % 3), 5, Self.pen, 0.6) }
        case 4:
            part(3, 7, 104, 126, Self.pen, 0.3); part(0, 0, 104, 126, Self.pale); part(0, -10, 86, 88, Self.hex(0x10186B)); part(8, -14, 44, 44, Self.pale, 0.75, corner: 22); part(0, 23, 86, 22, Self.royal, 0.8)
        case 1, 5: for j in 0..<3 { shape(x, y, 64 * k, 13 * k, Self.hex(0xE0AE3E), a, corner: 6.5 * k, turn: turn + Double(j) * .pi / 3) }        // a paper star
        default: part(0, 0, 128, 30, Self.pale, 0.35)
        }
    }
}
