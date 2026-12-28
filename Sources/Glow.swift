import MetalKit

struct Uniforms {
    var low = SIMD4<Float>(), high = SIMD4<Float>()
    var levels = SIMD4<Float>()          // bass, mid, high, pulse
    var size = SIMD2<Float>()
    var time: Float = 0, reach: Float = 34, brightness: Float = 1, thickness: Float = 4
    var phase: Float = 0, rush: Float = 1     // where the crest is, in laps, and how fast against its usual pace (negative runs counterclockwise)
    var hue: Float = -1                       // RGB: where the rainbow starts, 0 to 1. Negative means use the two colors.
    var rgb: Float = 1                        // how much of the rainbow has come in
    var part = SIMD4<Float>()                 // the piece of the screen being drawn: x, y from the bottom left, width, height
    var notch = SIMD4<Float>()                // the camera housing: left, right, height, roundness. No height means there is none.
}

private let shader = """
#include <metal_stdlib>
using namespace metal;
struct U { float4 low, high, levels; float2 size; float time, reach, brightness, thickness, phase, rush, hue, rgb; float4 part, notch; };
struct V { float4 pos [[position]]; float2 uv; };

vertex V vs(uint i [[vertex_id]]) {
    float2 p = float2((i << 1) & 2, i & 2);
    return { float4(p * 2 - 1, 0, 1), p };            // uv.y = 0 at the bottom
}
static float3 rainbow(float h) {
    float3 k = clamp(abs(fract(h + float3(0, 2.0 / 3, 1.0 / 3)) * 6 - 3) - 1, 0.0, 1.0);
    return k * k * (3 - 2 * k);
}
static float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

constant bool SOFT [[function_constant(0)]];           // the strips inside the tube, where there is only soft light

fragment float4 fs(V in [[stage_in]], constant U &u [[buffer(0)]]) {
    float2 p = u.part.xy + in.uv * u.part.zw, half_ = u.size * 0.5;
    // Distance in from the edge. The four sides are blended, so corners curve instead of folding along a diagonal.
    float4 side = float4(p.x, u.size.x - p.x, p.y, u.size.y - p.y);
    float near = min(min(side.x, side.y), min(side.z, side.w));
    // The camera housing is one more edge, with rounded corners, reaching down from the top.
    bool cut = u.notch.z > 0;
    float housing = 1e5, below = u.size.y - p.y;
    if (cut) {
        float2 o = float2(abs(p.x - (u.notch.x + u.notch.y) * 0.5) - (u.notch.y - u.notch.x) * 0.5, below - u.notch.z) + u.notch.w;
        housing = length(max(o, 0.0)) + min(max(o.x, o.y), 0.0) - u.notch.w;
        near = min(near, housing);
    }
    float kg = 5;
    float dg = near - kg * log(dot(exp((near - side) / kg), float4(1)) + (cut ? exp((near - housing) / kg) : 0.0));
    float dot_ = max(length(dfdx(p)), 0.25);           // one screen dot, in points
    if (near > min(u.size.x, u.size.y) * 0.3) return float4(0);

    float t = u.time;
    float2 n = (p - half_) / half_;
    // Position along the edge, 0 to 1, clockwise from the top left, so the wave keeps one speed on any screen shape.
    float W = u.size.x, H = u.size.y;
    // Follow a ray from the middle out to the edge: this turns a corner without a jump.
    float2 e = n / max(max(abs(n.x), abs(n.y)), 1e-4);
    float2 at = (e + 1) * half_;
    float lap = abs(n.x) > abs(n.y) ? (n.x > 0 ? W + H - at.y : 2 * W + H + at.y)
                                    : (n.y > 0 ? at.x : 2 * W + H - at.x);
    // The way around the housing is a little longer: down one side, along the bottom and up the other.
    float around = 2 * (W + H);
    if (cut) {
        float down = clamp(below, 0.0, u.notch.z);
        lap += n.y <= abs(n.x) ? 2 * u.notch.z                          // past it already: right, bottom and left
             : p.x < half_.x ? down * smoothstep(u.notch.x - 24, u.notch.x, p.x)
                             : 2 * u.notch.z - down * (1 - smoothstep(u.notch.y, u.notch.y + 24, p.x));
        around += 2 * u.notch.z;
    }
    lap = 6.2831853 * lap / around;
    float turn = (u.rush < 0 ? -lap : lap) - 6.2831853 * u.phase;
    // A bright sweep about half a lap long with a rounded front and a fading tail. The rest stays dim, so you can see it travel.
    float behind = fract(-turn / 6.2831853);                            // 0 at the head, 1 just in front of it
    float tail = 1 - smoothstep(0.08, 0.56 + 0.06 * min(abs(u.rush), 2.5), behind);
    // The front softens with speed, as a fast light would look to the eye.
    float front = (1 - behind) / (0.055 + 0.022 * min(abs(u.rush), 3.0));
    float crest = max(tail, exp(-front * front));

    // Whole numbers of ripples per lap, so there is never a seam.
    float ripple = 0.5 * sin(lap * 4 - t * 0.7) + 0.3 * sin(lap * 7 + t * 1.1) + 0.2 * sin(lap * 11 - t * 1.7);

    float beat = u.levels.w, bass = u.levels.x;
    float swell = 0.5 + 1.0 * crest;
    float band = max(u.thickness * swell * (1 + 0.42 * ripple) * (1 + (0.55 * beat + 0.35 * bass) * (0.15 + 0.85 * crest)), 1.0);
    float w = u.reach * (0.8 + 0.5 * crest) * (1 + (0.35 * bass + 0.4 * beat) * (0.15 + 0.85 * crest) + 0.15 * u.levels.y);
    // Neon: a solid tube of color with a clean liquid edge, then light that drops at once and trails off slowly.
    float inside = SOFT ? 0.0 : 1 - smoothstep(-0.75 * dot_, 0.75 * dot_, dg - band);
    // The glow starts out in the shape of the tube and rounds off more the further it gets.
    float wide = 10 + u.reach * 0.55, out_ = max(dg - band, 0.0);
    float k = kg + wide * (1 - exp(-0.4 * out_ / wide));
    float d = near - k * log(dot(exp((near - side) / k), float4(1)) + (cut ? exp((near - housing) / k) : 0.0));
    float past = max(d - band, 0.0);
    float limit = min(w * 3.2, min(W, H) * 0.2);
    if (SOFT && past > limit) return float4(0);
    float light = 0.29 * exp(-past / (w * 0.13)) + 0.30 * exp(-past / (w * 0.52)) + 0.08 * exp(-past / (w * 1.2));
    // Ends completely, gently, within a fifth or so of the screen, so the middle is never tinted.
    float gone = clamp(past / limit, 0.0, 1.0);
    light *= (1 - gone * gone) * (1 - gone * gone);
    float inward = clamp(max(d, 0.0) / (min(W, H) * 0.24), 0.0, 1.0);      // a hard stop, whatever the settings
    light *= (1 - inward * inward) * (1 - inward * inward);

    // The tail streaks out as the light speeds up and gathers in as it coasts.
    float power = (0.1 + 0.9 * crest) * (1 - 0.12 * crest * (1 - beat));
    float m = crest;
    float3 c = mix(u.low.rgb, u.high.rgb, smoothstep(0.08, 0.7, m));
    if (u.hue >= 0) {                                                   // RGB: one whole rainbow per lap, turning with the light
        c = mix(c, rainbow(turn / 6.2831853 + u.hue), u.rgb);
        power = mix(power, 0.35 + 0.65 * power, u.rgb);                                    // keep every color lit
    }
    float gain = power * 1.12 * u.brightness;
    float halo = clamp(light * gain, 0.0, 1.0), tube = clamp(inside * gain * 1.2, 0.0, 1.0);
    float a = tube + halo * (1 - inside);

    // Glass: the light gathers in the middle of the tube, and a highlight slides along just inside its liquid edge.
    float hot = 0;
    if (!SOFT) {
    float across = clamp(dg / band, 0.0, 1.0);
    float core = exp(-pow((across - 0.42) / 0.30, 2.0));
    float glint = exp(-pow((across - 0.80) / 0.11, 2.0)) * smoothstep(-0.2, 0.9, sin(lap * 3 + t * 0.5) + 0.5 * ripple);
    hot = inside * (core * crest * (0.08 + 0.17 * beat) + glint * (0.03 + 0.42 * crest));
    }
    c = clamp(mix(float3(dot(c, float3(0.3, 0.59, 0.11))), c, 1.3), 0.0, 1.0);      // neon is purer than paint
    float3 deep = c * c * (3 - 2 * c);                                  // light spilling off neon looks purer than the tube
    c = mix(mix(deep, c, 0.35 + 0.65 * inside), float3(1), clamp(hot, 0.0, 0.75));
    a = clamp(a + (hash(p + fract(t)) - 0.5) / 160.0 * step(0.004, a), 0.0, 1.0);
    return float4(c * a, a);
}
"""

final class GlowRenderer: NSObject {
    static let device = MTLCreateSystemDefaultDevice()
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState, softly: MTLRenderPipelineState
    /// Supplies target values each frame: uniforms, and whether the light should be visible.
    var source: (Double) -> (Uniforms, Bool) = { _ in (Uniforms(), true) }
    private var shown: Float = 0
    private var held: Float = 0
    private var smooth = SIMD4<Float>()
    private var last = CACurrentMediaTime()
    private let began = CACurrentMediaTime()
    // What is on screen glides toward what the settings ask for, so no preset, slider or direction ever snaps.
    private var look: (low: SIMD4<Float>, high: SIMD4<Float>, shape: SIMD3<Float>, rgb: Float)?
    private var facing: Float = 1, wheel: Float = 0
    private func settle(_ u: inout Uniforms, _ dt: Float) {
        let rainbow: Float = u.hue >= 0 ? 1 : 0, want = u.rush < 0 ? Float(-1) : 1
        if u.hue >= 0 { wheel = u.hue }
        guard var l = look else { look = (u.low, u.high, SIMD3(u.reach, u.thickness, u.brightness), rainbow); facing = want; return }
        let color = 1 - exp(-dt / 0.22), shape = 1 - exp(-dt / 0.09)
        l.low += (u.low - l.low) * color; l.high += (u.high - l.high) * color
        l.shape += (SIMD3(u.reach, u.thickness, u.brightness) - l.shape) * shape; l.rgb += (rainbow - l.rgb) * color
        if abs(rainbow - l.rgb) < 0.004 { l.rgb = rainbow }
        look = l
        u.low = l.low; u.high = l.high; u.reach = l.shape.x; u.thickness = l.shape.y; u.brightness = l.shape.z
        u.rgb = l.rgb; u.hue = l.rgb > 0 ? wheel : -1
        // Turning around: the light dims, changes direction unseen, and comes back.
        facing += min(max(want - facing, -dt / 0.2), dt / 0.2)
        u.rush = abs(u.rush) * (facing < 0 ? -1 : 1)
        let k = min(abs(facing), 1); u.brightness *= k * k * (3 - 2 * k)
    }
    var isDark: Bool { shown < 0.004 }

    init?(format: MTLPixelFormat = .bgra8Unorm) {
        guard let dev = Self.device, let q = dev.makeCommandQueue() else { return nil }
        do {
            let lib = try dev.makeLibrary(source: shader, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "vs")
            d.colorAttachments[0].pixelFormat = format
            func make(_ soft: Bool) throws -> MTLRenderPipelineState {
                var soft = soft; let v = MTLFunctionConstantValues(); v.setConstantValue(&soft, type: .bool, index: 0)
                d.fragmentFunction = try lib.makeFunction(name: "fs", constantValues: v)
                return try dev.makeRenderPipelineState(descriptor: d)
            }
            pipeline = try make(false); softly = try make(true)
        } catch { NSLog("Wams shader: \(error)"); return nil }
        queue = q
    }

    func draw(in view: EdgeView) {
        // When the graphics chip is behind, skip a frame rather than make the whole app wait for it.
        guard view.waiting < 2 else { view.skipped += 1; return }
        // Everything is worked out for the moment the frame will be seen, so its steps are even whenever the work gets done.
        let now = view.now
        let dt = Float(min(max(now - last, 0), 0.1)); last = now
        var (u, visible) = source(now)
        settle(&u, dt)
        shown += ((visible ? 1 : 0) - shown) * (1 - exp(-dt / 0.35))
        // Rise fast, fall slowly, so beats land but never strobe.
        for i in 0..<4 {
            let up = u.levels[i] > smooth[i]
            smooth[i] += (u.levels[i] - smooth[i]) * (1 - exp(-dt / (up ? 0.045 : 0.2)))
        }
        u.levels = smooth
        if u.time < 0 { u.time = held } else { u.time = Float(now - began); held = u.time }
        u.brightness *= shown
        u.size = SIMD2(Float(view.room.width), Float(view.room.height))
        u.notch = view.notch
        guard let pieces = view.fit(u) else { return }
        // Waiting for free surfaces can take a while, so it happens on the view's own queue and never holds up the app.
        let ready = u
        view.handOver()
        view.drawer.async { [weak self, weak view] in autoreleasepool {
            guard let self, let buf = self.queue.makeCommandBuffer() else { view?.handBack(); return }
            var u = ready
            for (piece, f, soft) in pieces {
                guard let drawable = piece.nextDrawable() else { continue }
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = drawable.texture
                pass.colorAttachments[0].loadAction = .dontCare
                pass.colorAttachments[0].storeAction = .store
                u.part = SIMD4(Float(f.minX), Float(f.minY), Float(f.width), Float(f.height))
                self.encode(&u, pass, buf, soft: soft)
                buf.present(drawable)
            }
            buf.addCompletedHandler { b in view?.handBack(b.gpuEndTime - b.gpuStartTime) }
            buf.commit()
        } }
    }

    private func encode(_ u: inout Uniforms, _ pass: MTLRenderPassDescriptor, _ buf: MTLCommandBuffer, soft: Bool = false) {
        guard let e = buf.makeRenderCommandEncoder(descriptor: pass) else { return }
        e.setRenderPipelineState(soft ? softly : pipeline)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }

    /// Draws one frame to an image, for testing.
    func snapshot(_ uniforms: Uniforms, soft: Bool = false) -> CGImage? {
        var u = uniforms
        u.part = SIMD4(0, 0, u.size.x, u.size.y)
        let w = Int(u.size.x), h = Int(u.size.y)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = .renderTarget; td.storageMode = .shared
        guard let tex = Self.device?.makeTexture(descriptor: td), let buf = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = tex
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        encode(&u, pass, buf, soft: soft)
        buf.commit(); buf.waitUntilCompleted()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let data = ctx.data else { return nil }
        tex.getBytes(data, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return ctx.makeImage()
    }
}

extension NSScreen {
    /// Where the camera housing is, measured from the screen's own left edge: left, right, height, roundness. Zero on screens without one.
    var housing: SIMD4<Float> {
        // `-tryNotch YES` pretends there is one, to see the light go around it on any Mac.
        if safeAreaInsets.top <= 0, UserDefaults.standard.bool(forKey: "tryNotch") { return Self.housing(width: frame.width, height: 32, left: frame.width / 2 - 93, right: frame.width / 2 - 93) }
        guard let l = auxiliaryTopLeftArea, let r = auxiliaryTopRightArea else { return SIMD4() }
        return Self.housing(width: frame.width, height: safeAreaInsets.top, left: l.width, right: r.width)
    }
    /// `left` and `right` are the widths of the usable space on each side.
    static func housing(width: Double, height: Double, left: Double, right: Double) -> SIMD4<Float> {
        guard height > 0, left > 0, right > 0, width - left - right > 40, height < 100 else { return SIMD4() }
        return SIMD4(Float(left), Float(width - right), Float(height), Float(height * 0.3))
    }
    /// Stays the same when the display is unplugged and plugged back in.
    var tideID: String {
        guard let n = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let id = CGDisplayCreateUUIDFromDisplayID(n.uint32Value)?.takeRetainedValue() else { return localizedName }
        return CFUUIDCreateString(nil, id) as String
    }
}

/// Calls back once per screen refresh, at most sixty times a second.
/// One quiet thread for the light.
private enum LightThread {
    private static let loop: CFRunLoop = {
        var found: CFRunLoop?; let ready = DispatchSemaphore(value: 0)
        let t = Thread { found = CFRunLoopGetCurrent(); RunLoop.current.add(Port(), forMode: .common); ready.signal(); while true { autoreleasepool { _ = RunLoop.current.run(mode: .default, before: .distantFuture) } } }
        t.name = "tidelight.light"; t.qualityOfService = .userInteractive; t.start(); ready.wait()
        return found!
    }()
    static func run(_ f: @escaping () -> Void) { CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue, f); CFRunLoopWakeUp(loop) }
}

/// The light's latest state, handed from the app to the light's own thread. If the app is busy, the light glides on by itself.
final class LightState {
    private let lock = NSLock()
    private var u = Uniforms(), lit = false, at = 0.0, speed = 0.0
    private var phase = 0.0, last = 0.0
    func set(_ u: Uniforms, _ lit: Bool, at: Double, speed: Double) { lock.withLock { self.u = u; self.lit = lit; self.at = at; self.speed = speed } }
    /// Where the light is at `now`. Between updates it coasts; when one arrives late it is steered back gently, never backwards.
    func get(_ now: Double) -> (Uniforms, Bool) {
        lock.withLock {
            var out = u
            let gap = min(max(now - at, 0), 2), dt = min(max(now - last, 0), 0.1), first = last == 0; last = now
            let want = Double(u.phase) + (gap < 0.05 ? speed * gap : speed * (0.05 + 0.3 * (1 - exp(-(gap - 0.05) / 0.3))))
            if first { phase = want }
            let v = gap < 0.05 ? speed : speed * exp(-(gap - 0.05) / 0.3)
            var off = want - phase - v * dt; off -= off.rounded()
            phase += max(0, v * dt + off * (1 - exp(-dt / 0.04)))
            phase -= phase.rounded(.down)
            out.phase = Float(phase)
            return (out, lit)
        }
    }
}

class PacedView: NSView {
    private var link: CADisplayLink?
    var isPaused = false { didSet { rest() } }
    /// Nothing is drawn while the view, or anything it sits in, is hidden.
    private func rest() { let r = isPaused || isHiddenOrHasHiddenAncestor; link?.isPaused = r; lead?.isPaused = r }
    override func viewDidHide() { super.viewDidHide(); rest() }
    override func viewDidUnhide() { super.viewDidUnhide(); rest() }
    var preferredFramesPerSecond = 60 { didSet { if oldValue != preferredFramesPerSecond { pace() } } }

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layerContentsRedrawPolicy = .never }
    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(refresh(_:)))
        if apart {
            lead = displayLink(target: self, selector: #selector(prompt(_:)))
            lead?.add(to: .main, forMode: .common)
            let l = link!; pace(); rest(); LightThread.run { l.add(to: .current, forMode: .common) }
        } else { pace(); rest(); link?.add(to: .main, forMode: .common) }
    }
    /// The light has a thread of its own, so menus, panels and layout can never make it stumble.
    var apart: Bool { false }
    /// On the main thread, just before each frame, for views that draw elsewhere.
    func ahead(_ time: Double) {}
    private var lead: CADisplayLink?
    @objc private func prompt(_ l: CADisplayLink) { ahead(l.targetTimestamp) }

    private func pace() { let f = Float(preferredFramesPerSecond); link?.preferredFrameRateRange = CAFrameRateRange(minimum: f / 2, maximum: f, preferred: f); if let l = link { lead?.preferredFrameRateRange = l.preferredFrameRateRange } }
    @objc private func refresh(_ l: CADisplayLink) {
        let began = CACurrentMediaTime(), gap = l.timestamp - shownAt
        shownAt = l.timestamp; now = l.targetTimestamp
        step()
        let took = CACurrentMediaTime() - began, usual = 1 / Double(max(preferredFramesPerSecond, 1))
        guard gap < 1 else { return }            // just started, or was resting
        frames += 1; work += took; longest = max(longest, took); widest = max(widest, gap)
        if gap > usual * 1.5 { late += Int((gap / usual).rounded()) - 1 }
        if frames >= 600 {
            beatLog.notice("\(String(describing: type(of: self)), privacy: .public) \(Int(self.wide), privacy: .public)pt: \(self.late, privacy: .public) late of \(self.frames, privacy: .public), longest gap \(Int(self.widest * 1000), privacy: .public)ms, work \(self.work / Double(self.frames) * 1000, format: .fixed(precision: 2), privacy: .public)ms usual \(self.longest * 1000, format: .fixed(precision: 1), privacy: .public)ms most, skipped \(self.skipped, privacy: .public), graphics \(self.chip / Double(self.frames) * 1000, format: .fixed(precision: 2), privacy: .public)ms")
            frames = 0; late = 0; work = 0; longest = 0; widest = 0; skipped = 0; chip = 0
        }
    }
    private(set) var wide = 0.0
    override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); wide = n.width }
    // How smoothly it is running, for the log.
    private var shownAt = 0.0, frames = 0, late = 0, work = 0.0, longest = 0.0, widest = 0.0
    private let guardian = NSLock()
    private var held_ = 0
    var skipped = 0, chip = 0.0
    /// Frames handed over and not yet shown. Counted without the main thread, so a busy app never looks like a busy graphics chip.
    var waiting: Int { guardian.withLock { held_ } }
    func handOver() { guardian.withLock { held_ += 1 } }
    func handBack(_ time: Double = 0) { guardian.withLock { held_ -= 1; chip += time } }
    let drawer = DispatchQueue(label: "tidelight.draw", qos: .userInteractive)
    /// When the frame being worked on will be seen.
    var now = CACurrentMediaTime()
    func step() {}
    /// The refresh link holds on to its view, so it must be let go by hand.
    func stop() {
        lead?.invalidate(); lead = nil
        if let l = link { if apart { LightThread.run { l.invalidate() } } else { l.invalidate() } }
        link = nil
    }

    static func surface() -> CAMetalLayer {
        let l = CAMetalLayer()
        l.device = GlowRenderer.device; l.pixelFormat = .bgra8Unorm; l.isOpaque = false; l.framebufferOnly = true
        l.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        l.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "frame": NSNull(), "contentsScale": NSNull()]
        return l
    }
}

/// The glow lives in strips along the edges, so the empty middle of the screen costs nothing. The crisp tube gets every
/// pixel; the soft light behind it has no detail to lose, so it is drawn coarsely and stretched.
final class EdgeView: PacedView {
    weak var renderer: GlowRenderer?
    private let desk = NSLock()
    private var pieces: [(CAMetalLayer, CGRect, Bool)] = [], depths = SIMD2<Double>(), laid = CGSize.zero, asked = false
    private var size_ = CGSize.zero
    /// The camera housing of this screen, set once before the light starts.
    var notch = SIMD4<Float>()
    var room: CGSize { desk.withLock { size_ } }
    override var apart: Bool { true }
    var tell: (Double) -> Void = { _ in }
    override func ahead(_ time: Double) { tell(time) }
    override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); desk.withLock { size_ = n } }

    override func step() { renderer?.draw(in: self) }

    /// How deep the tube and the soft light can ever reach with these settings, in points.
    static func depths(_ u: Uniforms) -> SIMD2<Double> {
        let loud = max(1.6, Double(max(u.levels.x, u.levels.y, u.levels.w)) * 1.05), side = Double(min(u.size.x, u.size.y))
        let band = Double(u.thickness) * 1.5 * 1.42 * (1 + 0.9 * loud), w = Double(u.reach) * 1.3 * (1 + 0.75 * loud + 0.15 * loud)
        func round(_ v: Double) -> Double { (v / 16).rounded(.up) * 16 }
        let all = min(side * 0.24 + 8, band + min(w * 3.2, side * 0.2) + 8)
        return SIMD2(min(round(band + 12), round(all) - 16), round(all))
    }

    /// The strips to draw in, or nothing for the moment while they are being laid out again on the main thread.
    func fit(_ u: Uniforms) -> [(CAMetalLayer, CGRect, Bool)]? {
        let want = Self.depths(u)
        return desk.withLock {
            // Growing is needed at once; shrinking only when the settings change a lot.
            if laid != size_ || want.y > depths.y || want.x > depths.x || want.y < depths.y - 48 || want.x < depths.x - 32, !asked {
                asked = true
                DispatchQueue.main.async { [weak self] in self?.lay(want) }
            }
            return pieces.isEmpty ? nil : pieces
        }
    }
    private func lay(_ want: SIMD2<Double>) {
        let size = bounds.size, native = window?.backingScaleFactor ?? 2, half = 0.5, plan = Self.plan(size, want, notch: notch)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        var layers = desk.withLock { pieces.map(\.0) }
        if layers.isEmpty { layers = plan.map { _ in Self.surface() }; layers.forEach { layer?.addSublayer($0) } }
        for (l, p) in zip(layers, plan) {
            let s = p.soft ? half : native
            l.frame = p.frame; l.contentsScale = s; l.magnificationFilter = .linear
            l.drawableSize = CGSize(width: max(1, (p.frame.width * s).rounded()), height: max(1, (p.frame.height * s).rounded()))
        }
        CATransaction.commit()
        desk.withLock { pieces = zip(layers, plan).map { ($0, $1.frame, $1.soft) }; depths = want; laid = size; asked = false }
    }

    /// Strips that cover the edges once: four for the tube, four just inside them for the soft light, and three more around a camera housing.
    static func plan(_ s: CGSize, _ d: SIMD2<Double>, notch: SIMD4<Float> = SIMD4()) -> [(frame: CGRect, soft: Bool)] {
        func ring(_ o: CGRect, _ t: Double) -> [CGRect] {
            [CGRect(x: o.minX, y: o.maxY - t, width: o.width, height: t), CGRect(x: o.minX, y: o.minY, width: o.width, height: t),
             CGRect(x: o.minX, y: o.minY + t, width: t, height: o.height - 2 * t), CGRect(x: o.maxX - t, y: o.minY + t, width: t, height: o.height - 2 * t)]
        }
        let all = CGRect(origin: .zero, size: s)
        guard notch.z > 0 else { return ring(all, d.x).map { ($0, false) } + ring(all.insetBy(dx: d.x, dy: d.x), d.y - d.x).map { ($0, true) } }
        // With a camera housing the tube needs one more strip, hanging around it, and the soft light at the top goes around that.
        let h = Double(notch.z).rounded(.up), soft = d.y - d.x, a = (Double(notch.x) - d.x).rounded(.down), b = (Double(notch.y) + d.x).rounded(.up)
        let top = s.height - d.x, low = top - h - soft, wide = s.width - 2 * d.x
        return ring(all, d.x).map { ($0, false) } + [
            (CGRect(x: a, y: top - h, width: b - a, height: h), false),
            (CGRect(x: d.x, y: low, width: a - d.x, height: h + soft), true), (CGRect(x: b, y: low, width: s.width - d.x - b, height: h + soft), true),
            (CGRect(x: a, y: low, width: b - a, height: soft), true), (CGRect(x: d.x, y: d.x, width: wide, height: soft), true),
            (CGRect(x: d.x, y: d.x + soft, width: soft, height: low - d.x - soft), true),
            (CGRect(x: s.width - d.x - soft, y: d.x + soft, width: soft, height: low - d.x - soft), true)]
    }
}

/// A click-through, see-through window covering one display.
final class GlowWindow: NSPanel {
    let renderer: GlowRenderer
    let metal: EdgeView
    let displayID: String

    init?(screen: NSScreen) {
        guard let r = GlowRenderer() else { return nil }
        renderer = r
        displayID = screen.tideID
        metal = EdgeView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = NSWindow.Level(NSWindow.Level.screenSaver.rawValue + 1)      // in front of the lyrics, whose background fills the lock screen
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        metal.renderer = r; metal.notch = screen.housing
        contentView = metal
        setFrame(screen.frame, display: false)
    }
    /// Up to the very top, beside the camera too.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
