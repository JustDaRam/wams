import Foundation

struct Word: Equatable { var text = "", start = 0.0 }
struct Line: Equatable { var words: [Word] = [], start = 0.0, end = 0.0 }

/// A song's words and when each is sung, in seconds from the start.
struct Lyrics: Equatable {
    let lines: [Line]
    let starts: [Double]                         // every word's start, in order
    let exact: Bool                              // false when only the lines were timed and the words are spread between

    init?(lines all: [Line], exact: Bool = true) {
        self.exact = exact
        lines = all.filter { !$0.words.isEmpty }.sorted { $0.start < $1.start }
        starts = lines.flatMap { $0.words.map(\.start) }.sorted()
        if starts.isEmpty { return nil }
    }

    /// How many words have begun by `t`.
    func begun(at t: Double) -> Int {
        var lo = 0, hi = starts.count
        while lo < hi { let mid = (lo + hi) / 2; if starts[mid] <= t { lo = mid + 1 } else { hi = mid } }
        return lo
    }

    /// Whether someone is singing at `t`, counting short breaths between lines.
    func sung(at t: Double) -> Bool {
        let n = begun(at: t)
        if n > 0, t - starts[n - 1] < 1 { return true }
        if n < starts.count, starts[n] - t < 0.3 { return true }
        return lines.last { $0.start <= t }.map { t < $0.end } ?? false
    }

    /// When line `i` takes the stage: a moment before its first word, once the line before has had its last.
    func enters(_ i: Int) -> Double {
        let start = min(lines[i].start, lines[i].words[0].start), early = start - 0.35
        guard i > 0 else { return early }
        return max(early, min(start, lines[i - 1].words.last!.start + 0.25))
    }
    /// When line `i` leaves: as the next one enters, or after a rest.
    func leaves(_ i: Int) -> Double {
        let rest = max(lines[i].end, lines[i].words.last!.start + 0.6) + 1
        return i + 1 < lines.count ? min(rest, enters(i + 1)) : rest
    }
    /// The line on stage at `t`, or the last one that was.
    func line(at t: Double) -> Int? {
        var lo = 0, hi = lines.count
        while lo < hi { let m = (lo + hi) / 2; if enters(m) <= t { lo = m + 1 } else { hi = m } }
        return lo > 0 ? lo - 1 : nil
    }

    /// Reads "[01:02.34] words" lyrics. The words share their line's time by length.
    static func readLines(_ text: String) -> Lyrics? {
        var found: [(Double, String)] = []
        for raw in text.components(separatedBy: .newlines) {
            guard raw.hasPrefix("["), let close = raw.firstIndex(of: "]") else { continue }
            let stamp = raw[raw.index(after: raw.startIndex)..<close].split(separator: ":")
            guard stamp.count == 2, let m = Double(stamp[0]), let s = Double(stamp[1]) else { continue }
            found.append((m * 60 + s, raw[raw.index(after: close)...].trimmingCharacters(in: .whitespaces)))
        }
        found.sort { $0.0 < $1.0 }
        var lines: [Line] = []
        for (i, (start, text)) in found.enumerated() where !text.isEmpty {
            let words = text.split(separator: " ").map(String.init), sizes = words.map { $0.weight + 1.5 }
            let total = sizes.reduce(0, +), room = i + 1 < found.count ? found[i + 1].0 - start : 5
            let long = min(room * 0.92, max(total * 0.11, 0.8))
            var t = start, line = Line(start: start, end: start + long)
            for (w, size) in zip(words, sizes) { line.words.append(Word(text: w, start: t)); t += long * size / total }
            lines.append(line)
        }
        return Lyrics(lines: lines, exact: false)
    }

    /// Reads LRCLIB's lyrics format. Only songs with a time for every word are kept.
    static func read(_ file: String) -> Lyrics? {
        var lines: [Line] = [], inLines = false, inWords = false, joins = false
        for raw in file.components(separatedBy: .newlines) {
            let body = raw.drop { $0 == " " }, indent = raw.count - body.count
            guard !body.isEmpty else { continue }
            if indent == 0, !body.hasPrefix("- ") { inLines = body.hasPrefix("lines:"); inWords = false; continue }
            guard inLines else { continue }
            let item = body.hasPrefix("- "), field = item ? body.dropFirst(2) : body
            guard let colon = field.firstIndex(of: ":") else { continue }
            let key = field[..<colon], value = field[field.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if item, indent == 0 { lines.append(Line()); inWords = false; joins = false }
            guard let n = lines.indices.last else { continue }
            if key == "words" { inWords = true; continue }
            if inWords {
                // A piece without a space after it belongs to the same word as the next piece.
                if item, !joins { lines[n].words.append(Word(start: -1)) }
                guard let w = lines[n].words.indices.last else { continue }
                if key == "text" { let t = plain(value); joins = t.last.map { !$0.isWhitespace } ?? false; lines[n].words[w].text += t }
                if key == "start_ms", lines[n].words[w].start < 0, let ms = Double(value) { lines[n].words[w].start = ms / 1000 }
            } else {
                if key == "start_ms", let ms = Double(value) { lines[n].start = ms / 1000 }
                if key == "end_ms", let ms = Double(value) { lines[n].end = ms / 1000 }
            }
        }
        for i in lines.indices {
            lines[i].words = lines[i].words.map { Word(text: $0.text.trimmingCharacters(in: .whitespaces), start: $0.start) }
                .filter { !$0.text.isEmpty && $0.start >= 0 }
        }
        return Lyrics(lines: lines)
    }

    private static func plain(_ s: String) -> String {
        if s.count > 1, s.hasPrefix("'"), s.hasSuffix("'") { return s.dropFirst().dropLast().replacingOccurrences(of: "''", with: "'") }
        if s.hasPrefix("\""), let d = s.data(using: .utf8),
           let t = try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed) as? String { return t }
        return s
    }
}

/// Looks songs up on LRCLIB. Sends the title, artist and length, nothing else, and keeps results only while the app runs.
actor LyricsFinder {
    enum Answer: Equatable { case found(Lyrics), none, failed }
    private struct Record: Decodable { var trackName, artistName: String?, duration: Double?, hasWordSync: Bool?, lyricsfile, syncedLyrics: String? }
    private var known: [String: Answer] = [:]
    private var holdUntil = Date.distantPast

    /// `script` is what the words should be written in, one of `Script.choices`.
    func find(_ t: Track, script: String = Script.original) async -> Answer {
        let key = t.key + "|" + script
        if let a = known[key] { return a }
        guard Date() > holdUntil else { return .failed }
        guard let exact = await ask("get", ["track_name": t.title, "artist_name": t.artist, "duration": String(Int(t.length.rounded()))]) else { return .failed }
        var answer = Self.pick([exact], for: t, script: script)
        if answer?.lyrics.exact != true || answer?.right != true {
            try? await Task.sleep(for: .milliseconds(400))           // LRCLIB asks apps to pace themselves
            let more = await ask("search", ["track_name": Self.simple(t.title), "artist_name": t.artist])
            if more == nil, answer == nil { return .failed }
            answer = Self.pick([exact, more ?? Data()], for: t, script: script)
            if answer?.right != true {
                // Songs from films are filed under the composer in one place and the singer in another, so try the title alone.
                try? await Task.sleep(for: .milliseconds(400))
                let any = await ask("search", ["track_name": Self.simple(t.title)])
                if any == nil, answer == nil { return .failed }
                answer = Self.pick([exact, more ?? Data(), any ?? Data()], for: t, script: script, anyone: true)
            }
        }
        if known.count > 60 { known.removeAll() }
        known[key] = answer.map { .found($0.lyrics) } ?? Answer.none
        return known[key]!
    }

    /// The reply, empty if there was no match, or nil if LRCLIB couldn't be reached.
    private func ask(_ what: String, _ fields: [String: String]) async -> Data? {
        var c = URLComponents(string: "https://lrclib.net/api/" + what)!
        c.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var r = URLRequest(url: c.url!, timeoutInterval: 15)
        r.setValue("LyricsClient/0.1", forHTTPHeaderField: "User-Agent")
        guard let (data, reply) = try? await URLSession.shared.data(for: r), let http = reply as? HTTPURLResponse else { return nil }
        if http.statusCode == 200 { return data }
        if http.statusCode == 404 { return Data() }
        holdUntil = Date().addingTimeInterval(Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30)
        return nil
    }

    static func best(_ replies: [Data], for t: Track, script: String = Script.original, anyone: Bool = false) -> Lyrics? { pick(replies, for: t, script: script, anyone: anyone)?.lyrics }

    /// The word-timed version of this same recording if there is one, else one with timed lines. `right` is false when it is not in the script asked for.
    /// With `anyone`, a song by other names counts too, if its length is the same and its words are in an Indian script: covers of those rarely match to the second.
    static func pick(_ replies: [Data], for t: Track, script: String, anyone: Bool = false) -> (lyrics: Lyrics, right: Bool)? {
        let all = replies.flatMap { d in (try? JSONDecoder().decode([Record].self, from: d)) ?? (try? JSONDecoder().decode(Record.self, from: d)).map { [$0] } ?? [] }
        let title = simple(t.title), artist = simple(t.artist)
        let near = all.filter { r in r.duration.map { abs($0 - t.length) < 3 } == true && simple(r.trackName ?? "") == title }.sorted { abs($0.duration! - t.length) < abs($1.duration! - t.length) }
        func own(_ r: Record) -> Bool { let by = simple(r.artistName ?? ""); return !by.isEmpty && !artist.isEmpty && (by.contains(artist) || artist.contains(by)) }
        /// Every way a record's words can be shown. The two copies in one record are sometimes in different scripts, so each is judged by its own words.
        func ways(_ some: [Record]) -> [(record: Record, lyrics: Lyrics, script: Script?)] {
            let timed = some.filter { $0.hasWordSync == true }.compactMap { r in r.lyricsfile.flatMap(Lyrics.read).map { (r, $0) } }
            let lined = some.compactMap { r in r.syncedLyrics.flatMap(Lyrics.readLines).map { (r, $0) } }
            return (timed + lined).map { ($0.0, $0.1, Script.of($0.1.lines.lazy.flatMap(\.words).map(\.text).joined(separator: " "))) }
        }
        func right(_ s: Script?) -> Bool { script == Script.original || (s?.rawValue ?? Script.english) == script }
        let same = ways(near.filter(own))
        if let w = same.first(where: { right($0.script) }) { return (w.lyrics, true) }
        if anyone, script != Script.english {
            let others = ways(near.filter { abs($0.duration! - t.length) < 1.6 }).filter { $0.script != nil && right($0.script) }
            // A film's songs often come in several languages at the same length. The one most people have sent in is the likeliest.
            let most = Dictionary(grouping: others, by: { $0.script! }).max { ($0.value.count, $1.key.rawValue) < ($1.value.count, $0.key.rawValue) }?.value
            if let w = most?.first { return (w.lyrics, true) }
        }
        return same.first.map { ($0.lyrics, false) }
    }

    /// "Song (feat. Someone) - 2011 Remaster" and "song" are the same song.
    static func simple(_ s: String) -> String {
        var t = s.lowercased().folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "’", with: "'")
        t = t.replacingOccurrences(of: #"\s*[\(\[](feat|ft|with|from|prod)\b[^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+-\s+(from|feat|ft|with|.*remaster).*$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*remaster[^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }
}

/// Where the song is, worked out from a reading every couple of seconds. Readings jitter, so it trusts the middle one.
struct SongClock {
    private var starts: [Double] = []            // when position zero would have been, by each reading
    private var held: Double?                    // where it is paused

    mutating func note(_ position: Double, playing: Bool, at now: Double) {
        guard playing else { held = position; starts.removeAll(); return }
        held = nil
        let start = now - position
        if let s = middle, abs(start - s) > 0.4 { starts.removeAll() }       // someone skipped
        starts.append(start); if starts.count > 7 { starts.removeFirst() }
    }
    private var middle: Double? { starts.isEmpty ? nil : starts.sorted()[starts.count / 2] }
    func position(at now: Double) -> Double? { held ?? middle.map { now - $0 } }
}

/// Lines the written word times up with the voice Wams hears, since players and files are often a little off.
struct WordAligner {
    private(set) var shift = 0.0                 // the words are heard this much later than written
    private(set) var guess = 0.0, lead = 0.0     // the latest estimate, trusted or not
    private static let enough = 1.6, width = 0.0072, agree = 12      // tuned on simulated voices with missed and extra syllables
    private(set) var settled = false
    private var same = 0, before = 9.0
    private var heard: [Double] = []             // song positions of recent syllables
    private var last = -Double.infinity

    mutating func reset() { self = WordAligner() }

    /// `syllables` are clock times; `position` turns one into a place in the song.
    mutating func listen(_ syllables: [Syllable], _ words: [Double], position: (Double) -> Double?) {
        let fresh = syllables.filter { $0.time > last }
        guard !fresh.isEmpty else { return }
        last = fresh.last!.time
        heard += fresh.compactMap { position($0.time) }
        if heard.count > 100 { heard.removeFirst(heard.count - 100) }
        guard heard.count >= 24, !words.isEmpty else { return }
        // How well a run of syllables fits the words for each possible shift. Best first, with its lead over the average.
        func fit(_ part: ArraySlice<Double>) -> (by: Double, lead: Double) {
            let tries = stride(from: -0.8, through: 0.8, by: 0.02).map { by -> (Double, Double) in
                (by, part.reduce(0) { sum, h in
                    let t = h - by, i = words.partition(before: t)
                    let gap = min(i > 0 ? t - words[i - 1] : 9, i < words.count ? words[i] - t : 9)
                    return sum + exp(-gap * gap / Self.width)
                } * exp(-by * by * 0.3))
            }
            let best = tries.max { $0.1 < $1.1 }!
            return (best.0, best.1 / max(1e-9, tries.map(\.1).reduce(0, +) / Double(tries.count)))
        }
        // Real voices are messy, so believe a shift only when the older and newer halves agree on it.
        let all = fit(heard[...]), old = fit(heard.prefix(heard.count / 2)), new = fit(heard.suffix(heard.count / 2))
        lead = all.lead; guess = all.by
        same = abs(all.by - before) < 0.05 ? same + 1 : 1; before = all.by
        guard same >= Self.agree, all.lead > Self.enough, abs(old.by - all.by) < 0.09, abs(new.by - all.by) < 0.09 else { return }
        shift += (all.by - shift) * (settled ? 0.25 : 1)                     // straight there the first time, gently after
        settled = true
    }
}

private extension Array where Element == Double {
    /// The first index whose value is not below `x`, in a sorted list.
    func partition(before x: Double) -> Int {
        var lo = 0, hi = count
        while lo < hi { let m = (lo + hi) / 2; if self[m] < x { lo = m + 1 } else { hi = m } }
        return lo
    }
}

/// The words of the song that is playing, in step with what is heard.
final class LyricsFollower: ObservableObject {
    enum State: Equatable { case idle, looking, ready, missing, offline }
    @Published private(set) var state = State.idle
    private(set) var lyrics: Lyrics?
    private(set) var aligner = WordAligner()
    private let finder = LyricsFinder()
    private var key = "", retryAt = Date.distantPast, song = 0

    /// Call when the player has been read.
    func update(_ track: Track?, on: Bool, script: String = Script.original) {
        guard on, let t = track, !t.title.isEmpty, t.length > 20 else {
            if !key.isEmpty || state != .idle { key = ""; lyrics = nil; state = .idle; song += 1 }
            return
        }
        let new = t.key + "|" + script
        guard new != key || (state == .offline && Date() > retryAt) else { return }
        if new != key { lyrics = nil; aligner.reset() }
        key = new; state = .looking; song += 1
        let mine = song
        Task { @MainActor in
            let answer = await finder.find(t, script: script)
            guard mine == self.song else { return }                      // the song changed while looking
            defer { beatLog.notice("lyrics lookup: \(String(describing: self.state), privacy: .public)") }
            switch answer {
            case .found(let l): self.lyrics = l; self.state = .ready
            case .none: self.state = .missing
            case .failed: self.state = .offline; self.retryAt = Date().addingTimeInterval(30)
            }
        }
    }

    func listen(_ syllables: [Syllable], position: (Double) -> Double?) {
        if let l = lyrics, l.exact { aligner.listen(syllables, l.starts, position: position) }
    }

    /// The singing at `position` in the song, as counted in words. Nil when this song has no word times.
    func sung(at position: Double?) -> Sung? {
        guard let l = lyrics, l.exact, let p = position else { return nil }
        let t = p - aligner.shift
        return Sung(count: l.begun(at: t), voiced: l.sung(at: t), song: song)
    }
}
