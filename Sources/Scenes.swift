import SwiftUI

extension LyricStyle {
    static let groups: [(name: String, styles: [LyricStyle])] = [
        ("Moving words", [.flow, .kinetic, .stack, .reveal, .depth, .billboard, .lens, .icons, .lensIcons, .wall, .glide, .reels, .silk, .formation, .subtitle]),
        ("Full-screen scenes", [.code, .board, .plan, .studio, .neon, .showreel, .skyline, .space]),
        ("Scenes", [.typed, .typedIcons, .branches, .web, .stars, .spray]),
        ("Phone screens", [.messages, .payments, .map, .alerts]),
        ("Dots that dodge the pointer", [.record, .rose])]

    var hint: String {
        switch self {
        case .flow: return "Large lines drift up as they are sung, each word filling softly."
        case .kinetic: return "Big words land askew and kick with the beat."
        case .stack: return "One word at a time climbs a column."
        case .reveal: return "Each word is uncovered for as long as it is sung."
        case .depth: return "Words fly in from far behind the glass."
        case .billboard: return "Words land one by one on a wall that swings slowly."
        case .lens: return "Three stacked words swell through a lens."
        case .icons: return "A centered stack, with a picture for words that have one."
        case .lensIcons: return "The lens, with pictures beside the words."
        case .wall: return "The whole song rises on one wall, letter by letter."
        case .glide: return "Short phrases come into focus letter by letter, then lift away."
        case .reels: return "Three words drop into place beside a changing picture."
        case .silk: return "Words come into focus where they stand."
        case .formation: return "Words step out of a row into a new shape each line."
        case .subtitle: return "Small and quiet, along the bottom."
        case .code: return "The song is written as a program, with a new view for every line. Uses its own colors."
        case .board: return "A station board flips each word into place. Uses its own colors."
        case .plan: return "Every word is drawn up and measured on a blueprint. Uses its own colors."
        case .studio: return "The song laid out in a studio, a clip for every word. Uses its own colors."
        case .neon: return "Each word is a neon sign that flickers on. Uses its own colors."
        case .showreel: return "A fast edit: a map, a phone, an old TV, handwriting, a pinboard, another view for every line. Uses its own colors."
        case .skyline: return "Words are signs on the roofs of a city at night. Uses its own colors."
        case .space: return "A flight past planets, one lit up by every word. Uses its own colors."
        case .typed: return "Typed out like code, with a blinking cursor."
        case .typedIcons: return "Typed out, with pictures after the words."
        case .branches: return "A branch grows, and every word lights a bud."
        case .web: return "Each line spins a web, a strand for every word."
        case .stars: return "Each line is traced star by star."
        case .spray: return "Drops gather into each word."
        case .messages: return "A chat with a bubble for every line. Uses its own colors."
        case .payments: return "Every line pays in. Amounts are made up. Uses its own colors."
        case .map: return "A walk through a made-up city, a pin for every line. Uses its own colors."
        case .alerts: return "Lines arrive as notifications and stack up. Uses its own colors."
        case .record: return "A spinning record whose dots snap into the words."
        case .rose: return "A swaying rose whose petals snap into the words."
        }
    }
    /// Styles that show one lasting scene through the whole song, not one line at a time.
    /// Styles filmed by a moving camera, which can fill a whole screen.
    /// The light's colors around a full-screen scene, when they are automatic.
    var ring: (Color, Color)? {
        switch self {
        case .code: return (Color(hex: 0x9A7BFF), Color(hex: 0x5CC8FF))
        case .board: return (Color(hex: 0xFFC24A), Color(hex: 0xFFF0D0))
        case .plan: return (Color(hex: 0x2F80FF), Color(hex: 0xBFE6FF))
        case .studio: return (Color(hex: 0xFA6B8C), Color(hex: 0x5CB8FF))
        case .neon: return (Color(hex: 0xFF5C9E), Color(hex: 0x59E6FF))
        case .showreel: return (Color(hex: 0x6A2BFF), Color(hex: 0x1F62F0))
        case .skyline: return (Color(hex: 0x5A55E8), Color(hex: 0xFFC46B))
        case .space: return (Color(hex: 0x7A3CFF), Color(hex: 0x5CC8FF))
        default: return nil
        }
    }
    var film: Bool { [.code, .board, .plan, .studio, .neon, .showreel, .skyline, .space].contains(self) }
    var lasting: Bool { film || [.flow, .glide, .wall, .messages, .payments, .map, .alerts, .record, .rose].contains(self) }
    /// Seconds ahead of the singing this style runs, so a word can be read as it is sung and not only once it has finished arriving.
    /// Styles that fill a word while it is sung get just enough to begin on time.
    var lead: Double {
        switch self {
        case .messages, .payments, .map, .alerts: return 0.16
        case .glide: return 0.14
        case .depth: return 0.11
        case .icons: return 0.07
        case .flow, .reveal, .subtitle, .silk: return 0.06
        case .stack, .lens, .lensIcons, .spray, .reels, .plan, .studio, .neon, .skyline, .space, .record, .rose: return 0      // there already
        default: return 0.05
        }
    }
    var byLetter: Bool { [.flow, .lens, .lensIcons, .wall, .glide, .code, .board, .typed, .typedIcons].contains(self) }
    var pictures: Bool { [.icons, .lensIcons, .glide, .reels, .typedIcons, .payments].contains(self) }
    var wordFont: String? { [.code, .board, .plan, .typed, .typedIcons].contains(self) ? "Code" : self == .studio ? "Strong" : self == .showreel ? "System" : self == .skyline ? "Avenir Next" : self == .space ? "System" : self == .neon ? "Rounded" : [.messages, .payments, .map, .alerts].contains(self) ? "Plain" : nil }
}

/// Apple's own symbols for words that have an obvious one.
enum Icon {
    static let table: [String: String] = {
        var t: [String: String] = [:]
        for (symbol, words) in [
            "heart.fill": "heart love lover loving loved darling baby", "heart.slash.fill": "heartbreak heartbroken broken", "sun.max.fill": "sun sunshine sunlight sunny day summer",
            "moon.fill": "moon moonlight night midnight tonight", "moon.zzz.fill": "sleep sleeping asleep", "xmark.circle.fill": "lose losing lost", "arrow.left": "left leave leaving", "moon.stars.fill": "dream dreaming dreamer", "star.fill": "star stars", "sparkles": "magic shine shining sparkle glitter diamond gold golden",
            "cloud.fill": "cloud", "cloud.rain.fill": "rain raining tear", "cloud.bolt.fill": "storm thunder", "bolt.fill": "lightning electric energy power", "snowflake": "snow cold winter ice frozen",
            "flame.fill": "fire flame burn burning hot", "drop.fill": "water drop blood", "water.waves": "wave ocean sea tide river", "wind": "wind breeze air", "leaf.fill": "leaf autumn fall green",
            "tree.fill": "tree forest", "camera.macro": "flower rose garden", "mountain.2.fill": "mountain hill", "globe.americas.fill": "world earth", "house.fill": "home house", "building.2.fill": "city town",
            "door.left.hand.open": "door", "bed.double.fill": "bed", "car.fill": "car drive driving ride", "road.lanes": "road street highway", "airplane": "plane fly flying flight", "bicycle": "bike bicycle",
            "sailboat.fill": "boat ship sail", "tram.fill": "train", "figure.walk": "walk walking step", "figure.run": "run running", "figure.dance": "dance dancing dancer", "music.note": "music song sing singing melody sound",
            "headphones": "listen hear", "guitars.fill": "guitar", "mic.fill": "voice speak say", "speaker.wave.3.fill": "loud", "phone.fill": "phone call calling", "envelope.fill": "letter mail", "bubble.left.fill": "talk talking word",
            "eye.fill": "eye see look watch", "hand.raised.fill": "hand stop", "hand.wave.fill": "hello goodbye bye", "face.smiling": "smile happy laugh", "brain.head.profile": "mind think thinking know knew", "person.fill": "man boy woman girl",
            "person.2.fill": "friend together people", "crown.fill": "king queen crown", "dollarsign.circle.fill": "money cash rich dollar", "bag.fill": "bag", "gift.fill": "gift birthday present", "lock.fill": "lock locked secret",
            "key.fill": "key", "clock.fill": "time clock hour minute", "calendar": "monday tuesday wednesday thursday friday saturday sunday week month year", "sunrise.fill": "morning sunrise dawn", "sunset.fill": "sunset evening",
            "lightbulb.fill": "light", "camera.fill": "picture photo camera", "tv.fill": "tv movie", "gamecontroller.fill": "game play playing", "trophy.fill": "win winner", "flag.fill": "flag", "book.fill": "book story read",
            "pencil": "write", "cup.and.saucer.fill": "coffee tea", "wineglass.fill": "wine drink drunk", "fork.knife": "eat food", "pawprint.fill": "dog cat wolf", "bird.fill": "bird", "fish.fill": "fish",
            "tshirt.fill": "shirt clothes dress", "cross.fill": "pray heaven", "mappin": "place here", "arrow.up": "up high higher", "arrow.down": "down low", "questionmark": "why what who", "xmark": "no never", "checkmark": "yes", "infinity": "forever always",
            "hourglass": "wait waiting", "bandage.fill": "hurt pain", "sailboat": "harbor", "scissors": "cut", "bell.fill": "bell ring", "wand.and.stars": "wish"
        ] { for w in words.split(separator: " ") { t[String(w)] = "sf:" + symbol } }
        // The same for common words in Hindi, Tamil and Telugu songs.
        for (symbol, words) in [
            "heart.fill": "दिल प्यार इश्क़ इश्क मोहब्बत காதல் காதலே இதயம் நெஞ்சம் நெஞ்சே ప్రేమ ప్రేమా హృదయం గుండె", "eye.fill": "आँखें आँखों आंखें आंखों नज़र கண் கண்கள் கண்ணே కళ్ళు కన్నులు కనులు",
            "moon.fill": "चाँद चांद रात रातें நிலா நிலவு இரவு చందమామ జాబిలి రాత్రి", "sun.max.fill": "सूरज धूप சூரியன் வெயில் సూర్యుడు ఎండ", "star.fill": "तारे सितारे सितारा விண்மீன் நட்சத்திரம் నక్షత్రం తారలు",
            "cloud.rain.fill": "बारिश बरसात सावन மழை மழையே వాన వర్షం", "wind": "हवा हवाएँ हवाएं காற்று காற்றே గాలి", "camera.macro": "फूल गुलाब பூ பூக்கள் மலர் పువ్వు పూలు పూవు", "flame.fill": "आग தீ நெருப்பு నిప్పు మంట",
            "water.waves": "समंदर समुंदर दरिया लहर लहरें கடல் அலை அலைகள் సముద్రం అలలు అల", "music.note": "गीत गाना संगीत பாடல் பாட்டு இசை పాట సంగీతం", "house.fill": "घर வீடு ఇల్లు", "moon.stars.fill": "सपना सपने ख़्वाब ख्वाब கனவு கனவுகள் கனவே కల కలలు",
            "sunrise.fill": "सुबह காலை விடியல் ఉదయం", "clock.fill": "वक़्त वक्त समय நேரம் సమయం", "globe.americas.fill": "दुनिया உலகம் ప్రపంచం లోకం", "figure.dance": "नाच ஆட்டம் నాట్యం", "crown.fill": "राजा रानी ராஜா ராணி రాజు రాణి"
        ] { for w in words.split(separator: " ") { t[String(w)] = "sf:" + symbol } }
        return t
    }()
    private static var known: [String: String?] = [:]
    static func of(_ word: String) -> String? {
        if let k = known[word] { return k }
        var w = word.lowercased().replacingOccurrences(of: "’", with: "'")
        if w.hasSuffix("'s") { w.removeLast(2) }
        w = w.filter(\.isLetter)
        let found = table[w] ?? (w.hasSuffix("es") ? table[String(w.dropLast(2))] : nil) ?? (w.hasSuffix("s") ? table[String(w.dropLast())] : nil) ?? (w.hasSuffix("in") ? table[w + "g"] : nil)
        if known.count > 4000 { known.removeAll() }
        known[word] = .some(found); return found
    }
    static func picture(_ name: String, _ points: Double) -> NSImage? {
        NSImage(systemSymbolName: String(name.dropFirst(3)), accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: points, weight: .semibold))
    }
}

/// One line at one moment, with the questions every style asks about it.
struct Cue {
    let n: Int, line: Line, t: Double, look: LyricLook, size: CGSize, beat: Double, come: Double, go: Double, here: CGPoint
    let texts: [String]
    var words: [Word] { line.words }
    var unit: Double { size.height / 900 }
    var points: Double { look.size * unit }
    var wide: Double { size.width * 0.82 }
    var show: Double { come * (1 - go) }

    init(_ n: Int, _ lyrics: Lyrics, _ t: Double, _ look: LyricLook, _ size: CGSize, _ beat: Double, come: Double, go: Double) {
        self.n = n; line = lyrics.lines[n]; self.t = t; self.look = look; self.size = size; self.beat = beat; self.come = come; self.go = go
        here = CGPoint(x: size.width * look.x, y: size.height * look.y); texts = line.words.map(\.text)
    }
    var last: Int { words.lastIndex { $0.start <= t } ?? -1 }
    func into(_ i: Int, _ seconds: Double = 0.28, late: Double = 0) -> Double { i < 0 ? 0 : Stage.land((t - words[i].start - late) / seconds * look.speed) }
    /// How far a column of words has climbed. Every word adds its own push, so quick words blend into one move instead of restarting it.
    static func climb(_ words: [Word], _ t: Double, _ speed: Double) -> Double { words.reduce(-1) { $0 + Stage.spring((t - $1.start + 0.07) * speed, 17) } }
    func next(_ i: Int) -> Double { i + 1 < words.count ? words[i + 1].start : max(line.end, words[i].start + 0.4) }
    func lit(_ i: Int) -> Double { Stage.smooth((t - words[i].start) / 0.09) * (1 - Stage.smooth((t - next(i)) / 0.25)) }
    /// How much of a word has been sung, 0 to 1.
    func fill(_ i: Int) -> Double { min(max((t - words[i].start) / min(max(next(i) - words[i].start, 0.12), 1.4), 0), 1) }
    func w(_ s: String, _ p: Double, _ font: String? = nil) -> Double { var l = look; if let font { l.font = font }; return Stage.width(s, l, p) }
    /// The size at which `s` is no wider than `room`.
    func fit(_ s: String, _ p: Double, _ room: Double, _ font: String? = nil) -> Double { p * min(1, room / max(w(s, p, font), 1)) }

    func word(_ i: Int, _ x: Double, _ y: Double, _ p: Double, font: String? = nil) -> Placed {
        Placed(text: texts[i], at: CGPoint(x: here.x + x, y: here.y + y), points: p, width: w(texts[i], p, font), lit: lit(i), sung: t >= words[i].start, id: i, font: font)
    }
    /// The same word in single letters, each free to move on its own.
    func letters(_ i: Int, _ x: Double, _ y: Double, _ p: Double, font: String? = nil, typed: Bool = false) -> [Placed] {
        let parts = typed ? texts[i].letters : texts[i].parts, full = w(texts[i], p, font), l = lit(i)
        var so = "", at = x - full / 2
        return parts.indices.map { j in
            // Measured with the letters before it, so pairs like "To" sit as close as they do in a whole word.
            let wide = w(parts[j], p, font); so += parts[j]; at = x - full / 2 + w(so, p, font) - wide
            return Placed(text: parts[j], at: CGPoint(x: here.x + at + wide / 2, y: here.y + y), points: p, width: wide, lit: l, sung: t >= words[i].start, whole: texts[i], id: i * 100 + j, font: font)
        }
    }
    func icon(_ name: String, _ x: Double, _ y: Double, _ p: Double, id: Int, alpha: Double, ink: SIMD4<Float>? = nil) -> Placed {
        Placed(text: name, at: CGPoint(x: here.x + x, y: here.y + y), points: p, width: w(name, p), alpha: alpha, id: 5000 + n * 200 + id, ink: ink ?? look.highlight)
    }
    /// Words a few at a time: the group on stage and, while it leaves, the one before. `leave` runs 0 to 1.
    func groups(of k: Int, early: Double = 0) -> [(range: Range<Int>, since: Double, leave: Double)] {
        var out: [(Range<Int>, Double, Double)] = []
        for a in stride(from: 0, to: words.count, by: k) {
            let b = min(a + k, words.count), start = a == 0 ? -1e6 : words[a].start - early
            let leave = b < words.count ? Stage.smooth((t - words[b].start + early) / 0.32 * look.speed) : 0
            if t >= start, leave < 1 { out.append((a..<b, words[a].start - early, leave)) }
        }
        return out
    }
}

extension Stage {
    /// Rows that share a left edge, the block centered on zero.
    static func leftRows(_ w: [Double], gap: Double, max room: Double, step: Double) -> (at: [CGPoint], width: Double, height: Double) {
        var x = 0.0, y = 0.0, at: [CGPoint] = [], most = 0.0
        for v in w {
            if x > 0, x + gap + v > room { x = 0; y += step }
            if x > 0 { x += gap }
            at.append(CGPoint(x: x + v / 2, y: y + step / 2)); x += v; most = Swift.max(most, x)
        }
        return (at.map { CGPoint(x: $0.x - most / 2, y: $0.y - (y + step) / 2) }, most, y + step)
    }
    private static func mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ k: Double) -> SIMD4<Float> { a + (b - a) * Float(min(Swift.max(k, 0), 1)) }

    // MARK: One line at a time

    mutating func perform(_ c: Cue) {
        let points = c.points, look = c.look, wide = c.wide, t = c.t
        switch look.style {
        case .billboard:
            let p = points * 1.15, sizes = c.texts.map { c.fit($0, p, wide * 0.6) }, w = zip(c.texts, sizes).map { c.w($0, $1) }
            let r = Self.leftRows(w, gap: p * 0.38, max: wide * 0.6, step: p * 1.12), yaw = -0.38 + 0.26 * sin(t * 0.4 * look.speed + Double(c.n))
            func wall(_ x: Double, _ y: Double) -> (CGPoint, Double) {
                let z = 1 / (1 + x / c.size.width * sin(yaw) * 1.5)
                return (CGPoint(x: c.here.x + x * cos(yaw) * z, y: c.here.y + (y - c.go * points * 1.4) * z), z)
            }
            let halfW = r.width / 2 + p, halfH = r.height / 2 + p * 0.5
            for k in 0...6 {
                let f = Double(k) / 3 - 1
                marks.append(Mark(from: wall(f * halfW, -halfH).0, to: wall(f * halfW, halfH).0, size: c.unit, alpha: 0.16 * c.show, lit: 0))
                if k % 2 == 0 { marks.append(Mark(from: wall(-halfW, f * halfH).0, to: wall(halfW, f * halfH).0, size: c.unit, alpha: 0.16 * c.show, lit: 0)) }
            }
            for i in c.texts.indices where t >= c.words[i].start {
                let k = c.into(i, 0.26), (at, z) = wall(r.at[i].x, r.at[i].y)
                var v = c.word(i, 0, 0, sizes[i]); v.at = at; v.yaw = yaw
                v.scale = z * (1 + 0.3 * (1 - k)); v.blur = (1 - k) * p * 0.12; v.alpha = min(1, k * 1.6) * c.show
                words.append(v)
            }

        case .lens, .lensIcons:
            let climb = Cue.climb(c.words, t, look.speed), gap = points * 1.32, tall = points * 2.7
            for i in c.texts.indices where abs(Double(i) - climb) < 1.7 {
                let p = c.fit(c.texts[i], points * 1.2, wide * 0.58), d = Double(i) - climb, full = c.w(c.texts[i], p)
                let round = Swift.max(full * 1.5, points * 5), sy = min(Swift.max(d * gap / tall, -1), 1) * .pi / 2, m = Swift.max(0.3, pow(cos(sy), 1.5))
                let fade = c.show * min(1, Swift.max(0, 1.7 - abs(d)) * 1.6) * (0.62 + 0.38 * Swift.max(0, 1 - abs(d)))
                for var v in c.letters(i, 0, 0, p) {
                    let a = (v.at.x - c.here.x) / round * .pi / 2
                    v.at = CGPoint(x: c.here.x + round * sin(a) * m, y: c.here.y + tall * sin(sy) * 0.82 + sin(sy) * (1 - cos(a)) * points * -0.9)
                    v.scale = 1.5 * cos(a) * m; v.alpha = fade; v.soft = true; v.blur = (Swift.max(0, abs(d) - 1) * 0.16 + c.go * 0.1) * p; v.at.y -= c.go * points * 0.8
                    words.append(v)
                }
                if look.style == .lensIcons, let name = Icon.of(c.texts[i]) {
                    let near = Swift.max(0, 1 - abs(d)), x = -(round * sin(full / 2 / round * .pi / 2) + points * 0.85)
                    words.append(c.icon(name, x * m, tall * sin(sy) * 0.82, points * (0.4 + 0.6 * near), id: i, alpha: fade * (0.3 + 0.5 * near)))
                }
            }

        case .icons:
            for g in c.groups(of: 4, early: 0.2) {
                let p = points * 1.12, step = p * 1.2
                for (row, i) in g.range.enumerated() where t >= c.words[i].start {
                    let q = c.fit(c.texts[i], p, wide * 0.6), k = c.into(i), full = c.w(c.texts[i], q), name = Icon.of(c.texts[i]), side = name == nil ? 0 : p * 1.15
                    let y = (Double(row) - Double(g.range.count - 1) / 2) * step + (1 - k) * p * 0.5 - (g.leave * 2 + c.go) * p * 0.9
                    var v = c.word(i, side / 2, y, q)
                    v.alpha = k * c.show * (1 - g.leave) * (1 - g.leave); v.blur = (1 - k + g.leave + c.go) * p * 0.1; v.soft = true
                    words.append(v)
                    if let name { var s = c.icon(name, -full / 2 - side * 0.12, y, p * 0.8, id: i, alpha: v.alpha); s.scale = 0.4 + 0.6 * c.into(i, 0.45); s.turn = (1 - k) * -0.5; words.append(s) }
                }
            }

        case .reels:
            let columns = min(3, c.texts.count), room = (wide * 0.86 - points * 2) / 3
            var p = points
            for s in c.texts { p = min(p, c.fit(s, points, room - points * 0.7)) }
            let tall = points * 1.75, gap = points * 0.14
            func now(_ col: Int) -> Int { c.last < col ? -1 : c.last - (c.last - col) % 3 }
            let w = (0..<columns).map { col -> Double in
                let i = now(col), new = c.w(c.texts[Swift.max(i, col)], p), old = i >= 3 ? c.w(c.texts[i - 3], p) : new
                return old + (new - old) * c.into(i, 0.25) * (i < 0 ? 0 : 1) + (i < 0 ? new - old : 0) + points * 0.6
            }
            let full = tall + w.reduce(0, +) + gap * Double(columns)
            var x = -full / 2
            let y = (1 - c.come) * points - c.go * points
            clip = CGRect(x: c.here.x - full / 2, y: c.here.y + y - tall / 2, width: full, height: tall)
            func reel(_ wide: Double) { panes.append(Pane(at: CGPoint(x: c.here.x + x + wide / 2, y: c.here.y + y), size: CGSize(width: wide, height: tall), corner: points * 0.24, color: SIMD4(0.04, 0.045, 0.07, Float(0.72 * c.show)))) }
            reel(tall)
            // The picture belongs to the latest word that has one.
            let with = c.texts.indices.filter { $0 <= c.last && Icon.of(c.texts[$0]) != nil }
            for i in with.suffix(2) {
                let k = c.into(i, 0.3), gone = i == with.last ? 0 : c.into(with.last!, 0.3)
                var s = c.icon(Icon.of(c.texts[i])!, x + tall / 2, y + (gone - (1 - k)) * tall, points * 0.8, id: i, alpha: c.show); s.clipped = true; words.append(s)
            }
            if with.count < 2 { var s = c.icon("sf:music.note", x + tall / 2, y + c.into(with.last ?? -1, 0.3) * tall, points * 0.8, id: 99, alpha: c.show); s.clipped = true; words.append(s) }
            x += tall + gap
            for col in 0..<columns {
                reel(w[col])
                let i = now(col)
                for j in [i - 3, i] where j >= 0 {
                    let k = c.into(i, 0.3), land = j == i ? (k - 1) * tall : k * tall
                    var v = c.word(j, x + w[col] / 2, y + land, p); v.alpha = c.show; v.clipped = true
                    words.append(v)
                }
                x += w[col] + gap
            }

        case .silk:
            let spots = Self.rows(c.texts, look, c.texts.map { _ in points * 1.1 }, max: wide * 0.85, leading: 1.25)
            for i in c.texts.indices {
                let k = Self.smooth((t - c.words[i].start + 0.12) / 0.55 * look.speed)
                var v = c.word(i, spots[i].0.x, spots[i].0.y, spots[i].1)
                v.blur = ((1 - k) + c.go) * points * 0.14; v.scale = 1 + 0.05 * (1 - k) + 0.05 * c.go; v.alpha = (0.2 + 0.8 * k) * c.show
                words.append(v)
            }

        case .typed, .typedIcons:
            let p = points * 0.72, font = "Code", pictures = look.style == .typedIcons, room = wide * 0.72, one = c.w("m", p, font)
            var parts: [(i: Int, text: String)] = []
            for i in c.texts.indices { parts.append((i, c.texts[i])); if pictures, let s = Icon.of(c.texts[i]) { parts.append((i, s)) } }
            let size = parts.map { $0.text.hasPrefix("sf:") ? p * 0.8 : c.fit($0.text, p, room, font) }
            let r = Self.leftRows(parts.indices.map { c.w(parts[$0].text, size[$0], parts[$0].text.hasPrefix("sf:") ? nil : font) }, gap: one, max: room, step: p * 1.4)
            let y = -c.go * p * 1.6
            var cursor = CGPoint(x: -r.width / 2, y: r.at[0].y), typed = 0.0
            for (j, part) in parts.enumerated() where t >= c.words[part.i].start {
                let i = part.i, start = c.words[i].start
                if part.text.hasPrefix("sf:") {
                    let k = c.into(i, 0.3, late: 0.08); words.append(c.icon(part.text, r.at[j].x, r.at[j].y + y, size[j] * (0.5 + 0.5 * k), id: i, alpha: k * c.show)); continue
                }
                let all = c.letters(i, r.at[j].x, r.at[j].y, size[j], font: font, typed: true), pace = min(0.055, (c.next(i) - start) * 0.75 / Double(all.count)) / look.speed
                for (n, var v) in all.enumerated() where t >= start + Double(n) * pace {
                    cursor = CGPoint(x: v.at.x - c.here.x + v.width / 2, y: r.at[j].y); typed = start + Double(n) * pace
                    v.at.y += y; v.alpha = c.show; words.append(v)
                }
            }
            let number = "\(c.n + 1)", side = -r.width / 2 - one * 1.6
            words.append(Placed(text: number, at: CGPoint(x: c.here.x + side - c.w(number, p * 0.7, font) / 2, y: c.here.y + r.at[0].y + y), points: p * 0.7, width: c.w(number, p * 0.7, font), alpha: 0.4 * c.show, id: 4000, ink: look.text, font: font))
            marks.append(Mark(from: CGPoint(x: c.here.x + side + one * 0.8, y: c.here.y - r.height / 2 + y), to: CGPoint(x: c.here.x + side + one * 0.8, y: c.here.y + r.height / 2 + y), size: c.unit, alpha: 0.25 * c.show, lit: 0, ink: look.text))
            if t - typed < 0.4 || (t * 1.7).truncatingRemainder(dividingBy: 1) < 0.55 {
                panes.append(Pane(at: CGPoint(x: c.here.x + cursor.x + one * 0.45, y: c.here.y + cursor.y + y), size: CGSize(width: one * 0.62, height: p * 1.08), corner: p * 0.05, color: SIMD4(look.highlight.x, look.highlight.y, look.highlight.z, Float(c.show))))
            }

        case .branches:
            let count = c.texts.count, step = min(points * 2.7, wide * 0.92 / Double(Swift.max(count, 2))), span = step * Double(count)
            func trunk(_ v: Double) -> CGPoint { CGPoint(x: c.here.x - span / 2 + v * step, y: c.here.y + sin(v * 1.1 + Double(c.n)) * points * 0.24 - c.go * points) }
            let grown = c.last < 0 ? 0.2 * c.come : Double(c.last) + 0.5 * c.into(c.last, 0.2) + (c.last + 1 < count ? 0.45 * Self.smooth((t - c.words[c.last].start) / Swift.max(c.next(c.last) - c.words[c.last].start, 0.05)) : 0.5)
            var v = 0.0
            while v < grown { let to = min(v + 0.125, grown); marks.append(Mark(from: trunk(v), to: trunk(to), size: points * (0.075 - 0.045 * v / Double(count)), alpha: c.show * 0.85, lit: 0.35)); v = to }
            for i in c.texts.indices where t >= c.words[i].start {
                let side: Double = i % 2 == 0 ? -1 : 1, root = trunk(Double(i) + 0.32), k = c.into(i, 0.3), reach = points * (0.95 + 0.35 * Self.chance(c.n, i))
                let tip = CGPoint(x: root.x + points * 0.3 * k, y: root.y + side * reach * k)
                marks.append(Mark(from: root, to: tip, size: points * 0.03, alpha: c.show * 0.8, lit: 0.45))
                for f in [0.4, 0.68] where k > f {
                    let q = CGPoint(x: root.x + points * 0.3 * f, y: root.y + side * reach * f), way: Double = f < 0.5 ? 1 : -1
                    marks.append(Mark(from: q, to: CGPoint(x: q.x + way * points * 0.24 * (k - f) * 1.6, y: q.y + side * points * 0.2 * (k - f) * 1.6), size: points * 0.022, alpha: c.show * 0.6, lit: 0.3))
                }
                marks.append(Mark(from: tip, to: nil, size: points * (0.06 + 0.06 * c.lit(i) * (1 + c.beat)) * k, alpha: c.show, lit: 0.4 + 0.6 * c.lit(i)))
                var w = c.word(i, 0, 0, c.fit(c.texts[i], points * 0.85, step * 1.9))
                w.at = CGPoint(x: min(Swift.max(tip.x, c.here.x - wide / 2 + w.width / 2), c.here.x + wide / 2 - w.width / 2), y: tip.y + side * points * 0.62)
                w.alpha = k * c.show; w.scale = 0.7 + 0.3 * k
                words.append(w)
            }

        case .web:
            let count = c.texts.count, spokes = Swift.max(8, count), rx = min(wide * 0.36, points * 4.4), ry = min(rx * 0.62, points * 2.9), shake = 1 + 0.03 * c.beat
            func at(_ i: Double, _ r: Double) -> CGPoint {
                let a = i / Double(spokes) * 2 * .pi - .pi / 2 + sin(t * 0.3) * 0.03
                return CGPoint(x: c.here.x + cos(a) * rx * r * shake, y: c.here.y + sin(a) * ry * r * shake + (1 - c.come) * points * 0.6 - c.go * points * 0.8)
            }
            for i in 0..<spokes {
                let k = i < count ? c.into(i, 0.35) : 0, base = 0.16 * c.show
                marks.append(Mark(from: at(Double(i), 0), to: at(Double(i), 1), size: 1.1 * c.unit, alpha: base, lit: 0.1))
                if k > 0 { marks.append(Mark(from: at(Double(i), 0), to: at(Double(i), k), size: 1.8 * c.unit, alpha: 0.75 * c.show, lit: 0.5 + 0.5 * c.lit(i))) }
                // Threads sag toward the middle, as real ones do.
                for ring in [0.26, 0.44, 0.62, 0.8, 0.96] {
                    let grown = i < count ? Swift.max(0.0001, k) : 0.0001
                    func thread(_ f: Double) -> CGPoint { at(Double(i) - 1 + f, ring * (1 - 0.13 * sin(f * .pi))) }
                    for s in 0..<4 {
                        let a = Double(s) / 4, b = a + 0.25
                        if a >= grown { break }
                        guard k > 0 else { break }
                        marks.append(Mark(from: thread(a), to: thread(min(b, grown)), size: 1.1 * c.unit, alpha: 0.6 * c.show, lit: 0.3 + 0.7 * c.lit(i)))
                    }
                }
                guard i < count, k > 0 else { continue }
                let a = Double(i) / Double(spokes) * 2 * .pi - .pi / 2, p = c.fit(c.texts[i], points * 0.68 * min(1, 11 / Double(count)), c.size.width * 0.47 - rx * 1.1)
                var w = c.word(i, 0, 0, p); let tip = at(Double(i), 1.1)
                w.at = CGPoint(x: tip.x + cos(a) * w.width / 2, y: tip.y + sin(a) * p * 0.45); w.alpha = min(1, k * 1.4) * c.show; w.scale = 0.8 + 0.2 * k + 0.05 * w.lit
                words.append(w)
                marks.append(Mark(from: at(Double(i), 1), to: nil, size: points * 0.05 * (1 + w.lit), alpha: k * c.show, lit: 1))
            }

        default: break
        }
    }

    // MARK: Lasting scenes

    static func scene(_ now: Int, _ lyrics: Lyrics, _ t: Double, _ look: LyricLook, _ size: CGSize, _ beat: Double, _ pointer: CGPoint?) -> Stage {
        var s = Stage()
        func cue(_ i: Int) -> Cue {
            Cue(i, lyrics, t, look, size, beat, come: phone ? spring(t - lyrics.enters(i), 19 * look.speed) : smooth((t - lyrics.enters(i)) / 0.4 * look.speed), go: phone ? spring(t - lyrics.leaves(i), 19 * look.speed) : smooth((t - lyrics.leaves(i)) / 0.4 * look.speed))
        }
        let phone = [.messages, .payments, .alerts, .map].contains(look.style)      // half way in a tenth of a second, then a long soft landing
        let c = cue(now), before = now > 0 ? cue(now - 1) : nil, seen = min(1, c.show + (before?.show ?? 0))
        guard seen > 0 else { return s }
        switch look.style {
        case .wall: s.wall(c, cue, lyrics.lines.count, seen)
        case .messages: s.messages(c, cue, seen)
        case .payments: s.payments(c, cue, seen)
        case .alerts: s.alerts(c, cue, seen)
        case .map: s.map(c, cue, seen)
        default: s.dots(c, before, seen, pointer)
        }
        return s
    }

    private mutating func wall(_ c: Cue, _ cue: (Int) -> Cue, _ count: Int, _ seen: Double) {
        let p = c.points * 0.95, first = Swift.max(0, c.n - 4), last = min(count - 1, c.n + 4)
        let lines = (first...last).map { i -> (Cue, [(CGPoint, Double, Double)], Double) in
            let q = i == c.n ? c : cue(i), r = Self.rows(q.texts, c.look, q.texts.map { _ in p }, max: c.wide * 0.8, leading: 1.12)
            return (q, r, ((r.last?.0.y ?? 0) - (r.first?.0.y ?? 0)) + p * 1.12)
        }
        var middle: [Double] = [], y = 0.0
        for l in lines { middle.append(y + l.2 / 2); y += l.2 + p * 0.28 }
        let k = c.n - first, focus = k > 0 ? middle[k - 1] + (middle[k] - middle[k - 1]) * c.come : middle[0]
        for (j, (q, spots, _)) in lines.enumerated() {
            for i in q.texts.indices {
                let y = middle[j] + spots[i].0.y - focus, fade = seen * Self.smooth(1.25 - abs(y) / (c.size.height * 0.36))
                guard fade > 0.01 else { continue }
                let sung = q.t >= q.words[i].start, fresh = sung && q.t < q.next(i) + 0.4
                if fresh {
                    for (n, var v) in q.letters(i, spots[i].0.x, y, spots[i].1).enumerated() {
                        let k = q.into(i, 0.2, late: Double(n) * min(0.035, 0.1 / Double(Swift.max(q.texts[i].parts.count, 1))))
                        v.scale = 1 + 0.3 * sin(k * .pi) + 0.04 * v.lit * c.beat; v.alpha = (0.2 + 0.8 * k) * fade; words.append(v)
                    }
                } else { var v = q.word(i, spots[i].0.x, y, spots[i].1); v.id = q.n * 1000 + i; v.whole = "\(q.n)"; v.alpha = (sung ? 0.85 : 0.2) * fade; words.append(v) }
            }
        }
    }

    /// A phone-like card, kept wholly on screen. Returns its middle and the size of one of its points.
    private mutating func card(_ c: Cue, _ w: Double, _ h: Double, _ seen: Double, fill: SIMD4<Float>? = SIMD4(0.045, 0.05, 0.065, 0.42), real: Bool = true, corner: Double = 40) -> (CGPoint, Double) {
        let q = min(c.unit * c.look.size / 56, c.size.height * 0.94 / h, c.size.width * 0.94 / w)
        let at = CGPoint(x: min(Swift.max(c.here.x, w * q / 2), c.size.width - w * q / 2), y: min(Swift.max(c.here.y, h * q / 2 + 6 * q), c.size.height - h * q / 2 - 6 * q))
        if var f = fill { f.w *= Float(seen); panes.append(Pane(at: at, size: CGSize(width: w * q, height: h * q), corner: corner * q, color: f, glass: seen, real: real)) }
        return (at, q)
    }
    private static let white = SIMD4<Float>(1, 1, 1, 1)
    private mutating func label(_ s: String, _ x: Double, _ y: Double, _ p: Double, _ c: Cue, id: Int, alpha: Double, font: String = "Plain", ink: SIMD4<Float> = Stage.white, side: Double = 0, clipped: Bool = false) {
        let icon = s.hasPrefix("sf:"), w = c.w(s, p, icon ? nil : font)
        words.append(Placed(text: s, at: CGPoint(x: x + side * w / 2, y: y), points: p, width: w, alpha: alpha, whole: "label", id: id, ink: ink, font: icon ? nil : font, flat: true, clipped: clipped))
    }
    /// Cut to fit, with an ellipsis.
    private static func short(_ s: String, _ c: Cue, _ p: Double, _ room: Double, _ font: String = "Plain") -> String {
        var t = s
        while t.count > 1, c.w(t, p, font) > room { t = String(t.dropLast(t.hasSuffix("…") ? 2 : 1)).trimmingCharacters(in: .whitespaces) + "…" }
        return t
    }
    /// A round glass button.
    private mutating func knob(_ icon: String, _ x: Double, _ y: Double, _ d: Double, _ c: Cue, id: Int, seen: Double, front: Bool = false) {
        panes.append(Pane(at: CGPoint(x: x, y: y), size: CGSize(width: d, height: d), corner: d / 2, color: front ? SIMD4(0.12, 0.13, 0.15, Float(0.78 * seen)) : SIMD4(1, 1, 1, Float(0.1 * seen)), glass: seen, front: front))
        label(icon, x, y, d * 0.42, c, id: id, alpha: seen * 0.95)
    }
    /// A line's words inside a card, brightening as they are sung.
    private mutating func write(_ q: Cue, left: Double, top: Double, _ p: Double, room: Double, alpha: Double, clipped: Bool) {
        let haste = 6.8 * q.come * (1 - q.come) * Swift.max(0, 1 - q.come)      // words smear a little while their card is moving fast
        let r = Self.text(q, p, room), p = r.p
        for i in q.texts.indices {
            var v = q.word(i, 0, 0, q.fit(q.texts[i], p, room, "Plain"), font: "Plain")
            v.at = CGPoint(x: left + r.block.at[i].x + r.block.width / 2, y: top + r.block.at[i].y + r.block.height / 2)
            v.id = q.n * 1000 + i; v.ink = Self.white; v.flat = true; v.clipped = clipped
            v.alpha = alpha; v.blur = haste * p * 0.075; v.under = 0.42; v.wipe = q.fill(i); words.append(v)
        }
    }
    /// Text that shrinks until it takes at most `rows` rows.
    private static func text(_ q: Cue, _ p: Double, _ room: Double, rows: Double = 99) -> (p: Double, block: (at: [CGPoint], width: Double, height: Double)) {
        var p = p
        while true {
            let block = leftRows(q.texts.map { min(q.w($0, p, "Plain"), room) }, gap: p * 0.27, max: room, step: p * 1.28)
            if block.height <= rows * p * 1.28 + 0.5 || p < 1 { return (p, block) }
            p *= 0.88
        }
    }

    private mutating func messages(_ c: Cue, _ cue: (Int) -> Cue, _ seen: Double) {
        let (m, q) = card(c, 400, 580, seen), top = m.y - 290 * q, bottom = m.y + 290 * q
        // Bars of glass float at the top and bottom, as on an iPhone.
        knob("sf:chevron.left", m.x - 166 * q, top + 38 * q, 42 * q, c, id: 4, seen: seen); knob("sf:video", m.x + 166 * q, top + 38 * q, 42 * q, c, id: 5, seen: seen)
        panes.append(Pane(at: CGPoint(x: m.x, y: top + 40 * q), size: CGSize(width: 50 * q, height: 50 * q), corner: 25 * q, color: SIMD4(0.56, 0.58, 0.66, Float(seen)), glass: seen * 0.7))
        label("sf:music.note", m.x, top + 40 * q, 23 * q, c, id: 1, alpha: seen)
        let name = Self.short(c.look.title.isEmpty ? "Your song" : c.look.title, c, 13 * q, 190 * q, "Strong"), wide = c.w(name, 13 * q, "Strong")
        panes.append(Pane(at: CGPoint(x: m.x, y: top + 77 * q), size: CGSize(width: wide + 26 * q, height: 25 * q), corner: 12.5 * q, color: SIMD4(1, 1, 1, Float(0.1 * seen)), glass: seen))
        label(name, m.x, top + 77 * q, 13 * q, c, id: 2, alpha: seen, font: "Strong")
        knob("sf:plus", m.x - 166 * q, bottom - 36 * q, 40 * q, c, id: 6, seen: seen)
        panes.append(Pane(at: CGPoint(x: m.x + 25 * q, y: bottom - 36 * q), size: CGSize(width: 324 * q, height: 40 * q), corner: 20 * q, color: SIMD4(1, 1, 1, Float(0.08 * seen)), glass: seen))
        label("Message", m.x - 120 * q, bottom - 36 * q, 17 * q, c, id: 3, alpha: seen * 0.4, side: 1); label("sf:mic", m.x + 166 * q, bottom - 36 * q, 17 * q, c, id: 7, alpha: seen * 0.55)
        clip = CGRect(x: m.x - 200 * q, y: top + 98 * q, width: 400 * q, height: 418 * q)
        var y = bottom - 68 * q, i = c.n
        while i >= 0, y > top + 90 * q {
            let l = i == c.n ? c : cue(i), p = 20 * q, room = 250 * q, r = Self.text(l, p, room), h = r.block.height + 18 * q, w = r.block.width + 30 * q
            if i == c.n { y += (1 - c.come) * (h + 9 * q) }
            let mine = i % 2 == 0, x = mine ? m.x + 182 * q - w / 2 : m.x - 182 * q + w / 2, a = i == c.n ? c.come * seen : seen
            let g = i == c.n ? 0.72 + 0.28 * c.come : 1, lean = (mine ? 1.0 : -1) * w * (1 - g) / 2
            panes.append(Pane(at: CGPoint(x: x + lean, y: y - h / 2 + h * (1 - g) / 2), size: CGSize(width: w * g, height: h * g), corner: min(19 * q, h * g / 2), color: mine ? SIMD4(0.04, 0.5, 1, Float(a)) : SIMD4(0.23, 0.235, 0.26, Float(a * 0.92)), clipped: true))
            write(l, left: x - r.block.width / 2, top: y - h / 2 - r.block.height / 2, p, room: room, alpha: a, clipped: true)
            y -= h + 9 * q; i -= 1
        }
    }

    private static func amount(_ i: Int) -> Int { 150 + Int(chance(i, 3) * 4800) }
    private static func money(_ cents: Int) -> String { String(format: "$%d.%02d", cents / 100, cents % 100) }

    private mutating func payments(_ c: Cue, _ cue: (Int) -> Cue, _ seen: Double) {
        let (m, q) = card(c, 420, 580, seen), top = m.y - 290 * q, left = m.x - 194 * q
        // The card on top carries the balance; every line that is sung pays in below it.
        panes.append(Pane(at: CGPoint(x: m.x, y: top + 86 * q), size: CGSize(width: 388 * q, height: 140 * q), corner: 26 * q, color: SIMD4(0.05, 0.42, 0.4, Float(0.92 * seen)), glass: seen))
        label("Balance", left + 20 * q, top + 42 * q, 15 * q, c, id: 1, alpha: seen * 0.8, side: 1); label("sf:music.note", m.x + 166 * q, top + 42 * q, 19 * q, c, id: 2, alpha: seen * 0.9)
        let total = (0...c.n).reduce(0) { $0 + Self.amount($1) }
        // The old total rolls away as the new one arrives.
        if c.come < 1 { label(Self.money(total - Self.amount(c.n)), left + 20 * q, top + 120 * q - c.come * 16 * q, 40 * q, c, id: 20_000 + c.n, alpha: seen * (1 - c.come), font: "Strong", side: 1) }
        label(Self.money(total), left + 20 * q, top + 120 * q + (1 - c.come) * 16 * q, 40 * q, c, id: 20_001 + c.n, alpha: seen * c.come, font: "Strong", side: 1)
        label("Latest", left + 6 * q, top + 182 * q, 19 * q, c, id: 3, alpha: seen, font: "Strong", side: 1)
        let list = CGRect(x: left, y: top + 202 * q, width: 388 * q, height: 362 * q), tall = 72 * q
        panes.append(Pane(at: CGPoint(x: list.midX, y: list.midY), size: list.size, corner: 26 * q, color: SIMD4(1, 1, 1, Float(0.07 * seen)), glass: seen * 0.6))
        clip = list; clipCorner = 26 * q
        for i in stride(from: c.n, through: Swift.max(0, c.n - 6), by: -1) {
            let l = i == c.n ? c : cue(i), y = list.minY + (Double(c.n - i) - (1 - c.come)) * tall + tall / 2, a = seen * (i == c.n ? c.come : 1), hue = Float(Self.chance(i, 8))
            guard y < list.maxY + tall else { break }
            if i < c.n { panes.append(Pane(at: CGPoint(x: m.x + 32 * q, y: y - tall / 2), size: CGSize(width: 324 * q, height: Swift.max(1, q)), color: SIMD4(1, 1, 1, Float(0.12 * a)), clipped: true)) }
            panes.append(Pane(at: CGPoint(x: left + 36 * q, y: y), size: CGSize(width: 42 * q, height: 42 * q), corner: 12 * q, color: SIMD4(0.2 + 0.7 * hue, 0.45, 0.95 - 0.6 * hue, Float(a)), clipped: true, glass: a * 0.6))
            label(l.texts.lazy.compactMap { Icon.of($0) }.first ?? "sf:music.note", left + 36 * q, y, 19 * q, c, id: 100 + i * 10, alpha: a, clipped: true)
            label("+" + Self.money(Self.amount(i)), m.x + 178 * q, y, 17 * q, c, id: 101 + i * 10, alpha: a, font: "Strong", ink: SIMD4(0.32, 0.87, 0.47, 1), side: -1, clipped: true)
            let r = Self.text(l, 18 * q, 214 * q, rows: 2)
            write(l, left: left + 70 * q, top: y - r.block.height / 2, r.p, room: 214 * q, alpha: a, clipped: true)
        }
    }

    private mutating func alerts(_ c: Cue, _ cue: (Int) -> Cue, _ seen: Double) {
        let (m, q) = card(c, 420, 500, seen, fill: nil), top = m.y - 250 * q, tall = 88 * q, frost = SIMD4<Float>(0.09, 0.1, 0.13, 0.34)
        // A small widget that keeps time.
        panes.append(Pane(at: CGPoint(x: m.x, y: top + 44 * q), size: CGSize(width: 400 * q, height: 72 * q), corner: 26 * q, color: SIMD4(frost.x, frost.y, frost.z, frost.w * Float(seen)), glass: seen, real: true))
        label("sf:waveform", m.x - 170 * q, top + 44 * q, 22 * q, c, id: 1, alpha: seen, ink: SIMD4(0.98, 0.62, 0.42, 1))
        label(Self.short(c.look.title.isEmpty ? "Now Playing" : c.look.title, c, 17 * q, 156 * q, "Strong"), m.x - 146 * q, top + 44 * q, 17 * q, c, id: 2, alpha: seen, font: "Strong", side: 1)
        for k in 0..<18 {
            let h = (6 + 34 * (0.25 + 0.75 * c.beat) * abs(sin(c.t * (2.2 + Self.chance(k, 2) * 2) + Double(k) * 1.3))) * q
            panes.append(Pane(at: CGPoint(x: m.x + (28 + Double(k) * 8.6) * q, y: top + 44 * q), size: CGSize(width: 4 * q, height: h), corner: 2 * q, color: SIMD4(0.98, 0.62, 0.42, Float(0.85 * seen))))
        }
        for i in Swift.max(0, c.n - 6)...c.n {               // oldest first, so newer ones lie on top
            let l = i == c.n ? c : cue(i), d = Double(c.n - i) - (1 - c.come), deep = Swift.max(0, d - 2.6), a = seen * min(1, Swift.max(0, 1 + d)) * Swift.max(0, 1 - deep / 2.4)
            guard a > 0.01 else { continue }
            let y = top + 92 * q + tall / 2 + (d < 0 ? d * 0.45 : min(d, 2.6)) * (tall + 8 * q) + deep * 15 * q, k = (d < 0 ? 1 + d * 0.26 : 1) - deep * 0.05, text = a * Swift.max(0, 1 - deep * 2.2)
            panes.append(Pane(at: CGPoint(x: m.x, y: y), size: CGSize(width: 400 * q * k, height: tall * k), corner: 26 * q, color: SIMD4(frost.x, frost.y, frost.z, frost.w * Float(a)), glass: a, real: true))
            if i == c.n, c.come < 0.999 {
                let w = c.come, wide = (1 + 0.045 * w)
                panes.append(Pane(at: CGPoint(x: m.x, y: y), size: CGSize(width: 400 * q * k * wide, height: tall * k + 18 * q * w), corner: 26 * q + 9 * q * w, glass: a * sin(w * .pi) * 0.9))
            }
            guard text > 0.01 else { continue }
            panes.append(Pane(at: CGPoint(x: m.x - 168 * q, y: y), size: CGSize(width: 40 * q, height: 40 * q), corner: 10 * q, color: SIMD4(0.98, 0.24, 0.36, Float(text)), glass: text * 0.7))
            label("sf:music.note", m.x - 168 * q, y, 20 * q, c, id: 100 + i * 10, alpha: text)
            label("Wams", m.x - 136 * q, y - 27 * q, 14.5 * q, c, id: 101 + i * 10, alpha: text, font: "Strong", side: 1)
            label(i == c.n ? "now" : "earlier", m.x + 182 * q, y - 27 * q, 13 * q, c, id: 102 + i * 10, alpha: text * 0.5, side: -1)
            let r = Self.text(l, 18 * q, 318 * q, rows: 2)
            write(l, left: m.x - 136 * q, top: y + 11 * q - r.block.height / 2, r.p, room: 318 * q, alpha: text, clipped: false)
        }
    }

    /// A city that doesn't exist: blocks, parks and water all come from made-up numbers.
    private mutating func map(_ c: Cue, _ cue: (Int) -> Cue, _ seen: Double) {
        let (m, q) = card(c, 620, 440, seen, fill: SIMD4(0.2, 0.21, 0.235, 1), real: false), top = m.y - 220 * q, g = 120 * q, a = seen
        func corner(_ i: Int) -> SIMD2<Int> { var y = 0; for k in 0..<Swift.max(i, 0) { y += Int(Self.chance(k, 12) * 3) - 1 }; return SIMD2(i, y) }
        let from = corner(c.n), to = SIMD2(c.n + 1, corner(c.n + 1).y), long = 1 + Double(abs(to.y - from.y))
        let done = c.last < 0 ? 0 : (Double(c.last) + c.into(c.last, 0.35)) / Double(c.texts.count)
        func along(_ f: Double) -> SIMD2<Double> {
            let d = f * long
            return d <= 1 ? SIMD2(Double(from.x) + d, Double(from.y)) : SIMD2(Double(to.x), Double(from.y) + (d - 1) * (to.y > from.y ? 1 : -1))
        }
        let me = along(done), mid = CGPoint(x: m.x, y: top + 184 * q)
        // The view follows a softened path, so it doesn't jerk at corners.
        let eye = (along(Swift.max(0, done - 0.12)) + me + along(min(1, done + 0.12))) / 3
        clip = CGRect(x: m.x - 310 * q, y: top, width: 620 * q, height: 440 * q); clipCorner = 40 * q
        func real(_ v: SIMD2<Double>) -> CGPoint { CGPoint(x: mid.x + (v.x - eye.x) * g, y: mid.y + (v.y - eye.y) * g) }
        let ax = Int(eye.x.rounded(.down)), ay = Int(eye.y.rounded(.down))
        for x in (ax - 3)...(ax + 3) { for y in (ay - 2)...(ay + 3) {
            let r = Self.chance(x + 500, y + 900), park = r > 0.84, sea = r < 0.09, p = real(SIMD2(Double(x) + 0.5, Double(y) + 0.5))
            let color: SIMD4<Float> = park ? SIMD4(0.13, 0.29, 0.2, 1) : sea ? SIMD4(0.1, 0.25, 0.4, 1) : SIMD4(0.12, 0.125, 0.145, 1)
            let whole = park || sea || Self.chance(x + 40, y + 70) > 0.6
            for s in whole ? [0] : [-1, 1] {
                let w = whole ? 102 * q : 47 * q
                panes.append(Pane(at: CGPoint(x: p.x + Double(s) * 27.5 * q, y: p.y), size: CGSize(width: w, height: 102 * q), corner: 7 * q, color: SIMD4(color.x, color.y, color.z, Float(a)), clipped: true))
            }
        } }
        let blue = SIMD4<Float>(0.12, 0.53, 1, 1), deep = SIMD4<Float>(0.03, 0.28, 0.66, 1)
        for (wide, ink) in [(11.0, deep), (7.5, blue)] {
        func trail(_ p: SIMD2<Double>, _ r: SIMD2<Double>) { marks.append(Mark(from: real(p), to: real(r), size: wide * q, alpha: a, lit: 1, ink: ink, clipped: true)) }
        for i in Swift.max(0, c.n - 4)..<c.n + 1 {
            let p = corner(i), r = corner(i + 1), bend = SIMD2(Double(p.x + 1), Double(p.y)), start = SIMD2(Double(p.x), Double(p.y))
            if i < c.n { trail(start, bend); if r.y != p.y { trail(bend, SIMD2(Double(r.x), Double(r.y))) } }
            else { let b = min(1, done * long); trail(start, SIMD2(start.x + b, start.y)); if done * long > 1 { trail(bend, me) } }
        }
        }
        for i in Swift.max(0, c.n - 4)..<c.n + 1 {
            // A pin where each line began.
            let p = corner(i), k = i == c.n ? c.come : 1, at = real(SIMD2(Double(p.x), Double(p.y)))
            guard clip!.insetBy(dx: -60 * q, dy: -60 * q).contains(at) else { continue }
            label("sf:mappin.circle.fill", at.x, at.y - 13 * q - (1 - k) * 26 * q, 25 * q, c, id: 100 + i * 10, alpha: a * k, ink: SIMD4(1, 0.42, 0.36, 1), clipped: true)
            label(cue(i).texts.prefix(2).joined(separator: " "), at.x, at.y + 14 * q, 13 * q, c, id: 101 + i * 10, alpha: a * k * 0.85, font: "Strong", clipped: true)
        }
        let p = real(me)
        marks.append(Mark(from: p, to: nil, size: 15 * q * (1 + 0.25 * c.beat), alpha: a * 0.3, lit: 1, ink: SIMD4(0.4, 0.68, 1, 1), clipped: true))
        marks.append(Mark(from: p, to: nil, size: 8.5 * q, alpha: a, lit: 1, ink: Self.white, clipped: true)); marks.append(Mark(from: p, to: nil, size: 6 * q, alpha: a, lit: 1, ink: SIMD4(0.25, 0.56, 1, 1), clipped: true))
        knob("sf:location.fill", m.x + 276 * q, top + 34 * q, 42 * q, c, id: 4, seen: a, front: true); knob("sf:binoculars.fill", m.x + 276 * q, top + 84 * q, 42 * q, c, id: 5, seen: a, front: true)
        // Directions sit on glass over the map, its corners following the screen's.
        let sheet = top + 384 * q
        panes.append(Pane(at: CGPoint(x: m.x, y: sheet), size: CGSize(width: 596 * q, height: 88 * q), corner: 28 * q, color: SIMD4(0.1, 0.105, 0.125, Float(0.86 * a)), glass: a, front: true))
        panes.append(Pane(at: CGPoint(x: m.x - 256 * q, y: sheet), size: CGSize(width: 52 * q, height: 52 * q), corner: 26 * q, color: SIMD4(blue.x, blue.y, blue.z, Float(a)), glass: a * 0.7, front: true))
        label(to.y == from.y ? "sf:arrow.up" : to.y > from.y ? "sf:arrow.turn.up.right" : "sf:arrow.turn.up.left", m.x - 256 * q, sheet, 24 * q, c, id: 3, alpha: a * c.come)
        for l in [c.n > 0 ? cue(c.n - 1) : nil, c].compactMap({ $0 }) {
            let k = l.n == c.n ? c.come * seen : l.show; guard k > 0.01 else { continue }
            let r = Self.text(l, 26 * q, 480 * q, rows: 2)
            write(l, left: m.x - 212 * q, top: sheet - r.block.height / 2 + (l.n == c.n ? (1 - c.come) * 22 : -l.go * 22) * q, r.p, room: 480 * q, alpha: k, clipped: false)
        }
    }

    /// Steady made-up numbers for every dot, worked out once.
    private static let count = 1700
    private static let seeds: [SIMD4<Double>] = (0..<count).map { SIMD4(chance($0, 1), chance($0, 2), chance($0, 3), chance($0, 4)) }
    /// Shuffles the dots, so the ones that leave to form words are missed evenly.
    private static func mixed(_ j: Int) -> Int { j * 1009 % count }
    /// The record: evenly dotted grooves around a filled label. Each is a radius and an angle.
    private static let grooves: [(r: Double, a: Double, label: Bool)] = {
        let label = 230, rings = (0..<15).map { 0.36 + 0.64 * Double($0) / 14 }, all = rings.reduce(0, +)
        var out = (0..<label).map { i -> (Double, Double, Bool) in (0.06 + 0.2 * (Double(i) / Double(label)).squareRoot(), Double(i) * 2.39996, true) }
        for (k, r) in rings.enumerated() {
            let n = k == rings.count - 1 ? count - out.count : Int(Double(count - label) * r / all)
            for i in 0..<n { out.append((r, Double(i) / Double(n) * 2 * .pi, false)) }
        }
        return out
    }()

    private mutating func dots(_ c: Cue, _ before: Cue?, _ seen: Double, _ pointer: CGPoint?) {
        let points = c.points, big = min(points * 4.6, c.size.height * 0.4), rose = c.look.style == .rose, t = c.t, middle = CGPoint(x: c.here.x, y: min(Swift.max(c.here.y, big), c.size.height - big))
        /// Where the letters want their dots: one place per dot, and how firmly it is held.
        func targets(_ q: Cue) -> (at: [CGPoint], hold: [Double], box: CGRect) {
            let spots = Self.rows(q.texts, c.look, q.texts.map { _ in points * 1.05 }, max: Swift.min(c.wide * 0.8, Swift.max(big * 2.1, points * 6)), leading: 1.12), each = Swift.min(110, 880 / Swift.max(q.texts.count, 1))
            var at: [CGPoint] = [], hold: [Double] = [], box = CGRect.null
            for i in q.texts.indices {
                let w = CGPoint(x: middle.x + spots[i].0.x, y: middle.y + spots[i].0.y), k = Self.out((t - q.words[i].start + 0.14) / 0.3 * c.look.speed)
                box = box.union(CGRect(x: w.x - spots[i].2 / 2, y: w.y - spots[i].1 / 2, width: spots[i].2, height: spots[i].1))
                for p in Self.outline(q.texts[i], c.look, count: each) { at.append(CGPoint(x: w.x + p.x * spots[i].1, y: w.y + p.y * spots[i].1)); hold.append(k) }
                var v = q.word(i, 0, 0, spots[i].1); v.at = w; v.id = q.n * 1000 + i
                v.alpha = Self.smooth((k - 0.7) / 0.3) * q.show * 0.92
                if q.go < 0.9 { words.append(v) }
            }
            return (at, hold, box)
        }
        let old = before.flatMap { $0.go < 1 ? targets($0) : nil }, new = targets(c), leaving = before?.go ?? 1
        let turn = t * 0.55 * c.look.speed, sway = sin(t * 0.8 * c.look.speed) * 0.07 + c.beat * 0.01, near = points * 2.1
        let petal = Self.mix(c.look.highlight, Self.white, 0.25), stem = c.look.second
        for (j, s) in Self.seeds.enumerated() {
            var x = 0.0, y = 0.0, bright = 0.5, ink = c.look.text, dot = 0.0145 + 0.008 * s.w
            let at = Self.mixed(j)
            if rose {
                if at < 1230 {
                    // Petals: rings of rounded lobes, each ring turned a little against the last.
                    // Most dots trace the petals' edges; the rest shade just inside them.
                    let ring = Double(at % 8), a = (Double(at / 8) + 0.5) / 153.75 * 2 * .pi, lobes = ring < 3 ? 3.0 : 5.0, edge = 0.05 + ring * 0.06
                    let bulge = abs(sin(a * lobes / 2 + ring * 1.9)), inner = s.y > 0.72
                    let r = edge * (0.86 + 0.34 * bulge.squareRoot()) * (inner ? 0.86 + 0.1 * s.x : 1) * (1 + 0.04 * c.beat)
                    x = cos(a + ring * 0.6) * r * 1.02; y = sin(a + ring * 0.6) * r * 0.9 - 0.46; bright = inner ? 0.35 : 0.5 + 0.5 * bulge; ink = petal
                } else if at < 1380 {
                    let f = s.x; x = 0.05 * sin(f * 3) + (s.y - 0.5) * 0.022; y = -0.02 + f * 1.0; bright = 0.6; ink = stem
                } else {
                    let left = at % 2 == 0, f = s.x, w = sin(f * .pi) * 0.125 * (s.y * 2 - 1), vein = abs(s.y - 0.5) < 0.06
                    let lx = 0.03 + f * 0.42, ly = (left ? 0.5 : 0.36) - f * 0.2 + w; x = (left ? -1 : 1) * lx; y = ly; bright = vein ? 1 : 0.55; ink = stem
                }
                let lean = sway * (1 - y); (x, y) = (x * cos(lean) - (y - 1) * sin(lean), x * sin(lean) + (y - 1) * cos(lean) + 1)
            } else {
                let g = Self.grooves[at], label = g.label, r = g.r, a = g.a + turn
                x = cos(a) * r; y = sin(a) * r
                let shine = cos((a.truncatingRemainder(dividingBy: 2 * .pi)) * 1 - 0.7); bright = label ? 0.9 : 0.3 + 0.7 * pow(shine, 6)
                ink = label ? c.look.highlight : Self.mix(c.look.text, c.look.second, 0.35)
                if label { dot *= 1.25 }
            }
            var p = CGPoint(x: middle.x + x * big, y: middle.y + y * big), held = 0.0
            // Dots under the words step back so the words can be read.
            let box = new.box.insetBy(dx: -points * 0.1, dy: -points * 0.05)
            if let o = old, j < o.at.count { let k = o.hold[j] * (1 - leaving); p = CGPoint(x: p.x + (o.at[j].x - p.x) * k, y: p.y + (o.at[j].y - p.y) * k); held = k }
            if j < new.at.count { let k = new.hold[j]; p = CGPoint(x: p.x + (new.at[j].x - p.x) * k, y: p.y + (new.at[j].y - p.y) * k); held = Swift.max(held * (1 - k), k * (1 - c.go)) }
            if held < 0.5, box.contains(p) { bright *= 1 - 0.75 * c.come }
            if let m = pointer {
                let dx = p.x - m.x, dy = p.y - m.y, d = Swift.max(hypot(dx, dy), 0.5)
                if d < near { let push = (near - d) * (1 - d / near * 0.35); p.x += dx / d * push; p.y += dy / d * push }
            }
            marks.append(Mark(from: p, to: nil, size: points * dot * 1.5, alpha: seen * (bright + (1 - bright) * held), lit: 1, ink: Self.mix(ink, c.look.highlight, held * 0.8), plain: true))
        }
    }
}
