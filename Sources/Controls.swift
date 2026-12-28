import SwiftUI

/// The parts of the settings that the panel and the lyrics window share, so a choice looks and works the same in both.
/// Made-up words in the chosen style, font, size and color, moving all the time, so every change shows at once.
struct TextPreview: View {
    let app: AppController, style: LyricStyle
    @ObservedObject var covers: CoverFinder
    var body: some View {
        let c = covers.latest?.art?.tone ?? SIMD4(0.5, 0.6, 0.9, 1), tone = Color(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
        LyricsSurfaceView(app: app, place: .sample(style)).id(style).allowsHitTesting(false).frame(height: 160)
            .background(LinearGradient(colors: [tone.opacity(0.26), tone.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .background(Color(hex: 0x15171D)).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel("Preview of the text")
    }
}

struct TextControls: View {
    @ObservedObject var settings: Settings
    let app: AppController
    var preview = true
    @Binding var style: LyricStyle
    private var ownColors: Bool { style.hint.contains("own colors") }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if preview { TextPreview(app: app, style: style, covers: app.covers) }
            rows
        }
    }

    private var rows: some View {
        Grid(alignment: .leading, verticalSpacing: 10) {
            GridRow {
                Text("Style")
                Picker("Style", selection: $style) { ForEach(LyricStyle.groups, id: \.name) { g in Section(g.name) { ForEach(g.styles, id: \.self) { Text($0.rawValue).tag($0) } } } }.labelsHidden()
            }
            GridRow {
                Color.clear.frame(width: 0, height: 0)
                Text(style.hint + (style.film ? " It has its own font and size." : "")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            GridRow {
                Text("Font")
                Picker("Font", selection: $settings.lyricFont) { ForEach(LyricLook.fonts, id: \.self) { Text($0).tag($0) } }.labelsHidden()
            }.disabled(style.film)
            GridRow {
                Text("Size")
                HStack(spacing: 8) {
                    Text("A").font(.system(size: 11, weight: .medium)); Slider(value: $settings.lyricSize, in: 24...120).accessibilityLabel("Size"); Text("A").font(.system(size: 18, weight: .medium))
                }
            }.disabled(style.film)
            GridRow {
                Text("Color")
                Picker("Color", selection: $settings.lyricColor) { Text("From the album cover").tag("Cover"); Text("Same as the light").tag("Light"); Text("My own colors").tag("Custom") }.labelsHidden()
            }.disabled(ownColors)
            if settings.lyricColor == "Custom", !ownColors {
                GridRow {
                    Color.clear.frame(width: 0, height: 0)
                    HStack { ColorPicker("Text", selection: $settings.lyricText, supportsOpacity: false); Spacer(); ColorPicker("Sung", selection: $settings.lyricHighlight, supportsOpacity: false) }
                }
            }
        }
    }
}

/// The text on the lock screen. A moving scene writes the words its own way, so there is nothing to set for it.
struct LockText: View {
    @ObservedObject var settings: Settings
    let app: AppController
    var preview = true
    var body: some View {
        if let s = LyricStyle(rawValue: settings.lockBack), s.film {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(s.rawValue) writes the lyrics into the scene, so it has no text settings.").fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
                Button("Use the album cover instead") { settings.lockBack = "Cover" }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                TextControls(settings: settings, app: app, preview: preview, style: $settings.lyricStyle)
                Toggle("Show the cover beside the lyrics", isOn: $settings.lockCover)
            }
        }
    }
}

/// What can fill the lock screen, as small moving pictures.
struct LockBackgrounds: View {
    @ObservedObject var settings: Settings
    let app: AppController
    @ObservedObject var covers: CoverFinder
    @Namespace private var ring
    static func title(_ s: String) -> String { s == "Cover" ? "Album cover" : s == "None" ? "My wallpaper" : s }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(LyricScreen.backs + ["None"], id: \.self, content: tile)
        }.animation(Motions.glide, value: settings.lockBack)
    }

    private func tile(_ s: String) -> some View {
        let on = settings.lockBack == s, shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { settings.lockBack = s } label: {
            VStack(spacing: 6) {
                Color(hex: 0x1D2130).aspectRatio(1.5, contentMode: .fit)
                    .overlay {
                        if let st = LyricStyle(rawValue: s) { LyricsSurfaceView(app: app, place: .tile(st)).allowsHitTesting(false) }
                        else if s == "Cover", let a = covers.latest?.art { Image(decorative: a.image, scale: 1).resizable().scaledToFill() }
                        else { Image(systemName: s == "Cover" ? "music.note" : "desktopcomputer").font(.system(size: 18)).foregroundStyle(.white.opacity(0.65)) }
                    }
                    .clipShape(shape)
                    .overlay { if on { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary, lineWidth: 2).padding(-3).matchedGeometryEffect(id: "chosen", in: ring) } }
                Text(Self.title(s)).font(.system(size: 11, weight: on ? .semibold : .regular)).foregroundStyle(on ? .primary : .secondary).lineLimit(1)
            }.contentShape(Rectangle())
        }.buttonStyle(Press()).accessibilityLabel(Self.title(s)).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct LockControls: View {
    @ObservedObject var settings: Settings
    @ObservedObject var switches: Switches
    let app: AppController
    var inWindow = false             // the window shows the lock screen beside these

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shows the light and lyrics while your Mac is locked. The background clears when you click or press a key to sign in.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .help("macOS has no official way to do this, so an update could stop it working.")
            VStack(alignment: .leading, spacing: 10) {
                Text("Background").font(.headline)
                LockBackgrounds(settings: settings, app: app, covers: app.covers)
            }.plate()
            VStack(alignment: .leading, spacing: 10) {
                Text("Text").font(.headline)
                LockText(settings: settings, app: app, preview: !inWindow)
            }.plate()
            if !inWindow { Button { settings.screenLayout = "Lock"; app.openScreen() } label: { Label("Preview in the lyrics window", systemImage: "lock").frame(maxWidth: .infinity) }.controlSize(.large) }
        }
        .disabled(!switches.lockScreen).opacity(switches.lockScreen ? 1 : 0.5)
        .animation(Motions.glide, value: settings.lockBack).animation(Motions.glide, value: settings.lyricColor)
    }
}

struct LyricsControls: View {
    @ObservedObject var settings: Settings
    @ObservedObject var app: AppController
    var inWindow = false
    @State private var more = false

    private var desktop: Bool { settings.lyricPlace != "window" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !app.player.linked { Button("Link Spotify or Music") { app.player.link() }.controlSize(.large) }
            NoteLine(notes: app.notes, line: \.lyrics).lineLimit(2, reservesSpace: true)
            VStack(alignment: .leading, spacing: 10) {
                Text("Where").font(.headline)
                Picker("Where", selection: $settings.lyricPlace) { Text("Window").tag("window"); Text("Desktop").tag("desktop"); Text("Both").tag("both") }.pickerStyle(.segmented).labelsHidden()
                if desktop {
                    if !inWindow {
                        LyricsView(settings: settings, switches: settings.switches, app: app).frame(height: 158)
                            .background(LinearGradient(colors: [Color(hex: 0x141A2B), Color(hex: 0x2B3A5C)], startPoint: .top, endPoint: .bottom))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    Picker("Position", selection: Binding(get: { settings.lyricSpot }, set: { settings.lyricSpot = $0 })) { ForEach(["Top", "Middle", "Bottom"], id: \.self) { Text($0).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().help("Or drag the lyrics in the preview")
                    DisplayPicker(chosen: $settings.lyricDisplay)
                }
            }.plate()
            VStack(alignment: .leading, spacing: 10) {
                Text("Text").font(.headline)
                TextControls(settings: settings, app: app, preview: !inWindow, style: $settings.screenStyle)     // the window shows it large beside them
            }.plate()
            VStack(alignment: .leading, spacing: 10) {
                Button { more.toggle() } label: {
                    HStack { Text("More").font(.headline); Spacer(); Image(systemName: "chevron.right").font(.caption.bold()).rotationEffect(.degrees(more ? 90 : 0)) }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(more ? "Open" : "Closed")
                if more { extras }
            }.plate()
        }
        .animation(Motions.glide, value: more).animation(Motions.glide, value: settings.lyricPlace)
        .animation(Motions.glide, value: settings.lyricColor).animation(Motions.glide, value: settings.screenStyle)
    }

    @ViewBuilder private var extras: some View {
        Grid(alignment: .leading, verticalSpacing: 10) {
            GridRow {
                Text("Timing")
                HStack(spacing: 6) {
                    Slider(value: $settings.lyricTiming, in: -1000...1000).accessibilityLabel("Timing")
                    Text("\(Int(settings.lyricTiming)) ms").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 54, alignment: .trailing)
                }
            }.help("Left if the words are late, right if they are early")
            GridRow {
                Text("Lyrics in")
                Picker("Lyrics in", selection: $settings.lyricScript) { ForEach(Script.choices, id: \.self) { Text($0).tag($0) } }.labelsHidden()
            }.help("For songs that come in several languages. If this one can't be found, you get what there is.")
            GridRow { Text("Animation speed"); Slider(value: $settings.lyricSpeed, in: 0.5...2).accessibilityLabel("Animation speed") }
            if [.kinetic, .stars].contains(settings.screenStyle) {
                GridRow {
                    Text("Words arrive")
                    Picker("Words arrive", selection: $settings.lyricEffect) { ForEach(WordEffect.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden()
                }
            }
            if desktop { GridRow { Text("Shade behind"); Slider(value: $settings.lyricBackdrop, in: 0...0.9).accessibilityLabel("Shade behind the words") } }
        }
        Toggle("Light swells with each line", isOn: $settings.lyricSwell)
    }
}

struct DisplayPicker: View {
    @Binding var chosen: String
    var body: some View {
        Picker("Show on", selection: $chosen) {
            Text("All displays").tag("all")
            ForEach(NSScreen.screens, id: \.tideID) { Text($0.localizedName).tag($0.tideID) }
            if chosen != "all", !NSScreen.screens.contains(where: { $0.tideID == chosen }) { Text("Unplugged display").tag(chosen) }
        }
    }
}

/// The lock screen in small, in the shape of this display and drawn by the same code, with sample words when nothing is playing.
struct LockPreview: View {
    @ObservedObject var settings: Settings
    @ObservedObject var switches: Switches
    let app: AppController
    @State private var wallpaper: NSImage?

    var body: some View {
        let s = NSScreen.main?.frame.size ?? CGSize(width: 16, height: 10), shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 14) {
            LyricsSurfaceView(app: app, paused: !switches.lockScreen, place: .lock)
                .background {
                    ZStack {
                        Color(hex: 0x0C0D11)
                        if settings.lockBack == "None", let w = wallpaper { Color.clear.overlay { Image(nsImage: w).resizable().scaledToFill() } }
                    }
                }
                .aspectRatio(s.width / s.height, contentMode: .fit).clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 1) }
                .accessibilityLabel("Preview of the lock screen")
            Text(switches.lockScreen ? "Your lock screen while music plays" : "Off. Turn on Lock Screen to use this.").font(.callout).foregroundStyle(.secondary)
        }
        .opacity(switches.lockScreen ? 1 : 0.4)
        .task {
            guard let s = NSScreen.main, let u = NSWorkspace.shared.desktopImageURL(for: s) else { return }
            // Pictures in these folders would make macOS ask for permission; the preview isn't worth a question.
            let home = NSHomeDirectory(); guard !["Desktop", "Documents", "Downloads"].contains(where: { u.path.hasPrefix("\(home)/\($0)/") }) else { return }
            wallpaper = await Task.detached {
                guard let f = CGImageSourceCreateWithURL(u as CFURL, nil),
                      let i = CGImageSourceCreateThumbnailAtIndex(f, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1800] as CFDictionary) else { return nil }
                return NSImage(cgImage: i, size: .zero)
            }.value
        }
    }
}
