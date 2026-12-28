import Foundation

/// The writing systems of India that need more care than plain letters: they stack, join and reorder.
enum Script: String, CaseIterable {
    case hindi = "Hindi", tamil = "Tamil", telugu = "Telugu", kannada = "Kannada", malayalam = "Malayalam", punjabi = "Punjabi", bengali = "Bengali", gujarati = "Gujarati"

    private var block: ClosedRange<UInt32> {
        switch self {
        case .hindi: return 0x900...0x97F
        case .bengali: return 0x980...0x9FF
        case .punjabi: return 0xA00...0xA7F
        case .gujarati: return 0xA80...0xAFF
        case .tamil: return 0xB80...0xBFF
        case .telugu: return 0xC00...0xC7F
        case .kannada: return 0xC80...0xCFF
        case .malayalam: return 0xD00...0xD7F
        }
    }
    static func of(_ u: Unicode.Scalar) -> Script? {
        guard (0x900...0xD7F).contains(u.value), u.value != 0x964, u.value != 0x965 else { return nil }
        return allCases.first { $0.block.contains(u.value) }
    }
    /// The one most of `text` is written in, if it is one of these at all. A few English words between don't matter.
    static func of(_ text: String) -> Script? {
        if text.utf8.count == text.unicodeScalars.count { return nil }          // plain English letters
        var many: [Script: Int] = [:], plain = 0
        for u in text.unicodeScalars { if let s = of(u) { many[s, default: 0] += 1 } else if u.properties.isAlphabetic { plain += 1 } }
        guard let top = many.max(by: { $0.value < $1.value }), top.value * 2 > plain else { return nil }
        return top.key
    }
    /// Letters that hang from one unbroken line.
    var strung: Bool { self == .hindi || self == .bengali || self == .punjabi }
    /// These stand taller than English letters, with signs above and below, so they are set a little smaller to keep to their row.
    var scale: Double {
        switch self {
        case .telugu, .kannada: return 0.84
        case .malayalam: return 0.88
        case .tamil: return 0.9
        default: return 0.92
        }
    }

    // MARK: What a song may be shown in

    static let original = "Original", english = "English letters"
    static let choices = [original] + allCases.map(\.rawValue) + [english]
}

private var cuts: [String: [String]] = [:]
private let cutting = NSLock()                  // lyrics are timed in the background while others are being drawn

extension String {
    private static func virama(_ u: Unicode.Scalar) -> Bool { [0x94D, 0x9CD, 0xA4D, 0xACD, 0xBCD, 0xC4D, 0xCCD, 0xD4D].contains(u.value) }

    /// The word cut into letters as a reader sees them. Letters that melt into one shape stay together.
    var letters: [String] {
        if utf8.count == unicodeScalars.count { return map(String.init) }
        if let l = cutting.withLock({ cuts[self] }) { return l }
        var out: [String] = []
        for c in self {
            let c = String(c)
            if let before = out.last, let end = before.unicodeScalars.last(where: { $0.value != 0x200D }), Self.virama(end), let next = c.unicodeScalars.first, let s = Script.of(next), Script.of(end) == s, next.properties.generalCategory == .otherLetter,
               // Tamil keeps its letters apart, but for two pairs.
               s != .tamil || before == "க்" && next.value == 0xBB7 || (before == "ஸ்" || before == "ஶ்") && c.hasPrefix("ரீ") { out[out.count - 1] += c } else { out.append(c) }
        }
        if unicodeScalars.contains(where: { (0x600...0x6FF).contains($0.value) }) { out = [self] }         // Arabic and Urdu change shape when cut
        cutting.withLock { if cuts.count > 4000 { cuts.removeAll() }; cuts[self] = out }
        return out
    }
    /// The parts that may move on their own. Hindi, Bengali and Punjabi words hang from one line, so they move whole.
    var parts: [String] { Script.of(self)?.strung == true ? [self] : letters }

    /// About how long it takes to sing, counted in English letters. One letter of these scripts is a whole syllable.
    var weight: Double {
        if utf8.count == unicodeScalars.count { return Double(count) }
        return letters.reduce(0) { sum, l in
            guard let u = l.unicodeScalars.first else { return sum }
            if let s = Script.of(u) {
                guard u.properties.isAlphabetic else { return sum + 1 }
                // A letter with its vowel taken away only closes the syllable before it.
                if let end = l.unicodeScalars.last, Self.virama(end) { return sum + 0.8 }
                return sum + (s == .hindi && l == letters.last && l.unicodeScalars.count == 1 && letters.count > 1 ? 1.2 : 2.4)      // Hindi drops the last short "a"
            }
            switch u.value {
            case 0x3040...0x30FF, 0x4E00...0x9FFF, 0xAC00...0xD7A3: return sum + 2.4        // Japanese, Chinese, Korean
            default: return sum + 1
            }
        }
    }
}
