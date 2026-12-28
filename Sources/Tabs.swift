import SwiftUI

/// Tabs that are built once and then kept, each in a view of its own. Changing tab hides one and fades in another, which the
/// graphics chip does alone. Building a tab, or animating its height, makes macOS measure every control in it again on each frame.
struct Tabs: NSViewRepresentable {
    let names: [String], shown: String
    /// Takes all the room there is, instead of being as tall as the tab on show.
    var fills = false
    /// Asked once per tab. What it returns has to watch for changes itself.
    let page: (String) -> AnyView

    func makeNSView(context: Context) -> TabStack { TabStack(names, page, fills: fills) }
    func updateNSView(_ v: TabStack, context: Context) { v.show(shown) }
    func sizeThatFits(_ p: ProposedViewSize, nsView v: TabStack, context: Context) -> CGSize? {
        fills ? p.replacingUnspecifiedDimensions() : CGSize(width: p.width ?? v.tall.width, height: v.tall.height)
    }
}

final class TabStack: NSView {
    private final class Page: NSHostingView<AnyView> {
        var resized: () -> Void = {}
        override func invalidateIntrinsicContentSize() { super.invalidateIntrinsicContentSize(); resized() }
        // The stack is already clear of the window's edges.
        override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }
    }
    private let names: [String], make: (String) -> AnyView, fills: Bool
    private var pages: [String: Page] = [:], shown = ""
    override var isFlipped: Bool { true }

    init(_ names: [String], _ make: @escaping (String) -> AnyView, fills: Bool) {
        self.names = names; self.make = make; self.fills = fills
        super.init(frame: .zero); wantsLayer = true
    }
    required init?(coder: NSCoder) { nil }

    var tall: CGSize { pages[shown]?.fittingSize ?? .zero }
    override var intrinsicContentSize: NSSize { fills ? NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) : tall }

    private func page(_ name: String) -> Page {
        if let p = pages[name] { return p }
        let p = Page(rootView: make(name))
        p.sizingOptions = fills ? [] : .intrinsicContentSize
        p.resized = { [weak self] in if let self, !self.fills, self.shown == name { self.invalidateIntrinsicContentSize(); self.needsLayout = true } }
        p.wantsLayer = true; p.isHidden = true
        pages[name] = p; addSubview(p); fit(p)
        return p
    }
    private func fit(_ p: Page) {
        let r = fills ? bounds : NSRect(x: 0, y: 0, width: bounds.width, height: p.fittingSize.height)
        if p.frame != r { p.frame = r }
    }
    override func layout() { super.layout(); if let p = pages[shown] { fit(p) } }

    func show(_ name: String) {
        guard name != shown else { return }
        let old = pages[shown], new = page(name); shown = name
        fit(new); new.isHidden = false; new.layer?.removeAnimation(forKey: "tab")
        if !fills { invalidateIntrinsicContentSize() }
        guard let old, window != nil else { old?.isHidden = true; return }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // The old tab is nearly gone before the new one is clear, so their words never cross.
        old.layer?.add(Self.fade(from: 1, to: 0, 0.1, after: 0, by: 0), forKey: "tab")
        new.layer?.add(Self.fade(from: 0, to: 1, 0.22, after: 0.05, by: still ? 0 : 6), forKey: "tab")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self, weak old] in
            guard let self, let old, self.pages[self.shown] !== old else { return }
            old.isHidden = true; old.layer?.removeAnimation(forKey: "tab")
        }
    }
    private static func fade(from: Double, to: Double, _ time: Double, after: Double, by: Double) -> CAAnimation {
        let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = from; a.toValue = to
        let m = CABasicAnimation(keyPath: "transform.translation.y"); m.fromValue = by; m.toValue = 0
        let g = CAAnimationGroup(); g.animations = by == 0 ? [a] : [a, m]
        g.duration = time; g.beginTime = after == 0 ? 0 : CACurrentMediaTime() + after
        g.timingFunction = CAMediaTimingFunction(name: .easeOut); g.fillMode = .both; g.isRemovedOnCompletion = to == 1
        return g
    }

    /// The other tabs are got ready one by one just after opening, so the first visit is as quick as the rest.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        for (i, n) in names.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + Double(i) * 0.3) { [weak self] in
                guard let self, self.window != nil, self.pages[n] == nil else { return }
                self.page(n).layoutSubtreeIfNeeded()
            }
        }
    }
}
