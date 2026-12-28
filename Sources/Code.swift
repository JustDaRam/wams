import SwiftUI

/// Made-up program text for the code scenes, all of it written for Wams. It draws on few different words, since each is kept as a picture.
enum Code {
    static let lines = """
    import Shore
    import Light

    /// The sea, as the song hears it.
    struct Tide {
        var height = 0.0
        let moon: Moon
        let shore: Shore

        func pull(at time: Double) -> Double {
            let phase = moon.phase(time)
            return sin(phase) * 0.62
        }

        mutating func rise(by step: Double) {
            height += step * 0.016
            if height > 1 { height = 0 }
        }
    }

    // light the harbor on every beat
    final class Harbor {
        private var lamps: [Lamp] = []
        var tide = Tide(moon: .full, shore: .bay)

        func light(_ beat: Beat) async {
            let warm = beat.level > 0.4
            for lamp in lamps where lamp.isOn {
                lamp.color = warm ? .amber : .teal
                await lamp.glow(0.8, over: 120)
            }
            tide.rise(by: beat.level)
        }

        func wave(at time: Double) -> Wave? {
            guard let last = shore.waves.last else {
                return nil
            }
            return last.moved(by: tide.pull(at: time))
        }
    }

    enum Moon: Double {
        case new = 0, half = 0.5, full = 1

        func phase(_ time: Double) -> Double {
            return time / 120 * rawValue
        }
    }

    // sing until the last wave is in
    while song.isPlaying {
        let word = await song.next()
        screen.draw(word, at: .center)
        if word.isLast { shore.waves.clear() }
        await harbor.light(song.beat)
    }

    """.components(separatedBy: "\n")
    static let words: Set<String> = ["import", "struct", "class", "enum", "case", "var", "let", "func", "return", "for", "in", "where", "if", "guard", "else", "while", "await", "async", "private", "final", "mutating", "nil"]
    static let plain = SIMD4<Float>(0.85, 0.87, 0.92, 1), key = SIMD4<Float>(1, 0.5, 0.68, 1), call = SIMD4<Float>(0.47, 0.77, 1, 1), number = SIMD4<Float>(0.76, 0.62, 1, 1)
    static let quote = SIMD4<Float>(1, 0.85, 0.55, 1), note = SIMD4<Float>(0.55, 0.58, 0.66, 1), green = SIMD4<Float>(0.55, 1, 0.66, 1), kind = SIMD4<Float>(0.5, 0.9, 0.84, 1), sign = SIMD4<Float>(0.66, 0.69, 0.78, 1)

    /// A row cut into words once, each with its column and color.
    struct Piece { var text: String, col: Int, count: Int, ink: SIMD4<Float> }
    static func cut(_ line: String) -> [Piece] {
        var col = 0, out: [Piece] = []
        for part in line.split(separator: " ", omittingEmptySubsequences: false) {
            if !part.isEmpty { out.append(Piece(text: String(part), col: col, count: part.count, ink: plain)) }
            col += part.count + 1
        }
        return out
    }
    /// The same for a row of program: names, signs and numbers apart, each colored for what it is.
    static func parse(_ line: String) -> [Piece] {
        if let slash = line.range(of: "//") {
            let before = line.distance(from: line.startIndex, to: slash.lowerBound)
            return parse(String(line[..<slash.lowerBound])) + cut(String(line[slash.lowerBound...])).map { Piece(text: $0.text, col: $0.col + before, count: $0.count, ink: note) }
        }
        let all = Array(line); var out: [Piece] = [], i = 0
        func name(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
        while i < all.count {
            guard all[i] != " " else { i += 1; continue }
            let from = i, figure = all[i].isNumber, word = name(all[i])
            while i < all.count, all[i] != " ", name(all[i]) == word || (figure && all[i] == ".") { i += 1 }
            let text = String(all[from..<i])
            let ink = !word ? sign : figure ? number : words.contains(text) ? key : all[from].isUppercase ? kind : i < all.count && all[i] == "(" ? call : from > 0 && all[from - 1] == "." ? quote : plain
            out.append(Piece(text: text, col: from, count: i - from, ink: ink))
        }
        return out
    }
    static let rows = lines.map(parse)
    /// How many steps each row is set in. An empty row takes after the rows around it, so the guides run on.
    static let depth: [Int] = {
        let own = rows.map { $0.first.map { $0.col / 4 } }
        return own.indices.map { i in own[i] ?? min(own[..<i].last { $0 != nil }.flatMap { $0 } ?? 0, own[i...].first { $0 != nil }.flatMap { $0 } ?? 0) }
    }()
    static func place(_ n: Int, _ i: Int) -> Int { ((n * 7 + 9 + i) % rows.count + rows.count) % rows.count }
    static func number(_ row: Int) -> String { String(101 + row) }

    /// Complaints for the list of warnings, and where each is.
    static let notes = ["Wave never reaches the shore", "Moon may be full tonight", "Lamp was left on in Harbor", "Tide rises faster than expected", "Unused silence, consider singing", "Beat arrives before it is awaited", "Two stars share one name", "Night ends without a chorus"]
    static let places = ["Shore.swift:42", "Moon.swift:7", "Harbor.swift:118", "Tide.swift:62"]
    /// What the terminal said before the song.
    static let log = ["open shore.map", "read 120 waves", "tune lamps", "find the moon", "wait for the beat"]
    static let meters = ["tide", "lamps", "waves", "beat"]
    static let prompt = "$ tide play --line"

    /// The words of the rows seen around line `n`, to be drawn ahead of time.
    static func near(_ n: Int) -> [String] {
        switch n % 7 {
        case 4: return []
        case 5: return log.flatMap { cut($0).map(\.text) } + cut(prompt).map(\.text) + meters + ["ok"]
        default: return (-11...11).flatMap { i in let row = place(n, i); return rows[row].map(\.text) } + (0...9).map(String.init)
        }
    }
    /// Everything readable there can be behind the lyrics.
    static let tokens = Set(rows.flatMap { $0.map(\.text) } + rows.indices.map(number) + notes + places + (log + [prompt]).flatMap { cut($0).map(\.text) } + meters + ["ok"])
}

/// What fills the screen behind the words while the Mac is locked, or the lyrics window in the Code style:
/// the album cover, or a dark page tinted by it. Core Animation moves it, so it costs next to nothing.
final class Backdrop {
    enum Kind { case none, cover, page }
    let root = CALayer()
    /// The clock and the hint, in front of the scene, so nothing in it can hide them.
    let face = CALayer()
    private let photo = CALayer(), shade = CAGradientLayer(), page = CAGradientLayer(), day = CATextLayer(), clock = CATextLayer(), hint = CATextLayer()
    private var kind = Kind.none, size = CGSize.zero, art: CGImage?, tone = SIMD4<Float>(), minute = ""

    init() {
        root.zPosition = 1; root.masksToBounds = true; root.opacity = 0; root.backgroundColor = CGColor(gray: 0.03, alpha: 1)
        photo.contentsGravity = .resizeAspectFill; photo.minificationFilter = .trilinear
        shade.colors = [0.42, 0.3, 0.55].map { CGColor(gray: 0, alpha: $0) }; shade.locations = [0, 0.45, 1]
        shade.startPoint = CGPoint(x: 0.5, y: 1); shade.endPoint = CGPoint(x: 0.5, y: 0)
        page.type = .radial; page.startPoint = CGPoint(x: 0.5, y: 0.5); page.endPoint = CGPoint(x: 1.15, y: 1.2)
        for l in [photo, shade, page] as [CALayer] { root.addSublayer(l) }
        face.zPosition = 20; face.opacity = 0; for l in [day, clock, hint] { face.addSublayer(l) }
        for l in [photo, shade, page] as [CALayer] { l.isHidden = true }
        hint.string = "Click or press a key to sign in"; hint.opacity = 0
        for l in [day, clock, hint] { l.alignmentMode = .center; l.foregroundColor = CGColor(gray: 1, alpha: 0.92); l.shadowOpacity = 0.35; l.shadowRadius = 8; l.shadowOffset = .zero }
    }

    func show(_ want: Kind?, _ opacity: Double, size s: CGSize, scale: Double, art a: Cover.Art?, still: Bool, time: Date?, hinting: Double = 0, mood: SIMD4<Float>? = nil) {
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        if root.opacity != Float(opacity) { root.opacity = Float(opacity); face.opacity = Float(opacity) }
        guard opacity > 0 else { return }
        if s != size {
            size = s; let all = CGRect(origin: .zero, size: s); root.frame = all; face.frame = all
            for l in [photo, shade, page] as [CALayer] { l.bounds = all; l.position = CGPoint(x: all.midX, y: all.midY) }
            let u = s.height / 900
            day.fontSize = 24 * u; day.font = NSFont.systemFont(ofSize: 24 * u, weight: .semibold); day.frame = CGRect(x: 0, y: s.height - 104 * u, width: s.width, height: 32 * u)
            clock.fontSize = 104 * u; clock.font = NSFont.systemFont(ofSize: 104 * u, weight: .semibold); clock.frame = CGRect(x: 0, y: s.height - 230 * u, width: s.width, height: 128 * u)
            hint.fontSize = 17 * u; hint.font = NSFont.systemFont(ofSize: 17 * u, weight: .medium); hint.frame = CGRect(x: 0, y: 46 * u, width: s.width, height: 26 * u); hint.contentsScale = scale
            day.contentsScale = scale; clock.contentsScale = scale
        }
        let k = want ?? kind                     // while fading out, keep what was there
        // With nothing of its own to show, only the clock is drawn and the wallpaper behind stays in view.
        let base = CGColor(gray: 0.03, alpha: k == .none ? 0 : 1); if root.backgroundColor != base { root.backgroundColor = base }
        if k != kind { kind = k; photo.isHidden = k != .cover; shade.isHidden = k != .cover; page.isHidden = k != .page }
        if a?.image !== art {
            if art != nil, !still { let f = CATransition(); f.type = .fade; f.duration = 0.7; photo.add(f, forKey: "change") }
            art = a?.image; photo.contents = art
        }
        let t = mood ?? a?.tone ?? SIMD4(0.75, 0.78, 0.9, 1)
        if t != tone {
            tone = t
            let flat = Stage.paper(mood), pen = CGColor(gray: flat.map { $0.y > 0.5 } ?? false ? 0.08 : 1, alpha: 0.92)
            for l in [day, clock, hint] { l.foregroundColor = pen; l.shadowOpacity = flat == nil ? 0.35 : 0 }
            func c(_ k: Float, _ base: Float) -> CGColor { CGColor(srgbRed: CGFloat(base + t.x * k), green: CGFloat(base + t.y * k), blue: CGFloat(base + 0.01 + t.z * k), alpha: 1) }
            let to = flat.map { p in Array(repeating: CGColor(srgbRed: CGFloat(p.x), green: CGFloat(p.y), blue: CGFloat(p.z), alpha: 1), count: 3) } ?? (mood == nil ? [c(0.16, 0.07), c(0.1, 0.05), c(0.03, 0.025)] : [c(0.34, 0.05), c(0.22, 0.035), c(0.07, 0.02)])
            if flat != nil { page.removeAnimation(forKey: "mood") } else if page.colors != nil, opacity > 0.5 { let a = CABasicAnimation(keyPath: "colors"); a.fromValue = page.presentation()?.colors ?? page.colors; a.toValue = to; a.duration = 0.3; page.add(a, forKey: "mood") }
            page.colors = to; page.locations = [0, 0.55, 1]
        }
        if still { photo.removeAllAnimations() } else if kind == .cover, photo.animation(forKey: "drift") == nil {
            let a = CABasicAnimation(keyPath: "transform.scale")
            a.fromValue = 1.0; a.toValue = 1.07; a.duration = 24; a.autoreverses = true; a.repeatCount = .infinity; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            photo.add(a, forKey: "drift")
        }
        if hint.opacity != Float(hinting) { hint.opacity = Float(hinting) }
        day.isHidden = time == nil; clock.isHidden = time == nil
        if let time {
            let now = Self.hour.string(from: time).trimmingCharacters(in: .whitespaces)
            if now != minute { minute = now; clock.string = now; day.string = Self.date.string(from: time) }
        }
    }
    private static let hour: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("jmm"); f.dateFormat = f.dateFormat.replacingOccurrences(of: "a", with: ""); return f }()
    private static let date: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEEEdMMMM"); return f }()

    /// Seconds since someone set out to sign in, with a click or a key, and since they last touched anything at all.
    /// Only the first clears the picture: a nudged mouse, or a Bluetooth one reporting in, must not.
    static func untouched() -> (signing: Double, moving: Double) {
        func since(_ k: CGEventType) -> Double { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: k) }
        let signing = min(since(.keyDown), since(.leftMouseDown), since(.rightMouseDown))
        return (signing, min(signing, since(.mouseMoved), since(.scrollWheel)))
    }
    /// The picture comes up as soon as the Mac locks, and stays until someone clicks or presses a key to sign in, so the password field
    /// is never covered. It returns once they have stopped for a while. The first second doesn't count: that is still the hand that locked it.
    static func veil(_ v: Double, untouched: Double, locked: Double, wanted: Bool, dt: Double) -> Double {
        wanted && (untouched > locked - 1 || untouched > 8) ? min(1, v + dt / 0.5) : max(0, v - dt / 0.2)
    }
}
private extension SIMD4<Float> { init(_ c: SIMD4<Float>, _ a: Double) { self.init(c.x, c.y, c.z, Float(a)) } }
