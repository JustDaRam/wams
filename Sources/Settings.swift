import SwiftUI
import ServiceManagement

struct Palette: Identifiable, Equatable {
    let id: String
    let low: Color      // first color
    let high: Color     // second color
    static let rgb = "RGB"
    /// Takes its colors from the playing song's album cover.
    static let auto = "Automatic"
    /// Pure colors around the wheel, blended the same way as in the glow.
    static func rainbow(_ hue: Double) -> SIMD4<Float> {
        func part(_ o: Double) -> Float {
            let f = hue + o, k = min(max(abs((f - f.rounded(.down)) * 6 - 3) - 1, 0), 1)
            return Float(k * k * (3 - 2 * k))
        }
        return SIMD4(part(0), part(2.0 / 3), part(1.0 / 3), 1)
    }
    static let all = [
        Palette(id: "Low Tide", low: Color(hex: 0x12C9B2), high: Color(hex: 0xFF7A59)),
        Palette(id: "Night Swim", low: Color(hex: 0x3358FF), high: Color(hex: 0x1BE3C6)),
        Palette(id: "Kelp", low: Color(hex: 0x0E9F78), high: Color(hex: 0xB4E85A)),
        Palette(id: "Harbor Dusk", low: Color(hex: 0xFF4F73), high: Color(hex: 0xFFB545)),
    ]
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var rgb: SIMD4<Float> {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1)
    }
    var hexValue: Int {
        let c = rgb
        func b(_ f: Float) -> Int { Int((min(max(f, 0), 1) * 255).rounded()) }
        return b(c.x) << 16 | b(c.y) << 8 | b(c.z)
    }
}

enum Motion: String, CaseIterable { case dance = "Dance", drift = "Drift", still = "Still" }

/// The three on/off switches and the tab they sit on. Kept apart from the other settings so that flipping one redraws only
/// what depends on it, not every control in the panel.
final class Switches: ObservableObject {
    private let d: UserDefaults
    @Published var on: Bool { didSet { d.set(on, forKey: "on") } }
    @Published var lyricsOn: Bool { didSet { d.set(lyricsOn, forKey: "lyricsOn") } }
    @Published var lockScreen: Bool { didSet { d.set(lockScreen, forKey: "lockScreen") } }
    /// Which part of the panel is open.
    @Published var section: String { didSet { d.set(section, forKey: "section") } }
    init(_ store: UserDefaults) {
        d = store
        on = d.bool(forKey: "on"); lyricsOn = d.bool(forKey: "lyricsOn"); lockScreen = d.bool(forKey: "lockScreen")
        section = d.string(forKey: "section") ?? "Light"
    }
}

final class Settings: ObservableObject {
    private let d: UserDefaults
    /// A view that shows one of these has to watch `switches` itself.
    let switches: Switches
    var on: Bool { get { switches.on } set { switches.on = newValue } }
    var lyricsOn: Bool { get { switches.lyricsOn } set { switches.lyricsOn = newValue } }
    var lockScreen: Bool { get { switches.lockScreen } set { switches.lockScreen = newValue } }
    var section: String { get { switches.section } set { switches.section = newValue } }
    @Published var motion: Motion { didSet { d.set(motion.rawValue, forKey: "motion") } }
    @Published var twoColors: Bool { didSet { d.set(twoColors, forKey: "twoColors") } }
    @Published var thickness: Double { didSet { d.set(thickness, forKey: "thickness") } }
    /// "all", or one display's ID.
    @Published var display: String { didSet { d.set(display, forKey: "display") } }
    @Published var palette: String { didSet { d.set(palette, forKey: "palette") } }
    @Published var customLow: Color { didSet { d.set(customLow.hexValue, forKey: "customLow") } }
    @Published var customHigh: Color { didSet { d.set(customHigh.hexValue, forKey: "customHigh") } }
    @Published var reach: Double { didSet { d.set(reach, forKey: "reach") } }
    @Published var speed: Double { didSet { d.set(speed, forKey: "speed") } }   // laps per second when drifting
    @Published var clockwise: Bool { didSet { d.set(clockwise, forKey: "clockwise") } }
    /// Milliseconds the person has added by ear; positive makes the light later.
    @Published var timing: Double { didSet { d.set(timing, forKey: "timing") } }
    /// How many sung syllables carry the light once around.
    @Published var lapSyllables: Int { didSet { d.set(lapSyllables, forKey: "lapSyllables") } }
    /// Look up when each word is sung, and turn the light once per word.
    @Published var words: Bool { didSet { d.set(words, forKey: "words") } }
    var lapBeats: Int { max(2, lapSyllables * 2 / 3) }      // for free drifting, and for Macs that can't pick out the voice
    @Published var brightness: Double { didSet { d.set(brightness, forKey: "brightness") } }
    @Published var energy: Double { didSet { d.set(energy, forKey: "energy") } }

    @Published private var atLogin = false
    @Published var lockCover: Bool { didSet { d.set(lockCover, forKey: "lockCover") } }
    /// What fills the lock screen: "Cover", the name of a full-screen lyric style, or "None" for the Mac's own picture.
    @Published var lockBack: String { didSet { d.set(lockBack, forKey: "lockBack") } }

    /// The style on the lock screen. The window and the desktop share `screenStyle`.
    @Published var lyricStyle: LyricStyle { didSet { d.set(lyricStyle.rawValue, forKey: "lyricStyle") } }
    /// Where lyrics show: "window", "desktop" or "both".
    @Published var lyricPlace: String { didSet { d.set(lyricPlace, forKey: "lyricPlace") } }
    @Published var screenStyle: LyricStyle { didSet {
        d.set(screenStyle.rawValue, forKey: "screenStyle")
        // Subtitles belong at the bottom, the rest in the middle, unless the person has put them elsewhere.
        if screenStyle == .subtitle, oldValue != .subtitle, lyricSpot == "Middle" { lyricSpot = "Bottom" }
        if screenStyle != .subtitle, oldValue == .subtitle, lyricSpot == "Bottom" { lyricSpot = "Middle" }
    } }
    /// "Cover" fills the window with the album cover; "Side" puts it beside the words.
    @Published var screenLayout: String { didSet { d.set(screenLayout, forKey: "screenLayout") } }
    /// Whether the lyrics window was left open.
    var screenOpen: Bool { get { d.bool(forKey: "screenOpen") } set { d.set(newValue, forKey: "screenOpen") } }
    @Published var lyricEffect: WordEffect { didSet { d.set(lyricEffect.rawValue, forKey: "lyricEffect") } }
    @Published var lyricFont: String { didSet { d.set(lyricFont, forKey: "lyricFont") } }
    @Published var lyricSize: Double { didSet { d.set(lyricSize, forKey: "lyricSize") } }
    @Published var lyricX: Double { didSet { d.set(lyricX, forKey: "lyricX") } }
    @Published var lyricY: Double { didSet { d.set(lyricY, forKey: "lyricY") } }
    @Published var lyricSpeed: Double { didSet { d.set(lyricSpeed, forKey: "lyricSpeed") } }
    @Published var lyricBackdrop: Double { didSet { d.set(lyricBackdrop, forKey: "lyricBackdrop") } }
    /// Milliseconds added by eye; positive makes the words later.
    /// What the words are written in, for songs that can be had in more than one.
    @Published var lyricScript: String { didSet { d.set(lyricScript, forKey: "lyricScript") } }
    @Published var lyricTiming: Double { didSet { d.set(lyricTiming, forKey: "lyricTiming") } }
    @Published var lyricText: Color { didSet { d.set(lyricText.hexValue, forKey: "lyricText") } }
    @Published var lyricHighlight: Color { didSet { d.set(lyricHighlight.hexValue, forKey: "lyricHighlight") } }
    /// Where the words get their colors, everywhere they show: "Cover", "Light" or "Custom".
    @Published var lyricColor: String { didSet { d.set(lyricColor, forKey: "lyricColor") } }
    @Published var lyricSwell: Bool { didSet { d.set(lyricSwell, forKey: "lyricSwell") } }
    @Published var lyricDisplay: String { didSet { d.set(lyricDisplay, forKey: "lyricDisplay") } }

    private static let spots = ["Top": 0.16, "Middle": 0.5, "Bottom": 0.86]
    /// The named place the lyrics are in, or "" after dragging them somewhere else.
    var lyricSpot: String {
        get { lyricX == 0.5 ? Self.spots.first { $0.value == lyricY }?.key ?? "" : "" }
        set { if let y = Self.spots[newValue] { lyricX = 0.5; lyricY = y } }
    }
    var lyricLook: LyricLook {
        LyricLook(style: screenStyle, effect: lyricEffect, font: lyricFont, size: lyricSize, x: lyricX, y: lyricY,
                  text: lyricText.rgb, highlight: lyricHighlight.rgb, second: pair.0.rgb, speed: lyricSpeed, backdrop: lyricBackdrop)
    }

    init(store: UserDefaults = .standard) {
        d = store
        d.register(defaults: ["section": "Light", "lockScreen": true, "lockCover": true, "lockBack": "Cover", "lyricsOn": true, "lyricFont": "Rounded", "lyricSize": 56.0, "lyricX": 0.5, "lyricY": 0.5,
                              "lyricSpeed": 1.0, "lyricText": 0xFFFFFF, "lyricHighlight": 0xFFB545, "lyricSwell": true, "lyricDisplay": "all",
                              "lyricPlace": "window", "screenLayout": "Cover", "screenOpen": true])
        lyricPlace = d.string(forKey: "lyricPlace") ?? "window"; screenLayout = d.string(forKey: "screenLayout") ?? "Cover"
        screenStyle = d.string(forKey: "screenStyle").flatMap(LyricStyle.init) ?? .flow
        lockCover = d.bool(forKey: "lockCover"); let back = d.string(forKey: "lockBack") ?? "Cover"; lockBack = back == "None" || LyricScreen.backs.contains(back) ? back : "Cover"      // some have since been taken out
        lyricStyle = d.string(forKey: "lyricStyle").flatMap(LyricStyle.init) ?? .flow
        lyricEffect = d.string(forKey: "lyricEffect").flatMap(WordEffect.init) ?? .rise
        lyricFont = d.string(forKey: "lyricFont") ?? "Rounded"
        lyricSize = d.double(forKey: "lyricSize")
        lyricX = d.double(forKey: "lyricX"); lyricY = d.double(forKey: "lyricY")
        lyricSpeed = max(0.5, d.double(forKey: "lyricSpeed"))
        lyricBackdrop = d.double(forKey: "lyricBackdrop")
        lyricScript = d.string(forKey: "lyricScript").flatMap { Script.choices.contains($0) ? $0 : nil } ?? Script.original
        lyricTiming = d.double(forKey: "lyricTiming")
        lyricText = Color(hex: UInt32(truncatingIfNeeded: d.integer(forKey: "lyricText")))
        lyricHighlight = Color(hex: UInt32(truncatingIfNeeded: d.integer(forKey: "lyricHighlight")))
        
        // Earlier versions stored only whether to match the light.
        lyricColor = d.string(forKey: "lyricColor") ?? (d.object(forKey: "lyricMatch") as? Bool == false ? "Custom" : "Cover")
        lyricSwell = d.bool(forKey: "lyricSwell")
        lyricDisplay = d.string(forKey: "lyricDisplay") ?? "all"
        d.register(defaults: ["on": true, "display": "all", "twoColors": true, "thickness": 9.0, "speed": 0.14, "lapSyllables": 6, "words": true, "palette": "Low Tide",
                              "customLow": 0x7A5CFF, "customHigh": 0xFFD166,
                              "reach": 34.0, "brightness": 0.85, "energy": 1.0])
        switches = Switches(d)
        // Version 0.1 stored a single on/off "listen" choice.
        motion = d.string(forKey: "motion").flatMap(Motion.init) ?? (d.bool(forKey: "listen") ? .dance : .drift)
        twoColors = d.bool(forKey: "twoColors")
        thickness = d.double(forKey: "thickness")
        display = d.string(forKey: "display") ?? "all"
        palette = d.string(forKey: "palette") ?? "Low Tide"
        customLow = Color(hex: UInt32(truncatingIfNeeded: d.integer(forKey: "customLow")))
        customHigh = Color(hex: UInt32(truncatingIfNeeded: d.integer(forKey: "customHigh")))
        speed = d.double(forKey: "speed")
        lapSyllables = max(1, d.integer(forKey: "lapSyllables"))
        words = d.bool(forKey: "words")
        timing = d.double(forKey: "timing")
        clockwise = d.bool(forKey: "clockwise")
        reach = d.double(forKey: "reach")
        brightness = d.double(forKey: "brightness")
        energy = d.double(forKey: "energy")
    }

    var colors: (Color, Color) {
        let c = pair
        return twoColors ? c : (c.0, c.0)
    }

    /// Changes one color of the pair in use, turning it into the custom pair.
    func customize(first: Color? = nil, second: Color? = nil) {
        let now = pair
        customLow = first ?? now.0; customHigh = second ?? now.1
        if palette != "Custom" { palette = "Custom" }
    }

    var pair: (Color, Color) {
        if isAuto { return sceneColors ?? coverColors ?? (Palette.all[0].low, Palette.all[0].high) }       // until there is a cover
        if let p = Palette.all.first(where: { $0.id == palette }) { return (p.low, p.high) }
        return (customLow, customHigh)
    }

    var isRGB: Bool { palette == Palette.rgb }
    var isAuto: Bool { palette == Palette.auto }
    /// The playing cover's two colors. Never stored; the next song brings its own.
    @Published var coverColors: (Color, Color)?
    /// The colors of a full-screen scene while one fills the screen, so the light around it belongs to it. Never stored.
    var sceneColors: (Color, Color)? { scene?.ring }
    @Published var scene: LyricStyle?

    /// Asking macOS takes long enough to hold up a frame, so it is asked in the background when the panel opens.
    func checkLogin() {
        DispatchQueue.global(qos: .userInitiated).async {
            let on = SMAppService.mainApp.status == .enabled
            DispatchQueue.main.async { if on != self.atLogin { self.atLogin = on } }
        }
    }
    var openAtLogin: Bool {
        get { atLogin }
        set {
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { NSLog("Wams login item: \(error)") }
            checkLogin()
        }
    }
}
