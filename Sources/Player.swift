import SwiftUI

struct Track: Equatable { var title = "", artist = "", length = 0.0, position = 0.0, playing = false, art = ""
    var key: String { "\(title)|\(artist)|\(Int(length))" }
}

/// Reads and controls Spotify or Music, once the person has linked them.
final class Player: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var note = ""
    @Published private(set) var linked: Bool
    private(set) var clock = SongClock()
    /// Called after each reading.
    var onRead: () -> Void = {}
    private(set) var source: String?
    private var busy = false, misses = 0, changed = 0.0
    /// Just after a change the clock wants a few readings close together.
    var settling: Bool { ProcessInfo.processInfo.systemUptime - changed < 4 }
    private let store: UserDefaults
    private let queue = DispatchQueue(label: "tidelight.player")
    private static let apps = ["Spotify": "com.spotify.client", "Music": "com.apple.Music"]

    init(store: UserDefaults) { self.store = store; linked = store.bool(forKey: "playerLinked")
        // Both apps announce a pause, skip or new song at once, so nothing waits for the next reading.
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in self?.changed = ProcessInfo.processInfo.systemUptime; self?.refresh() }
        }
    }

    /// Stands in for a real player in tests.
    func pretend(_ t: Track) { track = t; clock = SongClock(); clock.note(t.position, playing: t.playing, at: ProcessInfo.processInfo.systemUptime) }

    func link() { linked = true; store.set(true, forKey: "playerLinked"); refresh() }

    var position: Double {
        guard let t = track else { return 0 }
        return min(t.length, max(0, clock.position(at: ProcessInfo.processInfo.systemUptime) ?? t.position))
    }

    /// Only asks apps that are already open, so it never launches one.
    func refresh() {
        guard linked, !busy else { return }
        let open = Self.apps.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.value).isEmpty }.keys.sorted()
        guard !open.isEmpty else {
            if track != nil { track = nil }
            source = nil; onRead(); let says = "Open Spotify or Music to see what's playing."; if note != says { note = says }
            return
        }
        busy = true
        queue.async {
            var best: (String, Track, Double)?, problem = ""
            for app in open {
                let scale = app == "Spotify" ? "" : " * 1000", art = app == "Spotify" ? " & linefeed & (artwork url of t)" : ""
                // The position is asked for last: each question takes time, and an old position makes every word late.
                let (out, err) = Self.run("""
                tell application "\(app)"
                    if player state is stopped then return "stopped"
                    set t to current track
                    set s to "0"
                    if player state is playing then set s to "1"
                    set l to ((((duration of t)\(scale)) div 1) as text)
                    set r to (name of t) & linefeed & (artist of t)\(art)
                    set p to player position
                    return s & linefeed & l & linefeed & (((p * 1000) div 1) as text) & linefeed & r
                end tell
                """)
                let at = ProcessInfo.processInfo.systemUptime         // the answer comes back the moment it is read
                if err.contains("-1743") { problem = "Allow Wams to control \(app) in System Settings, Privacy & Security, Automation." }
                if let t = Self.parse(out), best == nil || (t.playing && !best!.1.playing) { best = (app, t, at) }
            }
            DispatchQueue.main.async {
                self.busy = false
                // Players sometimes give no answer in the middle of a skip. Ask again before believing the music is gone.
                self.misses = best == nil ? self.misses + 1 : 0
                if best == nil, problem.isEmpty, self.track != nil, self.misses < 4 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.refresh() }
                    return
                }
                self.source = best?.0; 
                if best?.1.key != self.track?.key { self.clock = SongClock() }
                // The clock keeps the position; everyone else need only hear of a new song, a pause or a skip.
                if let new = best?.1, let old = self.track, new.key == old.key, new.playing == old.playing, new.art == old.art {} else { self.track = best?.1; self.changed = ProcessInfo.processInfo.systemUptime }
                if let b = best { self.clock.note(b.1.position, playing: b.1.playing, at: b.2) }
                self.onRead()
                let says = best == nil ? (problem.isEmpty ? "Nothing is playing." : problem) : ""
                if says != self.note { self.note = says }
            }
        }
    }

    static func parse(_ s: String) -> Track? {
        let l = s.components(separatedBy: "\n")
        guard l.count >= 5, let length = Double(l[1]), let at = Double(l[2]) else { return nil }
        return Track(title: l[3], artist: l[4], length: length / 1000, position: at / 1000, playing: l[0] == "1", art: l.count > 5 ? l[5] : "")
    }

    func toggle() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }
    func seek(_ to: Double) {
        track?.position = to; changed = ProcessInfo.processInfo.systemUptime
        clock = SongClock(); clock.note(to, playing: track?.playing ?? false, at: ProcessInfo.processInfo.systemUptime)
        send("set player position to \(String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), max(0, to)))")
    }

    private func send(_ command: String) {
        guard let source else { return }
        queue.async {
            _ = Self.run("tell application \"\(source)\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.refresh() }
        }
    }

    static func run(_ script: String) -> (String, String) {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        p.standardOutput = out; p.standardError = err
        guard (try? p.run()) != nil else { return ("", "") }
        let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (String(decoding: o, as: UTF8.self).trimmingCharacters(in: .newlines), String(decoding: e, as: UTF8.self))
    }
}
