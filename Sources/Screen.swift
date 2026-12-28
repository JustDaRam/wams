import SwiftUI

extension View {
    /// Apple's own glass where macOS has it, and frosted material before that.
    @ViewBuilder func glass<S: Shape>(_ shape: S, clear: Bool = false) -> some View {
        if #available(macOS 26, *) { glassEffect(clear ? .clear : .regular, in: shape) }
        else { background(.ultraThinMaterial, in: shape).overlay(shape.stroke(.white.opacity(0.16), lineWidth: 0.5)) }
    }
    /// A quiet group of settings.
    func plate() -> some View {
        padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Pieces of glass that sit close together share one container, so they bend the same light.
struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: 6) { content } } else { content }
    }
}

struct GlassButton: View {
    let icon: String, name: String, size: Double, act: () -> Void
    init(_ icon: String, _ name: String, size: Double = 44, act: @escaping () -> Void) { self.icon = icon; self.name = name; self.size = size; self.act = act }
    var body: some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: size * 0.38, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: size, height: size).contentShape(Circle())
        }.buttonStyle(Press()).glass(Circle(), clear: true).help(name).accessibilityLabel(name)
    }
}

/// How far into the song it is. Drag to move.
struct SongBar: View {
    @ObservedObject var player: Player
    var tint: Color = .white
    @State private var dragging: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let length = max(player.track?.length ?? 0, 1), at = min(dragging ?? player.position, length)
            VStack(spacing: 5) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        Capsule().fill(tint).frame(width: g.size.width).offset(x: g.size.width * (at / length - 1))
                    }
                    .clipShape(Capsule()).frame(height: dragging == nil ? 5 : 9).frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { dragging = min(max($0.location.x / g.size.width, 0), 1) * length }
                        .onEnded { _ in if let d = dragging { player.seek(d) }; dragging = nil })
                    .animation(Motions.touch, value: dragging == nil)
                }.frame(height: 14)
                HStack { Text(Self.clock(at)); Spacer(); Text("-" + Self.clock(length - at)) }
                    .font(.caption.weight(.medium).monospacedDigit()).foregroundStyle(.white.opacity(0.65))
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Position in song").accessibilityValue(Self.clock(at))
            .accessibilityAdjustableAction { player.seek(min(max(player.position + ($0 == .increment ? 10 : -10), 0), length)) }
        }
    }
    static func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(max(s, 0)) / 60, Int(max(s, 0)) % 60) }
}

/// Whether the lyrics window has a white scene behind the words, so its own text can turn dark.
final class Paper: ObservableObject { @Published var light = false }

/// The lyrics in a window of their own: the cover filling it, the cover beside the words, or what the lock screen shows.
struct LyricScreen: View {
    @ObservedObject var settings: Settings
    let app: AppController
    @ObservedObject var words: LyricsFollower
    @ObservedObject var player: Player
    @ObservedObject var covers: CoverFinder
    @ObservedObject var paper: Paper
    @State private var awake = true
    @State private var moved = Date()
    let close: () -> Void, full: () -> Void

    init(settings: Settings, app: AppController, close: @escaping () -> Void = {}, full: @escaping () -> Void = {}, gallery: Bool = false) {
        self.settings = settings; self.app = app; player = app.player; words = app.words; covers = app.covers; paper = app.paper; self.close = close; self.full = full; _gallery = State(initialValue: gallery)
    }

    private var art: Cover.Art? { covers.latest?.art }
    private var tone: Color { let c = art?.tone ?? SIMD4(1, 1, 1, 1); return Color(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }
    private var filled: Bool { settings.screenLayout != "Side" }
    private var posed: Bool { settings.screenLayout == "Lock" }
    private var busy: Bool { awake || texting || player.track?.playing != true }

    @State private var gallery: Bool
    @State private var texting = false          // the text settings are open
    @Namespace private var pill
    @State private var called: Called?       // the style just stepped to, named for a moment
    @State private var ready = false             // the first look eases in

    var body: some View {
        GeometryReader { g in
            ZStack {
                if player.track == nil { ground(g.size); waiting.transition(.swap) } else { stage(g.size).transition(.opacity) }
            }
            .frame(width: g.size.width, height: g.size.height)
            .overlay { if gallery { StyleGallery(settings: settings, app: app, tone: tone) { withAnimation(Motions.glide) { gallery = false } }.transition(.opacity) } }
            .overlay(alignment: .topLeading) { if let c = called, !gallery { label(c).padding(.leading, 20).padding(.top, 62).transition(.swap) } }
            .overlay(alignment: .topTrailing) { if busy || gallery { options.padding(16).transition(.opacity) } }
        }
        .foregroundStyle(.white)
        .background(keys)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .frame(minWidth: 720, minHeight: 460)
        .onContinuousHover { _ in moved = Date(); if !awake { awake = true } }
        .onAppear { withAnimation(Motions.sweep) { ready = true } }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.5))
                if awake, !gallery, !texting, Date().timeIntervalSince(moved) > 3 { awake = false; NSCursor.setHiddenUntilMouseMoves(true) }
            }
        }
        .animation(Motions.glide, value: busy)
        .animation(Motions.melt, value: covers.latest?.key)
        .animation(Motions.glide, value: player.track?.key)
        .animation(Motions.sweep, value: player.track?.playing)
        .animation(Motions.sweep, value: settings.screenLayout)
        .animation(Motions.melt, value: words.state)
        .task(id: called) {
            guard called != nil, (try? await Task.sleep(for: .seconds(1.6))) != nil else { return }
            withAnimation(Motions.glide) { called = nil }
        }
    }

    private struct Called: Hashable { var name: String, at: Int, of: Int }
    private func label(_ c: Called) -> some View {
        HStack(spacing: 8) {
            Text(c.name).font(.system(size: 14, weight: .semibold)); Text("\(c.at) of \(c.of)").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).monospacedDigit()
        }.padding(.horizontal, 16).frame(height: 36).glass(Capsule(), clear: true).id(c)
    }
    /// The next style in the gallery's order, full size.
    private func step(_ by: Int) {
        if posed {
            let all = Self.backs, i = ((all.firstIndex(of: settings.lockBack) ?? 0) + by + all.count) % all.count
            withAnimation(Motions.glide) { settings.lockBack = all[i]; called = Called(name: all[i] == "Cover" ? "Album cover" : all[i], at: i + 1, of: all.count) }
            return
        }
        let all = LyricStyle.groups.flatMap(\.styles), i = all.firstIndex(of: settings.screenStyle) ?? 0
        withAnimation(Motions.glide) { let j = (i + by + all.count) % all.count; settings.screenStyle = all[j]; called = Called(name: all[j].rawValue, at: j + 1, of: all.count) }
    }
    /// What can fill the lock screen, the cover first.
    static let backs = ["Cover"] + LyricStyle.allCases.filter(\.film).map(\.rawValue)

    private func ground(_ s: CGSize) -> some View {
        ZStack {
            Color(hex: 0x0C0D11)
            LinearGradient(colors: [tone.opacity(0.34), tone.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing).opacity(art == nil ? 0 : 1)
        }
    }

    /// Both layouts are the same pieces in other places, so switching is one movement: the cover grows out of its square
    /// until it fills the window, while the words and controls glide to where they belong.
    private func stage(_ s: CGSize) -> some View {
        let small = min(s.width * 0.34, s.height * 0.52), resting = player.track?.playing == true ? 1 : 0.93
        let left = s.width * 0.22, top = max((s.height - small - 200) / 2, 44) + small / 2
        let big = max(s.height, s.width * 0.78), side = filled ? big : small * resting
        let frame = filled ? s : CGSize(width: side, height: side), round = filled ? 0 : 14.0
        let bar = filled ? min(s.width * 0.5, 460) : small, low = top + small / 2 + 24 + 85
        return ZStack {
            ground(s)
            ZStack {
                if let a = art {
                    // The wide picture carries the soft sides; the plain one keeps the small square crisp to its edges.
                    ZStack {
                        Image(decorative: a.wide, scale: 1).resizable().interpolation(.high).frame(width: side * 3, height: side)
                        Image(decorative: a.image, scale: 1).resizable().interpolation(.high).frame(width: side, height: side).opacity(filled ? 0 : 1)
                    }.frame(width: frame.width, height: frame.height).id(covers.latest?.key).transition(.opacity)
                } else if !filled {
                    ZStack { Color.white.opacity(0.08); Image(systemName: "music.note").font(.system(size: small * 0.3)).foregroundStyle(.white.opacity(0.4)) }
                }
                // Enough shade for white words, and more at the bottom for the controls.
                Group {
                    Color.black.opacity(words.lyrics == nil ? 0.05 : 0.38)
                    LinearGradient(stops: [.init(color: .black.opacity(0.2), location: 0), .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.7), location: 1)], startPoint: .top, endPoint: .bottom)
                }.opacity(filled ? 1 : 0)
            }
            .frame(width: frame.width, height: frame.height).clipShape(RoundedRectangle(cornerRadius: round, style: .continuous))
            .shadow(color: .black.opacity(filled ? 0 : 0.45), radius: 28, y: 14)
            .scaleEffect(ready ? 1 : 1.04)
            .position(x: filled ? s.width / 2 : left, y: filled ? s.height / 2 : top)

            let area = CGRect(x: filled ? 0 : s.width * 0.44, y: filled ? 36 : 0, width: filled ? s.width : s.width * 0.56, height: filled ? s.height - 200 : s.height)
            LyricsSurfaceView(app: app, paused: gallery, place: .screen).frame(width: s.width, height: s.height)
            // On a white scene the buttons get some shade of their own, only while they are up.
            if paper.light, filled { LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .clear, location: 0.16), .init(color: .clear, location: 0.68), .init(color: .black.opacity(0.62), location: 0.9)], startPoint: .top, endPoint: .bottom).opacity(busy ? 1 : 0).allowsHitTesting(false) }
            if words.lyrics == nil, !filled {
                Text(words.state == .looking ? "Finding the words" : "No timed lyrics for this song").font(.title2.weight(.semibold)).foregroundStyle(.white.opacity(0.45))
                    .id(words.state).transition(.swap).position(x: area.midX, y: area.midY)
            }

            VStack(alignment: filled ? .center : .leading, spacing: 14) {
                if !posed { names }
                if busy || !filled {
                    SongBar(player: player, tint: tone).transition(.clear)
                    transport.frame(maxWidth: .infinity).transition(.clear)
                }
            }
            .frame(width: bar, height: 170, alignment: filled ? .bottom : .topLeading)
            .position(x: filled ? s.width / 2 : left, y: filled ? s.height - 107 : low)
        }
    }

    private var dark: Bool { paper.light && filled && !busy }
    private var names: some View {
        VStack(alignment: filled ? .center : .leading, spacing: 3) {
            Text(player.track?.title ?? "").font(.system(size: 20, weight: .bold)).lineLimit(1).id(player.track?.title).transition(.swap)
            Text(player.track?.artist ?? "").font(.system(size: 15, weight: .medium)).foregroundStyle(dark ? Color.black.opacity(0.6) : tone).lineLimit(1).id(player.track?.artist).transition(.swap)
        }.foregroundStyle(dark ? Color.black : .white).shadow(color: .black.opacity(filled && !dark ? 0.5 : 0), radius: 6, y: 1)
    }

    private var transport: some View {
        GlassGroup {
            HStack(spacing: 14) {
                GlassButton("backward.fill", "Previous song", act: player.previous)
                GlassButton(player.track?.playing == true ? "pause.fill" : "play.fill", player.track?.playing == true ? "Pause" : "Play", size: 56, act: player.toggle)
                GlassButton("forward.fill", "Next song", act: player.next)
            }
        }
    }

    /// Which view, what it looks like, and full screen: each says what it is.
    private var options: some View {
        GlassGroup {
            HStack(spacing: 10) {
                if gallery {
                    named("xmark", "Close") { withAnimation(Motions.glide) { gallery = false } }
                } else {
                    HStack(spacing: 2) { view("Cover", "Full cover"); view("Side", "Side by side"); view("Lock", "Lock screen") }
                        .padding(3).glass(Capsule(), clear: true).accessibilityElement(children: .contain).accessibilityLabel("View")
                    if posed { backgrounds } else { named("square.grid.2x2", "Style") { withAnimation(Motions.glide) { gallery = true } } }
                    named("textformat.size", "Text") { texting.toggle() }
                        .popover(isPresented: $texting, arrowEdge: .bottom) { text }
                }
                GlassButton("arrow.up.left.and.arrow.down.right", "Full screen", size: 36, act: full)
            }
        }
    }

    private func view(_ layout: String, _ name: String) -> some View {
        let on = settings.screenLayout == layout
        return Button { settings.screenLayout = layout } label: {
            Text(name).font(.system(size: 13, weight: on ? .semibold : .medium)).foregroundStyle(.white.opacity(on ? 1 : 0.75)).padding(.horizontal, 12).frame(height: 30)
                .background { if on { Capsule().fill(.white.opacity(0.24)).matchedGeometryEffect(id: "view", in: pill) } }.contentShape(Capsule())
        }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func tag(_ icon: String, _ name: String) -> some View {
        HStack(spacing: 6) { Image(systemName: icon); Text(name) }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 36).contentShape(Capsule())
    }
    private func named(_ icon: String, _ name: String, act: @escaping () -> Void) -> some View {
        Button(action: act) { tag(icon, name) }.buttonStyle(Press()).glass(Capsule(), clear: true)
    }

    /// The text of the view that is showing: the lock screen has its own style, the other two share one.
    private var text: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(posed ? "Lock screen text" : "Lyrics text").font(.headline)
            if posed { LockText(settings: settings, app: app) } else { TextControls(settings: settings, app: app, style: $settings.screenStyle) }
        }.padding(16).frame(width: 320).foregroundStyle(.primary)
    }

    /// The same choice as in the panel, so this doubles as a preview of the real lock screen.
    private var backgrounds: some View {
        Menu {
            Picker("Background", selection: $settings.lockBack) { ForEach(Self.backs, id: \.self) { Text(LockBackgrounds.title($0)).tag($0) } }.pickerStyle(.inline)
        } label: { tag("photo", "Background") }
            .menuStyle(.button).buttonStyle(Press()).menuIndicator(.hidden).fixedSize().glass(Capsule(), clear: true)
    }

    private var waiting: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note").font(.system(size: 44, weight: .medium)).foregroundStyle(.white.opacity(0.5))
            Text(player.linked ? (player.note.isEmpty ? "Looking for your music." : player.note) : "Link your player to see its cover and lyrics here.").font(.title3)
            if !player.linked { Button("Link Spotify or Music") { player.link() }.controlSize(.large) }
        }
    }

    /// Always there, so the keys work while the buttons are hidden.
    private var keys: some View {
        Group {
            Button("Play or pause", action: player.toggle).keyboardShortcut(.space, modifiers: [])
            Button("Next", action: player.next).keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous", action: player.previous).keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Next style") { step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Previous style") { step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            if gallery { Button("Close the styles") { withAnimation(Motions.glide) { gallery = false } }.keyboardShortcut(.escape, modifiers: []) }
            Button("Full screen", action: full).keyboardShortcut("f", modifiers: [.command, .control])
            Button("Close", action: close).keyboardShortcut("w", modifiers: .command)
        }.opacity(0).accessibilityHidden(true)
    }
}
