import SwiftUI

struct ControlPanel: View {
    let settings: Settings
    let app: AppController
    var inWindow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(settings: settings, switches: settings.switches, app: app).padding([.horizontal, .top], 16).padding(.bottom, 12)
            PanelTabs(settings: settings, switches: settings.switches, app: app, inWindow: inWindow)
        }
        .frame(width: 336)
    }
}

private struct PanelHeader: View {
    let settings: Settings
    @ObservedObject var switches: Switches
    let app: AppController
    private var lock: Bool { switches.section == "Lock" }
    private var lyrics: Bool { switches.section == "Lyrics" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Wams").font(.title.bold()).foregroundStyle(.white)
                    .shadow(color: .white.opacity(0.75), radius: 4).shadow(color: .white.opacity(0.5), radius: 13)
                Spacer()
                Toggle(switches.section, isOn: lock ? $switches.lockScreen : lyrics ? $switches.lyricsOn : $switches.on).toggleStyle(.switch).labelsHidden()
                    .accessibilityLabel(lock ? "Lock screen on" : lyrics ? "Lyrics on" : "Light on")
            }

            Button { if settings.screenLayout == "Lock" { settings.screenLayout = "Cover" }; app.openScreen() } label: { Label("Open the lyrics window", systemImage: "macwindow").frame(maxWidth: .infinity) }.controlSize(.large)

            Picker("Section", selection: $switches.section) {
                Text("Light").tag("Light"); Text("Lyrics").tag("Lyrics"); Text("Lock Screen").tag("Lock")
            }.pickerStyle(.segmented).labelsHidden()
        }
    }
}

private struct PanelTabs: View {
    let settings: Settings
    @ObservedObject var switches: Switches
    let app: AppController, inWindow: Bool

    var body: some View {
        Tabs(names: ["Light", "Lyrics", "Lock"], shown: switches.section, fills: inWindow) { [settings, app, inWindow] name in
            let page = VStack(alignment: .leading, spacing: 12) {
                switch name {
                case "Lock": LockControls(settings: settings, switches: settings.switches, app: app, inWindow: inWindow)
                case "Lyrics": LyricsControls(settings: settings, app: app, inWindow: inWindow)
                default: LightControls(settings: settings, app: app, inWindow: inWindow)
                }
                PanelFooter(settings: settings, app: app, inWindow: inWindow)
            }.padding([.horizontal, .bottom], 16).frame(width: 336)
            // In the window the name and tabs stay put while the settings scroll beneath them.
            return inWindow ? AnyView(ScrollView { page }.scrollIndicators(.never)) : AnyView(page)
        }
    }
}

private struct PanelFooter: View {
    @ObservedObject var settings: Settings
    let app: AppController, inWindow: Bool
    var body: some View {
        Toggle("Open at login", isOn: Binding(get: { settings.openAtLogin }, set: { settings.openAtLogin = $0 })).padding(.horizontal, 12)
        UpdateRow(updates: app.updates)
        if !inWindow {
            HStack {
                Button("Open Wams") { app.openWindow() }
                Spacer()
                Button("Quit Wams") { NSApp.terminate(nil) }
            }
        }
    }
}

struct LightControls: View {
    @ObservedObject var settings: Settings
    @ObservedObject var app: AppController
    var inWindow = false
    @Namespace private var spots

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Motion", selection: $settings.motion) {
                    ForEach(Motion.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                StatusView(notes: app.notes, app: app)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Color").font(.headline)
                    Spacer()
                    Toggle("Two colors", isOn: $settings.twoColors).toggleStyle(.switch).controlSize(.mini)
                        .disabled(settings.isRGB)
                }
                HStack(spacing: 8) {
                    autoSwatch
                    ForEach(Palette.all) { p in swatch(p.id, p.low, p.high) }
                    swatch("Custom", settings.customLow, settings.customHigh)
                    swatch(Palette.rgb, stride(from: 0.0, through: 1, by: 1.0 / 12).map {
                        let c = Palette.rainbow($0)
                        return Color(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
                    }, across: true)
                }
                HStack {
                    Text(caption).font(.caption).foregroundStyle(.secondary).contentTransition(.opacity)
                    Spacer()
                    if settings.isAuto, !app.player.linked { Button("Link Spotify or Music") { app.player.link() }.controlSize(.small) }
                    if settings.palette == "Custom" {
                        ColorPicker("First", selection: $settings.customLow, supportsOpacity: false)
                        if settings.twoColors {
                            ColorPicker("Second", selection: $settings.customHigh, supportsOpacity: false)
                        }
                    }
                }.frame(height: 24)
                if inWindow { TideWheel(settings: settings).opacity(settings.isRGB ? 0.45 : 1) }
            }.plate()

            Grid(alignment: .leading, verticalSpacing: 8) {
                if settings.motion == .dance {
                    GridRow {
                        Text("One lap")
                        Picker("One lap", selection: $settings.lapSyllables) {
                            ForEach([3, 4, 6, 8, 12, 24], id: \.self) { Text(settings.words ? "\($0) words" : "\($0) syllables").tag($0) }
                        }.labelsHidden()
                    }
                } else {
                    slider("Speed", $settings.speed, 0...0.4)
                        .disabled(settings.motion == .still)
                }
                GridRow {
                    Text("Direction")
                    Picker("Direction", selection: $settings.clockwise) {
                        Text("Counterclockwise").tag(false)
                        Text("Clockwise").tag(true)
                    }.labelsHidden()
                }
                slider("Thickness", $settings.thickness, 2...24)
                slider("Glow", $settings.reach, 12...80)
                slider("Brightness", $settings.brightness, 0.2...1)
                if settings.motion == .dance {
                    GridRow {
                        Text("Timing")
                        HStack(spacing: 6) {
                            Slider(value: $settings.timing, in: -200...200).accessibilityLabel("Timing")
                            Text("\(Int(settings.timing)) ms").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
                        }
                    }.help("Left if the light is late, right if it is early")
                }
                slider("Energy", $settings.energy, 0.2...1.6)
                    .disabled(settings.motion != .dance)
            }.plate()
            DisplayPicker(chosen: $settings.display).padding(.horizontal, 12)

            if settings.motion == .dance {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Turn with each word", isOn: $settings.words)
                    NoteLine(notes: app.notes, line: \.words).fixedSize(horizontal: false, vertical: true)
                    if settings.words, !app.player.linked { Button("Link Spotify or Music") { app.player.link() }.controlSize(.small) }
                }.plate().help("Sends the song's title, artist and length to LRCLIB, a free lyrics service, to get its word times")
            }
        }
        .animation(Motions.glide, value: settings.motion)
        .animation(Motions.glide, value: settings.palette).animation(Motions.glide, value: settings.twoColors)
        .animation(Motions.glide, value: settings.words)
    }

    private func slider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        GridRow {
            Text(name)
            Slider(value: value, in: range).accessibilityLabel(name)
        }
    }

    private var caption: String {
        guard settings.isAuto else { return settings.palette }
        if !app.player.linked { return "Matches the cover" }
        if settings.sceneColors != nil { return "Automatic: matches the scene on screen" }
        return settings.coverColors == nil ? "Automatic: waiting for an album cover" : "Automatic: matches the album cover"
    }

    /// Shows the playing cover's colors, or a plain tile until there is one.
    private var autoSwatch: some View {
        let c = settings.sceneColors ?? settings.coverColors ?? (Color(white: 0.32), Color(white: 0.45))
        return swatch(Palette.auto, c.0, c.1).overlay { Image(systemName: "music.note").font(.system(size: 14, weight: .bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 2).allowsHitTesting(false) }
            .help("Automatic: takes its colors from the album cover")
    }

    private func swatch(_ name: String, _ low: Color, _ high: Color) -> some View {
        swatch(name, [settings.twoColors ? high : low, low])
    }

    private func swatch(_ name: String, _ colors: [Color], across: Bool = false) -> some View {
        Button { settings.palette = name } label: {
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(colors: colors, startPoint: across ? .leading : .top, endPoint: across ? .trailing : .bottom))
                .frame(maxWidth: 37).frame(height: 34)
                .overlay { if settings.palette == name { RoundedRectangle(cornerRadius: 12).stroke(Color.primary, lineWidth: 2).padding(-4).matchedGeometryEffect(id: "chosen", in: spots) } }
        }
        .buttonStyle(Press()).help(name).accessibilityLabel(name)
        .accessibilityAddTraits(settings.palette == name ? .isSelected : [])
    }
}
