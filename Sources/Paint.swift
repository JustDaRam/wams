import SwiftUI
import MetalKit

/// One rectangle for the graphics chip: a word's picture, a dot, a line or the backdrop.
struct Quad {
    var x = SIMD2<Float>(), y = SIMD2<Float>()   // the rectangle's own axes, full length, in points
    var at = SIMD2<Float>()                      // its center, from the top left
    var size = SIMD2<Float>()                    // its width and height before turning, for rounded corners
    var color = SIMD4<Float>()                   // not yet multiplied by its opacity
    var wipe = SIMD2<Float>(2, 3)                // for words: solid until the first number, gone by the second, from 0 to 1 across
    var corner: Float = 0, picture: Float = 0    // picture: 1 letters, 2 a soft copy, 3 a photograph, 4 glass
    var clip: Float = 0                          // 80 bytes in all, which must match the shader's Q
}

/// A word drawn once and kept: its letters, and two soft copies for shadow and glow. Moving a picture is nearly free;
/// drawing letters afresh sixty times a second is not.
final class Ink {
    enum Kind: Int { case letters, near, far, slight }
    private(set) var pictures: [MTLTexture] = []
    let box: CGSize                              // the picture's size for letters 100 points tall
    static let edge = 70.0
    private(set) var base = 0.0                  // how far the baseline lies below the middle
    private struct Key: Hashable { var text: String, font: String, em: Int }
    private static var kept: [Key: Ink] = [:], clock = 0
    private static let room = 96_000_000        // bytes of pictures to keep; the ones unused longest go first
    private(set) static var held = 0
    private var used = 0, bytes = 0

    /// One picture size for everything on a screen, big enough for the largest a word gets.
    static func detail(_ look: LyricLook, _ size: CGSize, _ scale: Double) -> Int {
        let most = look.size * size.height / 900 * 1.75 * scale
        return most <= 96 ? 96 : most <= 192 ? 192 : 320
    }

    private static let shop = DispatchQueue(label: "tidelight.ink", qos: .userInitiated)
    private static var making = Set<Key>()
    private static func key(_ text: String, _ look: LyricLook, _ em: Int) -> Key { Key(text: text, font: look.font, em: em) }

    /// Makes pictures in the background, ahead of time, so new words never hold up a frame.
    static func prepare(_ texts: [String], _ look: LyricLook, _ em: Int) {
        for t in texts {
            let k = key(t, look, em)
            guard kept[k] == nil, making.insert(k).inserted else { continue }
            let font = look.face(for: t), base = look.face100
            shop.async { let new = Ink(t, font, base, em: Double(em)); DispatchQueue.main.async { making.remove(k); keep(new, k) } }
        }
    }

    /// The picture if it is ready. If not it is made in the background and shown a moment later, unless `now` is set.
    static func of(_ text: String, _ look: LyricLook, _ em: Int, now: Bool) -> Ink? {
        let k = key(text, look, em); usedAt = CACurrentMediaTime()
        if let i = kept[k] { clock += 1; i.used = clock; return i }
        if now { let i = Ink(text, look.face(for: text), look.face100, em: Double(em)); keep(i, k); return i }
        prepare([text], look, em); return nil
    }

    private static var usedAt = 0.0
    /// Lets every picture go once no words have been drawn for a while.
    static func tidy(_ now: Double = CACurrentMediaTime()) { if now - usedAt > 20, !kept.isEmpty { kept.removeAll(); held = 0 } }
    private static func keep(_ i: Ink, _ k: Key) {
        clock += 1; i.used = clock; i.bytes = i.pictures.reduce(0) { $0 + $1.allocatedSize }
        held += i.bytes - (kept.updateValue(i, forKey: k)?.bytes ?? 0)
        guard held > room else { return }
        for (old, gone) in kept.sorted(by: { $0.value.used < $1.value.used }) where held > room * 3 / 4 { held -= gone.bytes; kept[old] = nil }
    }

    /// The outer edge of a line's letters. Fonts build a letter from overlapping strokes, which must be joined first or they show inside it.
    private static func shape(_ line: CTLine, joined: Bool) -> CGPath {
        let all = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run), font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: n), spots = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &spots)
            for i in 0..<n { if let p = CTFontCreatePathForGlyph(font, glyphs[i], nil) { all.addPath(p.normalized(using: .winding), transform: CGAffineTransform(translationX: spots[i].x, y: spots[i].y)) } }
        }
        // Signs that join the letter beside them would show a seam.
        return joined ? all.normalized(using: .winding) : all
    }
    private init(_ text: String, _ font: NSFont, _ base: NSFont, em: Double) {
        // "ol:" asks for the outline of the letters only.
        let bare = text.hasPrefix("ol:")
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: bare ? String(text.dropFirst(3)) : text, attributes: [.font: font, .foregroundColor: NSColor.white]))
        let shape = bare ? Self.shape(line, joined: Script.of(text) != nil) : nil
        var up: CGFloat = 0, down: CGFloat = 0
        var wide = CTLineGetTypographicBounds(line, &up, &down, nil)
        // Letters from another font bring their own height. The picture's middle must stay the same distance above the baseline, or words in two scripts wouldn't line up.
        let rise = CTFontGetAscent(base) - CTFontGetDescent(base); up = max(up, down + rise); down = up - rise
        // Words that begin with "sf:" are one of Apple's symbols instead of letters.
        var symbol: CGImage?
        if text.hasPrefix("sf:"), let i = Icon.picture(text, 100) {
            wide = i.size.width; up = i.size.height; down = 0
            var r = CGRect(origin: .zero, size: CGSize(width: i.size.width * 4, height: i.size.height * 4))
            symbol = i.cgImage(forProposedRect: &r, context: nil, hints: nil)
        }
        let box = CGSize(width: wide + Self.edge * 2, height: up + down + Self.edge * 2)
        self.box = box; self.base = box.height / 2 - Self.edge - down
        func paint(_ em: Double, blur: Double) -> MTLTexture? {
            let k = min(em / 100, 4000 / box.width), w = max(1, Int(box.width * k)), h = max(1, Int(box.height * k))
            guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            // For the soft copies, only the shadow lands inside the picture; the letters themselves are off to the side.
            let aside = blur > 0 ? Double(w) * 2 : 0
            if blur > 0 { c.setShadow(offset: CGSize(width: aside, height: 0), blur: blur * k, color: CGColor(red: 1, green: 1, blue: 1, alpha: 1)) }
            c.translateBy(x: -aside, y: 0); c.scaleBy(x: k, y: k)
            c.textPosition = CGPoint(x: Self.edge, y: Self.edge + down)
            if let symbol { c.draw(symbol, in: CGRect(x: Self.edge, y: Self.edge, width: wide, height: up)) } else if let shape {
                c.translateBy(x: Self.edge, y: Self.edge + down); c.addPath(shape); c.setStrokeColor(CGColor(gray: 1, alpha: 1)); c.setLineWidth(3.2); c.setLineJoin(.round); c.strokePath()
            } else if !text.hasPrefix("sf:") { CTLineDraw(line, c) }
            guard let rgba = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            // Only the coverage matters; the color comes later.
            let ink = (0..<(w * h)).map { rgba[$0 * 4 + 3] }
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: false)
            guard let t = GlowRenderer.device?.makeTexture(descriptor: d) else { return nil }
            t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: ink, bytesPerRow: w)
            return t
        }
        // Program text behind the lyrics hardly uses its soft copies, and there is a lot of it.
        let small = em <= 192 && font.isFixedPitch && Code.tokens.contains(text)
        pictures = [paint(em, blur: 0), paint(min(em, small ? 48 : 96), blur: 18), paint(small ? 24 : 48, blur: 62), paint(min(em, small ? 64 : 192), blur: 6)].compactMap { $0 }
    }
}

/// Everything to draw for one frame, back to front.
struct Drawing {
    var quads: [Quad] = [], pictures: [MTLTexture?] = []
    var clip = CGRect.zero, clipCorner = 0.0

    enum Backing { case none, solid, real }
    /// `backing`: whether glass panes have macOS's glass behind them, or need darkening because nothing blurs there.
    init(_ stage: Stage, _ look: LyricLook, beat: Double, detail: Int, now: Bool = false, backing: Backing = .none) {
        func f(_ v: Double) -> Float { Float(v) }
        func mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ k: Double) -> SIMD4<Float> { a + (b - a) * f(k) }
        func tint(_ c: SIMD4<Float>, _ a: Double) -> SIMD4<Float> { SIMD4(c.x, c.y, c.z, f(min(max(a, 0), 1))) }
        func box(_ at: CGPoint, _ w: Double, _ h: Double, _ corner: Double, _ c: SIMD4<Float>, turn: Double = 0) -> Quad {
            // Half a point of room on every side for a smooth edge.
            let W = w + 1, H = h + 1
            return Quad(x: SIMD2(f(cos(turn) * W), f(sin(turn) * W)), y: SIMD2(f(-sin(turn) * H), f(cos(turn) * H)), at: SIMD2(f(at.x), f(at.y)), size: SIMD2(f(W), f(H)), color: c, corner: f(corner))
        }
        func add(_ q: Quad, _ t: MTLTexture? = nil, cut: Bool = false) { quads.append(q); pictures.append(t); if cut { quads[quads.count - 1].clip = 1 } }
        clip = stage.clip ?? .zero; clipCorner = stage.clipCorner

        if look.backdrop > 0.01, let b = stage.bounds {
            let shown = stage.words.map(\.alpha).max() ?? 0, pad = (stage.words.first?.points ?? 40) * 0.45, r = b.insetBy(dx: -pad * 1.3, dy: -pad)
            add(box(CGPoint(x: r.midX, y: r.midY), r.width, r.height, pad, SIMD4(0, 0, 0, f(look.backdrop * shown))))
        }
        func pane(_ p: Pane) {
            var q = box(p.at, p.size.width, p.size.height, min(p.corner, p.size.width / 2, p.size.height / 2), p.color, turn: p.turn)
            if backing == .solid, p.real { q.color.w += (f(p.glass) - q.color.w) * 0.72 }
            if p.glass > 0 { q.picture = 4; q.wipe = SIMD2(f(p.glass * (backing == .real && p.real ? 0.4 : 1)), 0) }
            add(q, cut: p.clipped)
        }
        for p in stage.panes where !p.front && (p.color.w > 0.004 || p.glass > 0.004) { pane(p) }
        for m in stage.marks where m.alpha > 0.01 {
            let c = m.ink ?? mix(look.second, look.highlight, m.lit)
            if m.plain || m.clipped {
                guard let to = m.to else { add(box(m.from, m.size * 2, m.size * 2, m.size, tint(c, m.alpha)), cut: m.clipped); continue }
                let long = hypot(to.x - m.from.x, to.y - m.from.y)
                add(box(CGPoint(x: (m.from.x + to.x) / 2, y: (m.from.y + to.y) / 2), long + m.size, m.size, m.size / 2, tint(c, m.alpha), turn: atan2(to.y - m.from.y, to.x - m.from.x)), cut: m.clipped)
                continue
            }
            if let to = m.to {
                let long = hypot(to.x - m.from.x, to.y - m.from.y), turn = atan2(to.y - m.from.y, to.x - m.from.x), mid = CGPoint(x: (m.from.x + to.x) / 2, y: (m.from.y + to.y) / 2)
                add(box(mid, long, m.size * 4, 0, tint(c, m.alpha * 0.25), turn: turn))
                add(box(mid, long, m.size, 0, tint(c, m.alpha), turn: turn))
            } else {
                if m.size > 3 { add(box(m.from, m.size * 4.4, m.size * 4.4, m.size * 2.2, tint(c, m.alpha * 0.18))) }
                add(box(m.from, m.size * 2, m.size * 2, m.size, tint(mix(c, SIMD4(1, 1, 1, 1), 0.35 * m.lit), m.alpha)))
            }
        }
        // Shadows and glows go down first, so no letter's shadow ever darkens its neighbor.
        var tops: [(Quad, MTLTexture?)] = []
        for under in [true, false] {
        if !under { for p in stage.panes where p.front { pane(p) } }
        tops = []
        for w in stage.words where w.alpha > 0.01 && (w.clipped && !w.over) == under {
            // Letters always come from one size, so their spacing is the same at any scale.
            var own = look; if let f = w.font { own.font = f }
            // Small plain words, such as the program text, don't need the largest pictures.
            guard let ink = Ink.of(w.text, own, w.flat && w.points < 80 ? min(detail, 192) : detail, now: now), ink.pictures.count == 4 else { continue }
            let k = w.scale * w.points / 100, lean = sin(w.yaw) * 0.16
            // A slight lean stands in for perspective across so small a thing as one word.
            func turned(_ x: Double, _ y: Double) -> SIMD2<Float> {
                let a = x * cos(w.turn) - y * sin(w.turn), b = x * sin(w.turn) + y * cos(w.turn)
                return SIMD2(f(a * cos(w.yaw)), f(a * lean + b))
            }
            func put(_ kind: Ink.Kind, _ c: SIMD4<Float>, _ a: Double, down: Double = 0, wipe: SIMD2<Float> = SIMD2(2, 3), behind: Bool = false) {
                guard a > 0.004 else { return }
                var q = Quad(x: turned(ink.box.width * k, 0), y: turned(0, ink.box.height * k), at: SIMD2(f(w.at.x), f(w.at.y)) + turned(0, down * k),
                         size: SIMD2(1, 1), color: tint(c, a * w.alpha), wipe: wipe, picture: kind == .letters ? 1 : 2)
                if w.clipped { q.clip = 1 }
                if behind { quads.append(q); pictures.append(ink.pictures[kind.rawValue]) } else { tops.append((q, ink.pictures[kind.rawValue])) }
            }
            let soft = min(1, w.blur / max(w.points * 0.12, 1)), color = w.ink ?? mix(look.text, look.highlight, w.lit)
            func letters(_ c: SIMD4<Float>, _ a: Double, _ wipe: SIMD2<Float> = SIMD2(2, 3)) {
                // Focus runs through a slightly soft copy to a very soft one, so nothing looks doubled on the way.
                let one = min(soft / 0.35, 1), two = max(0, (soft - 0.35) / 0.65)
                put(.letters, c, a * (1 - one), wipe: wipe); put(.slight, c, a * one * (1 - two), wipe: wipe); put(.near, c, a * two, wipe: wipe)
            }
            if !w.flat {
                put(.near, SIMD4(0, 0, 0, 1), w.soft ? 0.34 : 0.46, down: 3, behind: true)
                put(.far, look.highlight, w.glow ?? (0.26 + 0.14 * beat) * w.lit, behind: true)
            }
            if let under = w.under ?? (look.style == .reveal ? 0.22 : nil), w.wipe < 1 {
                letters(w.ink ?? look.text, under)
                guard w.wipe > 0 else { continue }
                // Uncover with a soft edge.
                let wide = ink.box.width - Ink.edge * 2, fade = min(0.6, 62 / max(wide, 1)), end = w.wipe * (1 + fade)
                func across(_ v: Double) -> Float { f((Ink.edge + v * wide) / ink.box.width) }
                letters(color, 1, w.wipe < 1 ? SIMD2(across(end - fade), across(end) + 0.0001) : SIMD2(2, 3))
            } else { letters(color, 1) }
        }
        for (q, p) in tops { quads.append(q); pictures.append(p) }
        }
        // The shutter is open for just over half of each frame, so a word is sharp again the moment it lands.
        let smear = CGVector(dx: stage.smear.dx * 0.6, dy: stage.smear.dy * 0.6), far = hypot(smear.dx, smear.dy)
        if far > 7 {
            // Motion blur: faint copies along the way the camera went, reddish at one end and bluish at the other, like a cheap lens.
            let all = quads, shots = pictures; quads = []; pictures = []
            for i in all.indices where all[i].picture == 4 { quads.append(all[i]); pictures.append(shots[i]) }
            for i in all.indices where all[i].picture != 4 {
                // Large letters and thin lines need their copies close together, or each one can be seen; for the rest a few will do.
                let a = all[i]
                if a.picture == 0 {
                    let long = max(a.size.x, a.size.y), short = min(a.size.x, a.size.y)
                    // Wide, faint light looks the same moved or not, and a tiny dot is simply drawn out into a streak.
                    if a.color.w < 0.12, short > f(far * 2.5) { quads.append(a); pictures.append(shots[i]); continue }
                    if long < 14 {
                        let L = far + Double(long), H = Double(short)
                        var q = Quad(x: SIMD2(f(smear.dx / far * L), f(smear.dy / far * L)), y: SIMD2(f(-smear.dy / far * H), f(smear.dx / far * H)), at: a.at, size: SIMD2(f(L), short), color: a.color, corner: min(a.corner, short / 2))
                        q.clip = a.clip; q.color.w *= f(max(0.3, min(1, Double(long) * 1.7 / L))); quads.append(q); pictures.append(shots[i]); continue
                    }
                }
                let fine = a.picture == 1 && a.size.y > 60 || a.picture == 0 && min(a.size.x, a.size.y) < 5
                let n = fine ? min(max(Int(far / 2.5), 6), a.picture == 1 ? 26 : 14) : far > 60 ? 7 : 5
                for k in 0..<n {
                    let p = Double(k) / Double(n - 1) - 0.5, tint = p < -0.3 ? SIMD4<Float>(1, 0.5, 0.75, 1) : p > 0.3 ? SIMD4<Float>(0.5, 0.85, 1, 1) : SIMD4<Float>(1, 1, 1, 1)
                    var q = a; q.at += SIMD2(f(smear.dx * p), f(smear.dy * p)); q.color *= tint; q.color.w *= f(1.7 / Double(n)); quads.append(q); pictures.append(shots[i])
                }
            }
        }
    }

    /// Moves everything, so a stage can fill only part of a screen.
    /// Whether drawing this would give exactly the picture already on screen.
    func same(as o: Drawing) -> Bool {
        guard quads.count == o.quads.count, clip == o.clip, clipCorner == o.clipCorner, zip(pictures, o.pictures).allSatisfy({ $0 === $1 }) else { return false }
        // Field by field: the filler at the end of each one holds leftovers that never match.
        let used = MemoryLayout<Quad>.size, each = MemoryLayout<Quad>.stride
        return quads.withUnsafeBytes { a in o.quads.withUnsafeBytes { b in
            for i in stride(from: 0, to: a.count, by: each) where memcmp(a.baseAddress! + i, b.baseAddress! + i, used) != 0 { return false }
            return true
        } }
    }
    mutating func shift(_ x: Double, _ y: Double) {
        for i in quads.indices { quads[i].at += SIMD2(Float(x), Float(y)) }
        clip = clip.offsetBy(dx: x, dy: y)
    }
    /// Fades the whole picture and draws it slightly smaller, for coming and going.
    mutating func melt(_ k: Double, about c: CGPoint) {
        guard k < 0.999 else { return }
        let s = Float(0.965 + 0.035 * k), a = Float(k), o = SIMD2(Float(c.x), Float(c.y))
        for i in quads.indices {
            quads[i].at = o + (quads[i].at - o) * s; quads[i].x *= s; quads[i].y *= s; quads[i].size *= s; quads[i].corner *= s; quads[i].color.w *= a
            if quads[i].picture > 3.5 { quads[i].wipe.x *= a }
        }
        clip = CGRect(x: c.x + (clip.minX - c.x) * Double(s), y: c.y + (clip.minY - c.y) * Double(s), width: clip.width * Double(s), height: clip.height * Double(s)); clipCorner *= Double(s)
    }
    mutating func fade(_ k: Double) {
        guard k < 0.999 else { return }
        for i in quads.indices { quads[i].color.w *= Float(k); if quads[i].picture > 3.5 { quads[i].wipe.x *= Float(k) } }
    }
    mutating func add(photo: MTLTexture, _ r: CGRect, corner: Double) {
        for k in 1...12 {                         // a soft shadow
            let g = Double(k) * r.width * 0.008, b = r.insetBy(dx: -g, dy: -g).offsetBy(dx: 0, dy: r.width * 0.02)
            quads.append(Quad(x: SIMD2(Float(b.width), 0), y: SIMD2(0, Float(b.height)), at: SIMD2(Float(b.midX), Float(b.midY)), size: SIMD2(Float(b.width), Float(b.height)), color: SIMD4(0, 0, 0, 0.04), corner: Float(corner + g))); pictures.append(nil)
        }
        quads.append(Quad(x: SIMD2(Float(r.width), 0), y: SIMD2(0, Float(r.height)), at: SIMD2(Float(r.midX), Float(r.midY)), size: SIMD2(Float(r.width), Float(r.height)), color: SIMD4(1, 1, 1, 1), corner: Float(corner), picture: 3)); pictures.append(photo)
    }
    mutating func add(_ d: Drawing) { quads += d.quads; pictures += d.pictures }

    /// Cover, title and artist, with whatever words there are beside them.
    static func locked(_ cover: Cover, _ words: Drawing?, _ look: LyricLook, _ size: CGSize, detail: Int, now: Bool = false) -> Drawing {
        let place = CoverFinder.layout(size, words: words != nil), side = place.cover.width
        var s = Stage(), y = place.cover.maxY + side * 0.13
        for (text, font, p, a) in [(cover.title, "Strong", side * 0.075, 1.0), (cover.artist, "Plain", side * 0.058, 0.75)] {
            var l = look, t = text; l.font = font
            while t.count > 1, Stage.width(t, l, p) > side * 1.25 { t = String(t.dropLast(t.hasSuffix("…") ? 2 : 1)).trimmingCharacters(in: .whitespaces) + "…" }
            s.words.append(Placed(text: t, at: CGPoint(x: place.cover.midX, y: y), points: p, width: Stage.width(t, l, p), alpha: a, ink: SIMD4(1, 1, 1, 1), font: font)); y += side * 0.095
        }
        var plain = look; plain.backdrop = 0; plain.style = .subtitle
        var d = Drawing(s, plain, beat: 0, detail: detail, now: now)
        d.add(photo: cover.picture, place.cover, corner: side * 0.06)
        if let words { d.clip = words.clip; d.clipCorner = words.clipCorner; d.add(words) }
        return d
    }

    /// The area anything is drawn in.
    var bounds: CGRect {
        var r = CGRect.null
        for q in quads where q.color.w > 0.004 {
            let w = Double(abs(q.x.x) + abs(q.y.x)), h = Double(abs(q.x.y) + abs(q.y.y))
            r = r.union(CGRect(x: Double(q.at.x) - w / 2, y: Double(q.at.y) - h / 2, width: w, height: h))
        }
        return r
    }
}

private let paintShader = """
#include <metal_stdlib>
using namespace metal;
struct Q { float2 x, y, at, size; float4 color; float2 wipe; float corner, picture, clip; };
struct V { float4 pos [[position]]; float2 uv, p; uint i [[flat]]; };
vertex V paintV(uint v [[vertex_id]], uint i [[instance_id]], constant Q *q [[buffer(0)]], constant float4 &area [[buffer(1)]]) {
    float2 c = float2(v & 1, v >> 1), p = q[i].at + (c.x - 0.5) * q[i].x + (c.y - 0.5) * q[i].y;
    float2 o = (p - area.xy) / area.zw;
    return { float4(o.x * 2 - 1, 1 - o.y * 2, 0, 1), c, p, i };
}
fragment float4 paintF(V in [[stage_in]], constant Q *q [[buffer(0)]], constant float4 *cut [[buffer(1)]], texture2d<float> t [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_zero);
    constant Q &k = q[in.i];
    float a = k.color.a;
    if (k.clip > 0.5) {
        float2 h = cut[0].zw * 0.5, e = abs(in.p - cut[0].xy - h) - h + cut[1].x;
        a *= clamp(0.5 - (length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - cut[1].x), 0.0, 1.0);
    }
    float3 rgb = k.color.rgb;
    if (k.picture > 0.5 && k.picture < 2.5) {
        if (k.picture > 1.5) a *= t.sample(s, in.uv).r;
        else {
            // Four samples keep small words smooth when their picture is shrunk.
            float2 dx = dfdx(in.uv) * 0.25, dy = dfdy(in.uv) * 0.25;
            a *= 0.25 * (t.sample(s, in.uv + dx + dy).r + t.sample(s, in.uv + dx - dy).r + t.sample(s, in.uv - dx + dy).r + t.sample(s, in.uv - dx - dy).r);
        }
        a *= 1 - clamp((in.uv.x - k.wipe.x) / (k.wipe.y - k.wipe.x), 0.0, 1.0);
    } else {
        float2 half_ = k.size * 0.5 - 0.5, p = abs((in.uv - 0.5) * k.size) - half_ + k.corner;
        float d = length(max(p, 0.0)) + min(max(p.x, p.y), 0.0) - k.corner;
        float shape = clamp(0.5 - d / max(fwidth(d), 0.001), 0.0, 1.0);
        a *= shape;
        if (k.picture > 3.5) {
            // Glass: a thin bright edge where it faces the light and opposite it, and a faint sheen inside.
            float2 n = float2(dfdx(d), dfdy(d)); n /= max(length(n), 1e-5);
            float edge = clamp(1 + d / 1.5, 0.0, 1.0), facing = abs(dot(n, float2(-0.447, -0.894)));
            float cut_ = k.color.a > 0.0001 ? a / k.color.a : shape;
            float w = (edge * (0.13 + 0.5 * pow(facing, 3.0)) + 0.07 * exp(d / 12) + 0.035 * (1 - in.uv.y)) * k.wipe.x * cut_;
            return float4(rgb * a * (1 - w) + w, a + w - a * w);
        }
        if (k.picture > 2.5) rgb = t.sample(s, in.uv).rgb;
    }
    return float4(rgb * a, a);
}
"""

final class Painter {
    static let shared = Painter()
    private let queue: MTLCommandQueue, pipeline: MTLRenderPipelineState, blank: MTLTexture

    init?() {
        guard let dev = GlowRenderer.device, let q = dev.makeCommandQueue(),
              let none = dev.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)) else { return nil }
        do {
            let lib = try dev.makeLibrary(source: paintShader, options: nil), d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "paintV"); d.fragmentFunction = lib.makeFunction(name: "paintF")
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try dev.makeRenderPipelineState(descriptor: d)
        } catch { NSLog("Wams lyrics shader: \(error)"); return nil }
        queue = q; blank = none
    }

    private func encode(_ d: Drawing, _ area: CGRect, _ texture: MTLTexture, _ clear: MTLClearColor, _ buf: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].clearColor = clear
        pass.colorAttachments[0].storeAction = .store
        guard let e = buf.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { e.endEncoding() }
        guard !d.quads.isEmpty, let data = d.quads.withUnsafeBytes({ GlowRenderer.device?.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
        var a = SIMD4(Float(area.minX), Float(area.minY), Float(area.width), Float(area.height))
        e.setRenderPipelineState(pipeline)
        e.setVertexBuffer(data, offset: 0, index: 0); e.setFragmentBuffer(data, offset: 0, index: 0)
        e.setVertexBytes(&a, length: 16, index: 1)
        var cut = [SIMD4(Float(d.clip.minX), Float(d.clip.minY), Float(d.clip.width), Float(d.clip.height)), SIMD4(Float(d.clipCorner), 0, 0, 0)]
        e.setFragmentBytes(&cut, length: 32, index: 1)
        var i = 0
        while i < d.quads.count {
            var n = i + 1
            while n < d.quads.count, d.pictures[n] === d.pictures[i] { n += 1 }      // dots and lines go in one batch
            e.setFragmentTexture(d.pictures[i] ?? blank, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: n - i, baseInstance: i)
            i = n
        }
    }

    /// Hands the frame to the view's own queue, since waiting for a free surface must never hold up the app.
    /// Returns false when that queue is behind and the frame was skipped.
    @discardableResult func draw(_ d: Drawing, _ area: CGRect, on layer: CAMetalLayer, for view: PacedView) -> Bool {
        guard view.waiting < 2 else { view.skipped += 1; return false }
        view.handOver()
        view.drawer.async { [weak view] in autoreleasepool {
            guard let drawable = layer.nextDrawable(), let buf = self.queue.makeCommandBuffer() else { view?.handBack(); return }
            self.encode(d, area, drawable.texture, MTLClearColor(), buf)
            buf.present(drawable)
            buf.addCompletedHandler { b in view?.handBack(b.gpuEndTime - b.gpuStartTime) }
            buf.commit()
        } }
        return true
    }

    /// One frame as a picture, for testing.
    func snapshot(_ d: Drawing, _ size: CGSize, scale: Double = 2, over: MTLClearColor = MTLClearColor()) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = .renderTarget; td.storageMode = .shared
        guard let t = GlowRenderer.device?.makeTexture(descriptor: td), let buf = queue.makeCommandBuffer() else { return nil }
        encode(d, CGRect(origin: .zero, size: size), t, over, buf)
        buf.commit(); buf.waitUntilCompleted()
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), let data = c.data else { return nil }
        t.getBytes(data, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return c.makeImage()
    }
}

/// Draws the lyrics, covering only as much of the screen as they have needed so far.
final class LyricsSurface: PacedView {
    /// `sample` shows a style with the chosen font, size and color, on words that never pause.
    enum Place: Equatable { case preview, desktop, screen, lock, tile(LyricStyle), sample(LyricStyle) }     // `lock` is the lock screen in small
    private let app: AppController, place: Place
    private var preview: Bool { place == .preview }
    /// One moving picture in the gallery of styles.
    private var tile: LyricStyle? { switch place { case .tile(let s), .sample(let s): return s; default: return nil } }
    private var sampling: Bool { if case .sample = place { return true }; return false }
    private let surface = PacedView.surface()
    private var last: Drawing?, idle = 0
    private let backdrop = Backdrop()
    private var veil = 0.0, veiledAt = 0.0, alone = (signing: 0.0, moving: 0.0), hinted = 0.0, asked = 0.0, lockedAt = 0.0, told = ""
    private var area = CGRect.null, shown = LyricLook(), filled = CGSize.zero, empty = true
    /// Whether nothing is left on screen.
    var clear: Bool { empty }

    init(app: AppController, place: Place) {
        self.app = app; self.place = place
        super.init(frame: .zero)
        layer?.addSublayer(backdrop.root); layer?.addSublayer(backdrop.face)
        surface.zPosition = 10                   // above the pieces of glass
        layer?.addSublayer(surface)
        if place == .desktop { isPaused = true }
        if tile != nil { preferredFramesPerSecond = sampling ? 60 : 24 }
    }

    // MARK: Real glass behind the phone screens

    private var glass: [NSView] = []
    /// Where the words live in the lyrics window. The view itself never moves, so switching layouts can't squash or re-wrap a line on the way.
    private var beside = false, plot = CGRect.zero
    private var posed = false, dated = false     // the window showing what the lock screen shows; its clock is up
    private static func seat(_ s: CGSize, beside: Bool) -> CGRect {
        beside ? CGRect(x: s.width * 0.44, y: 0, width: s.width * 0.56, height: s.height) : CGRect(x: 0, y: 36, width: s.width, height: max(s.height - 200, 1))
    }
    private var eased: LyricLook?, worn: LyricLook?, melted = 1.0, wasAt = 0.0
    /// Size, place and color glide to their new values. Another style or font waits for the old one to melt away.
    private func settle(_ want: LyricLook, moving: Bool, arrive: () -> LyricLook) -> LyricLook {
        let dt = min(max(now - wasAt, 0), 0.1); wasAt = now
        guard var l = eased, let old = worn, dt > 0 else { eased = want; worn = want; return want }
        let k = Motions.ease(dt, 0.1), c = Float(Motions.ease(dt, 0.2))
        l.size += (want.size - l.size) * k; l.x += (want.x - l.x) * k; l.y += (want.y - l.y) * k
        if abs(l.size - want.size) < 0.05 { l.size = want.size }
        if abs(l.x - want.x) + abs(l.y - want.y) < 0.0004 { l.x = want.x; l.y = want.y }
        l.text += (want.text - l.text) * c; l.highlight += (want.highlight - l.highlight) * c; l.second += (want.second - l.second) * c; l.backdrop += (want.backdrop - l.backdrop) * k
        l.speed = want.speed; l.title = want.title; l.full = want.full
        if want.style != old.style || want.font != old.font || want.effect != old.effect || moving {
            melted -= dt / 0.16
            if melted <= 0 { melted = 0; let to = arrive(); worn = to; l.size = to.size; l.x = to.x; l.y = to.y }
        } else { melted = min(1, melted + dt / 0.34) }
        eased = l
        l.style = worn!.style; l.font = worn!.font; l.effect = worn!.effect
        return l
    }
    private func back(_ panes: [Pane]) {
        guard #available(macOS 26, *) else { return }
        let want = panes.filter { $0.real && $0.glass > 0.02 }
        while glass.count < want.count { let g = NSGlassEffectView(); g.appearance = NSAppearance(named: .darkAqua); addSubview(g); glass.append(g) }
        for (i, v) in glass.enumerated() {
            guard i < want.count, let g = v as? NSGlassEffectView else { if !v.isHidden { v.isHidden = true }; continue }
            let p = want[i], r = CGRect(x: plot.minX + p.at.x - p.size.width / 2, y: bounds.height - plot.minY - p.at.y - p.size.height / 2, width: p.size.width, height: p.size.height)
            if g.isHidden { g.isHidden = false }
            if abs(g.frame.minX - r.minX) + abs(g.frame.minY - r.minY) + abs(g.frame.width - r.width) + abs(g.frame.height - r.height) > 0.2 { g.frame = r }
            if abs(g.cornerRadius - p.corner) > 0.2 { g.cornerRadius = p.corner }
            let a = p.glass * Stage.smooth(melted)
            if abs(g.alphaValue - a) > 0.004 { g.alphaValue = a }
        }
    }

    // MARK: Clicking a line to go there

    private var lines: [(line: Int, y: Double)] = []
    override var mouseDownCanMoveWindow: Bool { false }
    /// Around the words, clicks go to the window, so it can still be dragged.
    override func hitTest(_ p: NSPoint) -> NSView? {
        if tile != nil { return nil }
        guard let v = super.hitTest(p), place == .screen else { return super.hitTest(p) }
        let q = convert(p, from: superview)
        return plot.contains(CGPoint(x: q.x, y: bounds.height - q.y)) ? v : nil
    }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseUp(with e: NSEvent) {
        guard place == .screen, let l = app.words.lyrics, e.clickCount == 1 else { return }
        let y = bounds.height - convert(e.locationInWindow, from: nil).y - plot.minY
        guard let hit = lines.min(by: { abs($0.y - y) < abs($1.y - y) }), abs(hit.y - y) < bounds.height * 0.08, hit.line < l.lines.count else { return }
        app.go(to: l.lines[hit.line].start)
    }
    required init?(coder: NSCoder) { nil }

    private var turn = 0, readied = ""
    var locked = false
    /// Gets the words of this line and the next two ready.
    private func ahead(_ look: LyricLook, _ detail: Int) {
        guard let l = app.words.lyrics, let t = app.songTime else { return }
        let n = l.line(at: t) ?? 0, texts = l.lines[n..<min(n + 3, l.lines.count)].flatMap { $0.words.map(\.text) }, style = look.style
        let mark = "\(n)|\(detail)|\(look.font)|\(style)|\(l.starts[0])|\(l.starts.count)"
        if mark != readied {
            readied = mark
            var own = look; if let f = style.wordFont { own.font = f }
            if !style.byLetter || style == .wall || style == .flow { Ink.prepare(texts, own, detail) }
            if style.byLetter { Ink.prepare(Array(Set(texts.flatMap { $0.letters + $0.parts })), own, detail) }
            if style.film { for (words, font, big) in Film.props(l, n, style) { var f = look; f.font = font; Ink.prepare(words, f, big ? detail : min(detail, 192)) } }
            if style.pictures { Ink.prepare(texts.compactMap(Icon.of), look, detail) }
        }
        // Dots need the shape of each word too; one a frame is plenty.
        if !texts.isEmpty, style == .spray { turn += 1; _ = Stage.outline(texts[turn % texts.count], look) }
        if style == .record || style == .rose {
            turn += 1; let line = l.lines[min(n + turn % 2, l.lines.count - 1)].words
            _ = Stage.outline(line[turn / 2 % line.count].text, look, count: min(110, 880 / line.count))
        }
    }
    /// The pointer in this view's own places, measured from the top left.
    private var pointer: CGPoint? {
        guard let w = window else { return nil }
        let p = convert(w.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        return bounds.insetBy(dx: -200, dy: -200).contains(p) ? CGPoint(x: p.x, y: bounds.height - p.y) : nil
    }

    override func step() {
        guard bounds.width > 1, let painter = Painter.shared, place == .desktop || window?.occlusionState.contains(.visible) == true else { return }
        if tile != nil, !sampling, last != nil, !NSApp.isActive { return }          // the row of styles holds still while another app is in front
        let u = app.frame(at: now).0, beat = Double(min(max(u.levels.w, 0), 1))
        var look = app.look
        let hue = app.settings.lyricColor
        if hue != "Custom" { look.text = SIMD4(1, 1, 1, 1); look.highlight = LyricLook.readable(u.high); look.second = LyricLook.readable(u.low) }
        if hue == "Cover", let t = app.covers.latest?.art?.tone { look.highlight = t; look.second = t }
        look.title = app.player.track?.title ?? ""
        let own = look, wanted = app.settings.screenLayout == "Side", pose = place == .lock || place == .screen && app.settings.screenLayout == "Lock", still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if eased == nil { beside = wanted; posed = pose }
        // Which picture fills the lock screen. The program needs words to write, so without them it is the cover.
        let filmed = LyricStyle(rawValue: app.settings.lockBack)
        func writing(_ posed: Bool) -> Bool { (posed || locked && app.settings.lyricsOn) && !still && filmed?.film == true && (app.words.lyrics != nil || place == .lock) && (place != .lock || app.settings.lyricsOn) }
        func dress(_ beside: Bool, _ posed: Bool) -> LyricLook {
            let writes = writing(posed)
            var look = own
            look.full = place != .preview && (place != .desktop || locked)
            if writes { look.style = filmed!; look.size = 58; look.x = 0.5; look.y = 0.6; look.backdrop = 0; look.speed = 1 }
            else if posed || locked {
                // The window's view of the lock screen is dressed exactly as the lock screen is.
                look.style = app.settings.lyricStyle; look.full = !look.style.film; look.x = 0.5; look.y = look.style == .subtitle ? 0.86 : 0.56; look.backdrop = 0
            } else if place == .screen, !posed {
                // The window sets its own size and place, and takes its color from the cover.
                let b = Self.seat(bounds.size, beside: beside), unit = b.height / 900
                look.style = app.settings.screenStyle; look.x = 0.5; look.y = beside ? 0.44 : 0.52; look.backdrop = 0
                look.size = min(b.width * (beside ? 0.085 : 0.052), b.height * (beside ? 0.068 : 0.11)) / max(unit, 0.01) * look.size / 56
                if look.style.film { look.size = 56 }           // these scenes size themselves to the room
            }
            if hue == "Cover", look.style == .flow { look.highlight = look.text; look.second = look.text }
            if let tile {
                look.style = tile; look.x = 0.5; look.y = 0.5; look.backdrop = 0; look.size = tile.tileSize * (sampling && !tile.film ? own.size / 56 : 1)
                if !sampling { look.text = SIMD4(1, 1, 1, 1); look.highlight = tile == .flow ? look.text : app.covers.latest?.art?.tone ?? look.highlight; look.second = look.highlight }
                else if hue == "Cover", tile == .flow { look.highlight = look.text; look.second = look.text }
            }
            if still, tile == nil { look.style = .subtitle; look.effect = .fade }
            return look
        }
        look = settle(dress(beside, posed), moving: place == .screen && (wanted != beside || pose != posed)) { beside = wanted; posed = pose; return dress(wanted, pose) }
        let writes = writing(posed), asLock = locked || posed
        plot = place == .screen && !posed ? Self.seat(bounds.size, beside: beside) : bounds
        // On the lock screen the cover sits on the left, and the words get the space beside it.
        let cover = asLock && !writes && app.settings.lockCover ? app.covers.latest : nil, real = place == .lock && app.player.track?.playing != true ? nil : app.words.lyrics, at = app.songTime(at: now).map { $0 + look.style.lead }
        let spot = CoverFinder.layout(bounds.size, words: true).words, room = cover == nil ? plot.size : spot.size
        if cover != nil { look.x = 0.5; look.y = 0.5; look.size = min(look.size * 1.35, 110) }
        let mouse = look.style == .record || look.style == .rose ? pointer.map { cover == nil ? CGPoint(x: $0.x - plot.minX, y: $0.y - plot.minY) : CGPoint(x: $0.x - spot.minX, y: $0.y - spot.minY) } : nil
        var stage = Stage(), sings = false
        if tile == nil, let real, let at, app.settings.lyricsOn || place == .screen, !preview || app.player.track?.playing == true {
            // A paused song holds a sharp picture: past the cut between two lines, and with no blur from a moving camera.
            let held = app.player.track?.playing != true, cut = held && look.style.film ? real.line(at: at).map { real.enters($0) + 0.25 } ?? at : at
            stage = Stage.at(max(at, cut), real, look, size: room, beat: beat, pointer: mouse); sings = true
            if held { stage.smear = .zero }
        } else if preview || tile != nil || place == .lock && app.settings.lyricsOn {
            sings = place == .lock
            // With Reduce Motion on, a tile holds one good moment instead of moving.
            let t = still && tile != nil ? 2.2 : Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: LyricsView.sample.leaves(2) + 0.6)
            stage = Stage.at(t, LyricsView.sample, look, size: room, beat: beat, pointer: mouse)
        }
        let scale = window?.backingScaleFactor ?? 2, detail = Ink.detail(look, room, scale)
        if tile == nil { ahead(look, detail) }
        var backed = false
        if #available(macOS 26, *) { backed = !asLock && tile == nil }
        if backed || !glass.isEmpty { back(backed ? stage.panes : []) }
        if posed { lines = [] } else if place == .screen { lines = Dictionary(grouping: stage.words.filter { $0.line >= 0 }, by: \.line).map { ($0.key, $0.value.map(\.at.y).reduce(0, +) / Double($0.value.count)) } }
        // The small pictures and the side by side view have no page of their own behind the words.
        if let p = stage.paper, tile != nil || place == .screen && beside { stage.panes.insert(Pane(at: CGPoint(x: room.width / 2, y: room.height / 2), size: room, color: p), at: 0) }
        var d = Drawing(stage, look, beat: beat, detail: detail, backing: backed ? .real : .solid)
        d.melt(Stage.smooth(melted), about: CGPoint(x: room.width * look.x, y: room.height * look.y))
        if place == .screen { d.shift(plot.minX, plot.minY) }
        if let cover {
            if sings { d.shift(spot.minX, spot.minY) }
            d = Drawing.locked(cover, sings ? d : nil, look, bounds.size, detail: detail)
        }
        let kind: Backdrop.Kind = locked ? (writes ? .page : app.settings.lockBack != "None" && app.covers.latest?.art != nil ? .cover : .none) : place == .lock && app.settings.lockBack == "None" ? .none : posed ? (writes || app.covers.latest?.art == nil ? .page : .cover) : place == .screen && !beside && look.style.film ? .page : .none
        if place == .screen { let l = kind == .page && (stage.paper.map { $0.y > 0.5 } ?? false); if app.paper.light != l { app.paper.light = l } }
        let dt = min(max(now - veiledAt, 0), 0.1); veiledAt = now
        if locked {
            if now - asked > 0.1 { asked = now; alone = Backdrop.untouched() }
            if lockedAt == 0 { lockedAt = now }
            veil = Backdrop.veil(veil, untouched: alone.signing, locked: now - lockedAt, wanted: kind != .none, dt: dt)
            // Someone is moving about, so say how to sign in.
            hinted += ((alone.moving < 3 && now - lockedAt > 1.5 ? 1 : 0) - hinted) * Motions.ease(dt, 0.12); if hinted < 0.004 { hinted = 0 }
            let news = kind == .none ? "nothing to show" : veil >= 1 ? "\(kind) up" : veil <= 0 ? "\(kind) out of the way" : told
            if news != told { told = news; beatLog.notice("lock screen background \(news, privacy: .public) on \(Int(self.bounds.width), privacy: .public)pt, \(self.now - self.lockedAt, format: .fixed(precision: 1), privacy: .public)s after locking, click or key \(self.alone.signing, format: .fixed(precision: 1), privacy: .public)s, window on screen \(self.window?.isOnActiveSpace == true, privacy: .public)") }
            if writes { d.fade(Stage.smooth(veil)) }
        } else { veil = min(1, max(0, veil + (kind == .none ? -dt : dt) / 0.35)) }
        if place == .lock { veil = 1 }
        if posed { dated = true } else if veil <= 0 { dated = false }
        if place == .screen || place == .lock || locked { backdrop.show(kind == .none && place != .lock ? nil : kind, Stage.smooth(veil), size: bounds.size, scale: scale, art: app.covers.latest?.art, still: still, time: locked || dated ? Date() : nil, hinting: hinted, mood: stage.mood) }
        if d.quads.isEmpty, empty { return }                 // nothing there and nothing to clear away
        // Start afresh when the words move elsewhere, so an old spot isn't kept for nothing.
        // With nothing to draw, the old spot is kept until it has been wiped clean.
        if !d.quads.isEmpty {
        if filled != bounds.size || look.x != shown.x || look.y != shown.y || look.size != shown.size || look.style != shown.style { area = .null; filled = bounds.size }
        shown = look
        }
        let same = !area.isNull && last.map { d.same(as: $0) } == true
        idle = same ? idle + 1 : 0
        // A paused song needs only a glance now and then; anything that changes brings back full speed.
        if tile == nil { preferredFramesPerSecond = idle > 40 && !preview && place != .lock && app.player.track?.playing != true ? 12 : 60 }
        if same { return }       // nothing moved, so the picture on screen is still right
        let need = d.bounds.intersection(bounds)
        if area.isNull || !area.contains(need), !need.isNull {
            area = area.union(need.insetBy(dx: -need.width * 0.15 - 40, dy: -need.height * 0.15 - 30)).intersection(bounds).integral.intersection(bounds)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            surface.contentsScale = scale
            surface.frame = CGRect(x: area.minX, y: bounds.height - area.maxY, width: area.width, height: area.height)
            surface.drawableSize = CGSize(width: max(1, (area.width * scale).rounded()), height: max(1, (area.height * scale).rounded()))
            CATransaction.commit(); last = nil
        }
        guard !area.isNull, area.width > 0 else { return }
        if painter.draw(d, area, on: surface, for: self) { empty = d.quads.isEmpty; last = d }
    }
}

struct LyricsSurfaceView: NSViewRepresentable {
    let app: AppController
    var paused = false, place = LyricsSurface.Place.preview
    func makeNSView(context: Context) -> LyricsSurface { LyricsSurface(app: app, place: place) }
    func updateNSView(_ v: LyricsSurface, context: Context) { v.isPaused = paused }
    static func dismantleNSView(_ v: LyricsSurface, coordinator: ()) { v.stop() }
}
