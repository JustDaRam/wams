import SwiftUI
import Combine

/// The lines of text that say what is going on. Kept apart from everything else, since they change far more often.
final class Notes: ObservableObject {
    @Published var status = ""
    @Published var needsHelp = false
    @Published var lyrics = ""
    @Published var words = ""
}

struct NoteLine: View {
    @ObservedObject var notes: Notes
    let line: KeyPath<Notes, String>
    var body: some View { Text(notes[keyPath: line]).font(.caption).foregroundStyle(.secondary) }
}

struct StatusView: View {
    @ObservedObject var notes: Notes
    let app: AppController
    var body: some View {
        NoteLine(notes: notes, line: \.status).lineLimit(2, reservesSpace: true)
        if notes.needsHelp { Button("Open privacy settings") { app.openPrivacy() }.controlSize(.small) }
    }
}

final class AppController: NSObject, ObservableObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    let settings: Settings
    let player: Player
    private var main: NSWindow?, screen: NSWindow?
    var beats: Double { clock.beats }
    let audio = SystemAudio()
    let notes = Notes()
    private var statusAt = Date.distantPast, songTicks = 0, songHeard = 0
    private var windows: [GlowWindow] = [], stages: [LyricsWindow] = []
    @Published private(set) var lyricsShowing = false
    let covers = CoverFinder()
    let updates: Updates
    let paper = Paper()
    /// Asked once at the start, in case Wams opens while the Mac is locked; after that macOS says when it changes.
    private var locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false, pausedAt = Date.distantPast
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var bag = Set<AnyCancellable>()
    private var timer: Timer?
    private var listeningSince = Date()
    private var rebuilding = false
    private let clock = BeatClock()
    let words = LyricsFollower()
    private var soundDelay = 0.0, ticks = 0, sungNow = 0, sungThen = 0, byWord = false

    init(store: UserDefaults = .standard) {
        settings = Settings(store: store)
        player = Player(store: store)
        updates = MainActor.assumeIsolated { Updates(store: store) }
        super.init()
        covers.$latest.dropFirst().sink { [weak self] c in
            self?.settings.coverColors = c?.art.map { a in
                func color(_ v: SIMD4<Float>) -> Color { Color(.sRGB, red: Double(v.x), green: Double(v.y), blue: Double(v.z)) }
                return (color(a.ring.low), color(a.ring.high))
            }
        }.store(in: &bag)
    }

    func openWindow() {
        popover.performClose(nil)
        if main == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.animationBehavior = .documentWindow
            w.title = "Wams"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false; w.delegate = self
            settings.checkLogin()
            w.contentView = NSHostingView(rootView: MainWindow(settings: settings, app: self))
            w.center(); main = w
        }
        main?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The lyrics window comes up by itself whenever Wams opens, even if it was closed last time, unless the lyrics are off or belong to the desktop.
    var opensScreen: Bool { player.linked && settings.lyricPlace != "desktop" && (settings.lyricsOn || settings.screenOpen) }

    /// The lyrics in a window of their own.
    func openScreen() {
        popover.performClose(nil)
        if screen == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 740),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.animationBehavior = .documentWindow
            w.title = "Lyrics"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false; w.delegate = self; w.isMovableByWindowBackground = true
            w.collectionBehavior = [.fullScreenPrimary]; w.backgroundColor = .black
            w.contentView = NSHostingView(rootView: LyricScreen(settings: settings, app: self, close: { [weak w] in w?.performClose(nil) }, full: { [weak w] in w?.toggleFullScreen(nil) }))
            w.center(); w.setFrameAutosaveName("Lyrics"); screen = w
        }
        settings.screenOpen = true
        screen?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        player.refresh()
    }

    /// Moves the song to a place given in the lyrics' own time.
    func go(to t: Double) { player.seek(max(0, t + words.aligner.shift + settings.lyricTiming / 1000)) }

    func popoverDidClose(_ n: Notification) { popover.contentViewController = nil }

    // Letting go of the window stops its drawing and its questions to the music app.
    func windowWillClose(_ n: Notification) {
        if n.object as? NSWindow === screen { screen?.contentView = nil; screen = nil; settings.screenOpen = false; tick(counting: false) }
        else { main?.contentView = nil; main = nil }
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { if screen != nil { openScreen() } else { openWindow() }; return false }

    func applicationDidFinishLaunching(_ n: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Logo.menuBar
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        self.item = item
        popover.behavior = .transient; popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self

        // @Published fires before the value lands, so hop to the next run-loop turn.
        settings.objectWillChange.merge(with: settings.switches.objectWillChange).receive(on: DispatchQueue.main).sink { [weak self] in self?.apply() }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.rebuildWindows() }.store(in: &bag)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.audio.stop(); self?.apply() }.store(in: &bag)

        player.onRead = { [weak self] in
            guard let self else { return }
            self.words.update(self.player.track, on: self.needsSong, script: self.settings.lyricScript)
            self.covers.update(self.player.track, on: self.wantsCover, source: self.player.source)
            self.tick(counting: false)           // a pause or a new song shows at once
        }
        for (name, now) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                guard let self, self.locked != now else { return }
                self.locked = now
                beatLog.notice("screen locked \(now, privacy: .public)")
                self.rebuildWindows()
            }
        }
        audio.onChange = { [weak self] in self?.listeningSince = Date(); self?.tick() }
        rebuildWindows()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        MainActor.assumeIsolated { updates.start() }
        if opensScreen { openScreen() }
        // The same once a player is first linked, or when the lyrics are moved off the desktop.
        player.$linked.dropFirst().removeDuplicates().filter { $0 }.map { _ in }.merge(with: settings.$lyricPlace.removeDuplicates().scan(("", "")) { ($0.1, $1) }.filter { $0.0 == "desktop" }.map { _ in })
            .receive(on: DispatchQueue.main).sink { [weak self] in if let self, self.opensScreen, self.screen == nil { self.openScreen() } }.store(in: &bag)
        if UserDefaults.standard.bool(forKey: "openMain") { openWindow() }       // `open Wams.app --args -openMain YES`
        if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.togglePanel() }
        }
    }

    func applicationWillTerminate(_ n: Notification) { audio.stop(); MainActor.assumeIsolated { updates.quitting() } }
    /// Closing the windows leaves the light on; Quit ends it.
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }

    /// The menus at the top of the screen while Wams is in front.
    func menus() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu { let m = NSMenu(title: title); m.items = items; let i = NSMenuItem(); i.submenu = m; bar.addItem(i); return m }
        func item(_ title: String, _ act: Selector, _ key: String = "", _ also: NSEvent.ModifierFlags = [], to: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: act, keyEquivalent: key); i.keyEquivalentModifierMask = also.union(.command); i.target = to; return i
        }
        _ = menu("Wams", [item("About Wams", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
                               item("Settings…", #selector(showMain), ",", to: self), .separator(),
                               item("Hide Wams", #selector(NSApplication.hide(_:)), "h"), item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", .option),
                               item("Show All", #selector(NSApplication.unhideAllApplications(_:))), .separator(),
                               item("Quit Wams", #selector(NSApplication.terminate(_:)), "q")])
        NSApp.windowsMenu = menu("Window", [item("Close", #selector(NSWindow.performClose(_:)), "w"), item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
                                            item("Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", .control), .separator(),
                                            item("Lyrics", #selector(showLyrics), "l", to: self), item("Wams", #selector(showMain), "0", to: self)])
        return bar
    }
    /// The same two windows from a right click on the Dock icon.
    func applicationDockMenu(_ a: NSApplication) -> NSMenu? {
        let m = NSMenu(); m.addItem(withTitle: "Open Lyrics", action: #selector(showLyrics), keyEquivalent: "").target = self
        m.addItem(withTitle: "Open Wams", action: #selector(showMain), keyEquivalent: "").target = self; return m
    }
    @objc private func showMain() { openWindow() }
    @objc private func showLyrics() { openScreen() }

    @objc private func togglePanel() {
        guard let b = item?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        // Built when opened and dropped when closed, so a hidden panel costs nothing.
        settings.checkLogin()
        let host = NSHostingController(rootView: ControlPanel(settings: settings, app: self))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        // Settle the size first; a popover that grows after showing can slide off the top of the screen.
        if let v = popover.contentViewController?.view { v.layoutSubtreeIfNeeded(); popover.contentSize = v.fittingSize }
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    private var wantedScreens: [NSScreen] { screens(settings.display) }
    private func screens(_ choice: String) -> [NSScreen] {
        if choice == "all" { return NSScreen.screens }
        // Fall back to the main display while the chosen one is unplugged.
        return [NSScreen.screens.first { $0.tideID == choice } ?? NSScreen.screens.first].compactMap { $0 }
    }

    /// A lock screen background covers every display, so no screen is left with something else on it.
    private var stageScreens: [NSScreen] { screens(locked && settings.lockScreen && settings.lockBack != "None" ? "all" : settings.lyricDisplay) }

    private func rebuildWindows() {
        windows.forEach { $0.metal.stop(); $0.close() }
        windows = wantedScreens.compactMap { GlowWindow(screen: $0) }
        for w in windows {
            let state = LightState()
            w.renderer.source = { state.get($0) }
            w.metal.tell = { [weak self] t in
                guard let self else { return }
                let f = self.frame(at: t); state.set(f.0, f.1, at: t, speed: self.clock.speed)
            }
        }
        stages.forEach { $0.finish() }
        stages = stageScreens.map { LyricsWindow(screen: $0, app: self) }
        rebuilding = true; apply(); rebuilding = false
    }

    private func apply() {
        if windows.map(\.displayID) != wantedScreens.map(\.tideID) || stages.map(\.displayID) != stageScreens.map(\.tideID), !rebuilding { rebuildWindows(); return }
        if matchesCover != matched { matched = matchesCover; if matched { player.refresh() } }      // don't wait for the next reading
        let shouldListen = settings.on && settings.motion == .dance
        if shouldListen && !audio.active && audio.error == nil { listeningSince = Date(); audio.start() }
        if !shouldListen { audio.stop(); audio.clearError() }
        tick()
    }

    private var usesWords: Bool { settings.on && settings.motion == .dance && settings.words && player.linked }

    private var needsSong: Bool { player.linked && (usesWords || settings.lyricsOn || wantsCover) }
    private var lockedCover: Bool { settings.lockScreen && (settings.lockCover || settings.lockBack != "None") }
    /// The light is on and follows the album cover's colors.
    private var matchesCover: Bool { settings.on && settings.isAuto }
    private var matched = false
    /// The scene that fills the screen, if any: the lock screen's own, or the one in a lyrics window as large as the screen.
    static func scene(locked: Bool, large: Bool, words: Bool, _ s: Settings) -> LyricStyle? {
        guard words else { return nil }
        let back = LyricStyle(rawValue: s.lockBack)
        let one = locked ? (s.lockScreen && s.lyricsOn ? back : nil) : !large ? nil : s.screenLayout == "Lock" ? back : s.screenLayout == "Side" ? nil : s.screenStyle
        return one?.film == true ? one : nil
    }
    private var screenLarge: Bool {
        guard let w = screen, w.isVisible, w.isOnActiveSpace, w.occlusionState.contains(.visible), let room = w.screen?.visibleFrame else { return false }
        return w.styleMask.contains(.fullScreen) || w.frame.width >= room.width * 0.98 && w.frame.height >= room.height * 0.98
    }
    private var wantsCover: Bool { player.linked && (matchesCover || lockedCover || screen != nil || main != nil || settings.lyricsOn && settings.lyricColor == "Cover") }

    /// Where the listener is in the song, in the lyrics' own time.
    var songTime: Double? { songTime(at: ProcessInfo.processInfo.systemUptime) }
    func songTime(at now: Double) -> Double? {
        guard let p = player.clock.position(at: now - soundDelay) else { return nil }
        return p - words.aligner.shift - settings.lyricTiming / 1000 + 0.04
    }

    private var lit: Bool {
        settings.on && (!locked || settings.lockScreen) && (!audio.running || audio.analyzer.secondsSinceSound < 3 || elsewhere)
    }
    /// The song is playing but this Mac makes no sound: it is on a phone or a speaker. The light then follows the song's words.
    private var elsewhere: Bool { Self.elsewhere(listening: audio.running, playing: player.linked && player.track?.playing == true, silence: audio.analyzer.secondsSinceSound) }
    static func elsewhere(listening: Bool, playing: Bool, silence: Double) -> Bool { listening && playing && silence > 2.5 }
    private var soft = 0.0
    private var glow = 0.0, glowAt = 0.0, glowCount = 0

    private var hue = 0.0, hueAt = 0.0        // RGB: slowly shifts, so the bright part visits every color

    private var lastFrame: (at: Double, u: Uniforms, lit: Bool)?
    private var kept: (low: SIMD4<Float>, high: SIMD4<Float>, look: LyricLook)?      // colors and lyric settings, until something changes
    private var changedAt = Date()             // when a setting last changed
    private var watch: AnyCancellable?
    private var keep: (low: SIMD4<Float>, high: SIMD4<Float>, look: LyricLook) {
        if watch == nil { watch = settings.objectWillChange.merge(with: settings.switches.objectWillChange).sink { [weak self] in self?.kept = nil; self?.lastFrame = nil; self?.changedAt = Date() } }
        if let k = kept { return k }
        let c = settings.colors, k = (low: c.0.rgb, high: c.1.rgb, look: settings.lyricLook)
        kept = k; return k
    }
    var look: LyricLook { keep.look }

    /// Every window asks within the same instant; they share one answer, so all displays match and the work is done once.
    func frame(at time: Double? = nil) -> (Uniforms, Bool) {
        let now = time ?? ProcessInfo.processInfo.systemUptime
        if let l = lastFrame, now - l.at < 0.006 {
            // Displays refresh at slightly different moments, so each sees the light where it is at its own.
            var u = l.u; u.phase += Float(clock.speed * (now - l.at)); return (u, l.lit)
        }
        let f = makeFrame(now); lastFrame = (now, f.0, f.1)
        return f
    }

    private func makeFrame(_ now: Double) -> (Uniforms, Bool) {
        var u = Uniforms()
        let c = keep
        u.low = c.low; u.high = c.high
        u.reach = Float(settings.reach)
        u.brightness = Float(settings.brightness)
        u.thickness = Float(settings.thickness)
        u.time = settings.motion == .still ? -1 : 0      // negative asks the renderer to hold still
        // The brighter color rides the crest; a dark one there would hide the movement.
        func light(_ c: SIMD4<Float>) -> Float { 0.3 * c.x + 0.59 * c.y + 0.11 * c.z + 0.25 * max(c.x, c.y, c.z) }
        if light(u.low) > light(u.high) { swap(&u.low, &u.high) }
        let away = elsewhere
        var free: Double? = settings.motion == .still ? 0 : settings.motion == .drift ? settings.speed : nil
        let heard = audio.running ? audio.analyzer.heard(at: now, delay: soundDelay + settings.timing / 1000) : Moment()
        // The song's own words when they are known, else the syllables heard.
        var sung = heard.sung
        if audio.running, usesWords, player.track?.playing == true,
           let w = words.sung(at: player.clock.position(at: now - soundDelay - settings.timing / 1000 + Analyzer.lead)) { sung = w }
        byWord = (sung?.song ?? 0) > 0
        if away, free == nil, !byWord { sung = nil; free = 0.16 }        // no words known either: keep gliding
        let beat = clock.advance(to: now, tempo: away ? nil : heard.tempo, hit: heard.hit, sung: sung,
                                 lapBeats: settings.lapBeats, lapSyllables: settings.lapSyllables, freeSpeed: free)
        if settings.isRGB {
            if settings.motion != .still { hue = (hue + 0.04 * min(max(now - hueAt, 0), 0.1)).truncatingRemainder(dividingBy: 1) }
            hueAt = now
            u.hue = Float(hue)
            u.high = Palette.rainbow(hue); u.low = Palette.rainbow(hue + 0.62)      // for the window's scene
        }
        if let n = heard.sung?.count { sungNow = n }
        // A new line lets the glow breathe out a little. The beat and the turning are left alone.
        if lyricsShowing, settings.lyricSwell, let l = words.lyrics, let t = songTime(at: now), let i = l.line(at: t) {
            let k = (t - l.enters(i)) / 1.1
            if k > 0, k < 1 { u.reach *= Float(1 + 0.35 * sin(k * .pi) * (1 - k * 0.4)) }
        }
        u.phase = Float(clock.phase)
        u.rush = Float(min(max(clock.rush, 0.2), 3)) * (settings.clockwise ? 1 : -1)
        if audio.running {
            let l = heard.levels
            u.levels = SIMD4(l.bass, l.mid, l.high, beat) * Float(settings.energy)
            if away {
                // Each word lets the glow swell a little, in place of the drums.
                let dt = min(max(now - glowAt, 0), 0.1), n = sung?.count ?? 0
                if n != glowCount { glowCount = n; if byWord { glow = 1 } }
                glow *= exp(-dt / 0.28); soft += (glow - soft) * Motions.ease(dt, 0.05)
                u.levels = SIMD4(0.3, 0.25, 0.15, Float(0.45 * soft)) * Float(settings.energy)
            }
            glowAt = now
        }
        return (u, lit)
    }

    /// macOS answers this only once it is done starting or stopping a listener, so it is asked in the background; the app would freeze waiting.
    private func measureDelay() {
        if elsewhere { soundDelay = 0; return }
        guard !measuring else { return }
        measuring = true
        DispatchQueue.global(qos: .userInitiated).async {
            let d = SystemAudio.outputDelay()
            DispatchQueue.main.async { self.measuring = false; self.soundDelay = self.elsewhere ? 0 : d }
        }
    }
    private var measuring = false

    /// Four times a second: rest the display loop when there is nothing to show, and refresh the status line.
    private func tick(counting: Bool = true) {
        if counting { ticks += 1 }
        if needsSong || (player.linked && settings.on && settings.motion == .dance), counting, ticks % 32 == 2 || (ticks % 4 == 2 && player.settling) { player.refresh() }     // the player announces changes itself
        if !needsSong, words.lyrics != nil || words.state != .idle { words.update(nil, on: false) }
        if byWord, counting, ticks % 4 == 3 { words.listen(audio.analyzer.recentSyllables) { self.player.clock.position(at: $0) } }
        if audio.running || lyricsShowing, ticks % 8 == 1 { measureDelay() }       // headphones may have changed
        if audio.running, counting, ticks % 24 == 0, !clock.misses.isEmpty {
            let m = clock.misses.map { $0 * 1000 }.sorted(), on = m.filter { abs($0) < 70 }.count
            beatLog.notice("bpm \(self.audio.analyzer.tempo?.bpm ?? 0, format: .fixed(precision: 1), privacy: .public) delay \(Int(self.soundDelay * 1000), privacy: .public)ms drums \(m.count, privacy: .public) onbeat \(on, privacy: .public) middle \(Int(m[m.count / 2]), privacy: .public)ms trust \(self.clock.trust, format: .fixed(precision: 2), privacy: .public)")
            clock.clearMisses()
            beatLog.notice("singing \(self.clock.singing, privacy: .public) words \(self.byWord, privacy: .public) lookup \(String(describing: self.words.state), privacy: .public) player \(self.player.track == nil ? "none" : self.player.track!.playing ? "playing" : "paused", privacy: .public) shift \(Int(self.words.aligner.shift * 1000), privacy: .public)ms guess \(Int(self.words.aligner.guess * 1000), privacy: .public)ms lead \(self.words.aligner.lead, format: .fixed(precision: 2), privacy: .public) syllables \(self.sungNow - self.sungThen, privacy: .public) in 6 s, laps \(self.clock.laps, format: .fixed(precision: 2), privacy: .public)")
            sungThen = sungNow
        }
        // A minute of voice is plenty to line the written words up with it.
        if let l = words.lyrics, l.lines.count != songHeard { songHeard = l.lines.count; songTicks = 0 }
        if counting { songTicks = byWord ? songTicks + 1 : 0 }
        let restsVoice = byWord && (words.aligner.settled || songTicks > 240)
        if audio.analyzer.restsVoice != restsVoice { audio.analyzer.restsVoice = restsVoice }
        if counting, ticks % 40 == 0 { Ink.tidy() }
        for w in windows {
            let rest = !lit && w.renderer.isDark
            if w.metal.isPaused != rest { w.metal.isPaused = rest }
            w.metal.preferredFramesPerSecond = settings.motion == .still && clock.speed == 0 && Date().timeIntervalSince(changedAt) > 2 ? 15 : 60
            if rest { if w.isVisible { w.orderOut(nil) } } else if !w.isVisible { w.orderFrontRegardless(); if locked { LockSpace.add(w) } }
        }
        // Lyrics stay up for a few seconds after a pause, then clear the screen.
        let playing = player.track?.playing == true
        if playing { pausedAt = Date() }
        let sings = settings.lyricsOn && words.lyrics != nil, cover = locked && lockedCover && covers.latest != nil      // the last song's until the next one's arrives
        let show = player.linked && (sings || cover) && (playing || Date().timeIntervalSince(pausedAt) < 4) && (!locked || settings.lockScreen)
        let scene = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Self.scene(locked: locked, large: screenLarge, words: words.lyrics != nil && (show || !locked), settings)
        if settings.scene != scene { settings.scene = scene }
        let desk = show && (locked || settings.lyricPlace != "window"), any = desk || (screen != nil && playing && words.lyrics != nil)
        if any != lyricsShowing { lyricsShowing = any; beatLog.notice("lyrics on screen \(any, privacy: .public) locked \(self.locked, privacy: .public)") }
        stages.forEach { $0.show(desk, locked: locked) }
        var s = settings.motion == .still ? "Holding still." : "Drifting slowly around the screen."
        var help = false
        if !settings.on { s = "The light is off." }
        else if let e = audio.error { s = e; help = true }
        else if audio.active && !audio.running { s = "Waiting for macOS. If it asks about system audio, click Allow." }
        else if audio.running {
            if audio.analyzer.secondsSinceSound < 3 {
                s = audio.analyzer.tempo.map { "Glowing at \(Int($0.bpm.rounded())) BPM" + (clock.singing ? (byWord ? ", turning with each word." : ", turning with the singing.") : ", turning with the beat.") }
                    ?? "Finding the beat. This takes about five seconds."
            }
            else if elsewhere {
                // Something here is making sound, yet none of it is heard: that is a missing permission, not another device.
                let deaf = audio.analyzer.secondsSinceSound > 1e6 && Date().timeIntervalSince(listeningSince) > 8 && SystemAudio.sounding
                s = deaf ? "Can't hear this Mac, so the light follows the words. Allow Wams under System Audio Recording."
                    : byWord ? "The song is playing on another device, so the light turns with its words." : "The song is playing on another device, so the light glides without its beat."
                help = deaf
            }
            else {
                let paused = player.track?.playing == false
                s = !audio.hasMusic ? "Open Spotify or Music and play a song." : paused ? "Paused. The light moves again when the music does." : "Waiting for a song in Spotify or Music."
                if audio.hasMusic, !paused, SystemAudio.sounding, Date().timeIntervalSince(listeningSince) > 8 && audio.analyzer.secondsSinceSound > 1e6 {
                    s = "No sound yet. If music is playing, allow Wams under System Audio Recording."
                    help = true
                }
            }
        }
        // The tempo and the singing waver; the line that names them needn't.
        if s != notes.status, help != notes.needsHelp || !s.hasPrefix("Glowing") || !notes.status.hasPrefix("Glowing") || Date().timeIntervalSince(statusAt) > 3 { notes.status = s; statusAt = Date() }
        if help != notes.needsHelp { notes.needsHelp = help }
        let w: String
        if !settings.words { w = "Off: it turns with each syllable." }
        else if !player.linked { w = "Link your player to turn once per word. Until then it follows syllables." }
        else {
            switch words.state {
            case .idle: w = "Waiting for a song in Spotify or Music."
            case .looking: w = "Looking up this song's words."
            case .ready: w = words.lyrics?.exact == true ? "Word times found for this song, from LRCLIB." : "No word times for this song, so it follows syllables."
            case .missing: w = "No word times for this song, so it follows syllables."
            case .offline: w = "Couldn't reach LRCLIB, so it follows syllables."
            }
        }
        if w != notes.words { notes.words = w }
        let n: String
        if !player.linked { n = "Link your player to see the words of what's playing. The preview shows sample words." }
        else if !settings.lyricsOn { n = "Lyrics are off." }
        else {
            switch words.state {
            case .idle: n = "Waiting for a song in Spotify or Music. The preview shows sample words."
            case .looking: n = "Looking up this song's lyrics."
            case .ready: n = words.lyrics?.exact == true ? "In time with every word. Lyrics from LRCLIB." : "Only this song's lines are timed, so words are spaced within each line. Lyrics from LRCLIB."
            case .missing: n = "LRCLIB has no timed lyrics for this song. The preview shows sample words."
            case .offline: n = "Couldn't reach LRCLIB. Trying again shortly."
            }
        }
        if n != notes.lyrics { notes.lyrics = n }
    }
}

let args = CommandLine.arguments
#if CHECKS
if args.count > 2, args[1] == "--test" {
    exit(MainActor.assumeIsolated { runTests(outputFolder: args[2], part: args.count > 3 ? Int(args[3]) ?? 0 : 0) } ? 0 : 1)
}
#endif
let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.regular)
app.mainMenu = controller.menus()
app.run()
