import SwiftUI

/// The live preview: the same drawing as on the desktop, and a place to drag the words around.
struct LyricsView: View {
    let settings: Settings
    @ObservedObject var switches: Switches
    let app: AppController
    @State private var dragFrom: CGPoint?

    /// Original words for the preview when no song is playing.
    static let sample: Lyrics = {
        var t = 0.6, lines: [Line] = []
        for text in ["Low tide and the lights come home", "every little wave knows your name", "hold on, hold on until the morning"] {
            var l = Line(start: t)
            for w in text.split(separator: " ") { l.words.append(Word(text: String(w), start: t)); t += 0.2 + Double(w.count) * 0.055 }
            l.end = t; t += 0.7; lines.append(l)
        }
        return Lyrics(lines: lines)!
    }()

    var body: some View {
        GeometryReader { g in
            LyricsSurfaceView(app: app, paused: !switches.lyricsOn)
            .overlay(Color.clear
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2).onChanged { d in
                let from = dragFrom ?? CGPoint(x: settings.lyricX, y: settings.lyricY); dragFrom = from
                func snap(_ v: Double) -> Double { abs(v - 0.5) < 0.025 ? 0.5 : min(max(v, 0.08), 0.94) }
                settings.lyricX = snap(from.x + d.translation.width / g.size.width)
                settings.lyricY = snap(from.y + d.translation.height / g.size.height)
            }.onEnded { _ in dragFrom = nil }))
        }
        .opacity(switches.lyricsOn ? 1 : 0.35)
        .accessibilityLabel("Lyrics preview. Drag to move the lyrics.")
    }
}

/// A click-through window that carries the lyrics on one display.
final class LyricsWindow: NSPanel {
    let displayID: String
    private(set) var shown = false

    private let surface: LyricsSurface

    init(screen: NSScreen, app: AppController) {
        surface = LyricsSurface(app: app, place: .desktop)
        displayID = screen.tideID
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
        level = .screenSaver; alphaValue = 0
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        surface.frame = NSRect(origin: .zero, size: screen.frame.size)
        contentView = surface
        setFrame(screen.frame, display: false)
    }

    func finish() { surface.stop(); close() }

    func show(_ on: Bool, locked: Bool) {
        guard on != shown else { return }
        shown = on
        if on { surface.locked = locked; surface.isPaused = false }
        if on { orderFrontRegardless(); if locked { LockSpace.add(self) } }
        NSAnimationContext.runAnimationGroup({ $0.duration = on ? 0.45 : 0.3; $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1); animator().alphaValue = on ? 1 : 0 }) { [weak self] in
            if let self, !self.shown { self.surface.isPaused = true; self.orderOut(nil) }
        }
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// macOS has no public way to draw over the lock screen. This uses the window server's own layers, which Apple doesn't
/// document and may change; if they are ever missing, nothing is shown there. It only draws: it can't unlock or read anything.
enum LockSpace {
    private typealias Main = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private static let ready: (cid: Int32, space: Int32, add: Add)? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func find<T>(_ name: String, _ t: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: t) } }
        guard let main = find("SLSMainConnectionID", Main.self), let create = find("SLSSpaceCreate", Create.self),
              let level = find("SLSSpaceSetAbsoluteLevel", Level.self), let show = find("SLSShowSpaces", Show.self),
              let add = find("SLSSpaceAddWindowsAndRemoveFromSpaces", Add.self) else { return nil }
        let cid = main(), space = create(cid, 1, 0)
        guard space != 0 else { return nil }
        _ = level(cid, space, 400)               // just above the lock screen's picture
        _ = show(cid, [NSNumber(value: space)] as CFArray)
        return (cid, space, add)
    }()
    static var works: Bool { ready != nil }

    @discardableResult static func add(_ w: NSWindow) -> Bool {
        guard let r = ready, w.windowNumber > 0 else { return false }
        let result = r.add(r.cid, r.space, [NSNumber(value: w.windowNumber)] as CFArray, 7)
        beatLog.notice("lock screen window added, result \(result, privacy: .public)")
        return true
    }
}
