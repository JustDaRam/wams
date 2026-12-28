import SwiftUI
import MetalKit

/// The playing song's album cover, kept in memory only.
struct Cover { var key: String, picture: MTLTexture, title: String, artist: String, art: Art? = nil
    /// The cover for windows: as it is, stretched wide with softly mirrored sides, its strongest color, and two colors for the light.
    struct Art { var image: CGImage, wide: CGImage, tone: SIMD4<Float>, ring: (low: SIMD4<Float>, high: SIMD4<Float>) }
}

final class CoverFinder: ObservableObject {
    private(set) var cover: Cover?
    /// The last cover found, kept until the next song's has arrived.
    @Published var latest: Cover?
    private var asked = ""
    private let queue = DispatchQueue(label: "tidelight.cover", qos: .utility)

    /// Spotify gives an address on its own picture servers; nothing else is ever fetched.
    static func allowed(_ s: String) -> URL? {
        guard let u = URL(string: s), u.scheme == "https", let h = u.host, h.hasSuffix(".scdn.co") || h.hasSuffix(".spotifycdn.com") else { return nil }
        return u
    }

    /// Spotify names a 640-pixel picture. The same servers usually hold the full one, up to 2,000, which a big screen needs.
    static func sizes(_ s: String) -> [URL] {
        let small = "/image/ab67616d0000b273"
        return [s.contains(small) ? s.replacingOccurrences(of: small, with: "/image/ab67616d000082c1") : nil, s].compactMap { $0.flatMap(allowed) }
    }
    /// The first of these that turns out to be a picture.
    private static func fetch(_ from: ArraySlice<URL>, _ done: @escaping (Data?) -> Void) {
        guard let u = from.first else { return done(nil) }
        URLSession.shared.dataTask(with: URLRequest(url: u, timeoutInterval: from.count > 1 ? 6 : 15)) { d, r, _ in
            if let d, (r as? HTTPURLResponse)?.statusCode == 200, d.count < 8_000_000, NSBitmapImageRep(data: d) != nil { done(d) } else { fetch(from.dropFirst(), done) }
        }.resume()
    }

    func update(_ t: Track?, on: Bool, source: String?) {
        guard on, let t else { if !on { cover = nil; asked = "" }; return }
        guard t.key != asked else { return }
        asked = t.key; cover = nil
        let done: (Data?) -> Void = { [weak self] d in
            let picture = d.flatMap { $0.count < 8_000_000 ? NSBitmapImageRep(data: $0)?.cgImage : nil }
            let made = picture.flatMap { i in Self.texture(i).map { ($0, Self.art(i)) } }
            Self.filter.clearCaches()
            DispatchQueue.main.async {
                guard let self, self.asked == t.key else { return }
                self.cover = made.map { Cover(key: t.key, picture: $0.0, title: t.title, artist: t.artist, art: $0.1) }
                self.latest = self.cover
                beatLog.notice("cover \(made == nil ? "missing" : "ready", privacy: .public) from \(picture?.width ?? 0, privacy: .public) pixels")
            }
        }
        let from = Self.sizes(t.art)
        if !from.isEmpty { Self.fetch(from[...], done)
        } else if source == "Music" {
            queue.async {
                // Answers as «data tdta4D4D…», which is the picture in hexadecimal.
                let out = Player.run("tell application \"Music\" to get raw data of artwork 1 of current track").0
                done(Self.unhex(out))
            }
        } else { done(nil) }
    }

    static func unhex(_ s: String) -> Data? {
        guard s.hasPrefix("«data "), s.hasSuffix("»") else { return nil }
        let hex = Array(s.dropFirst(10).dropLast().utf8)
        func v(_ c: UInt8) -> UInt8? { c >= 48 && c <= 57 ? c - 48 : c >= 65 && c <= 70 ? c - 55 : c >= 97 && c <= 102 ? c - 87 : nil }
        guard hex.count > 1, hex.count % 2 == 0 else { return nil }
        var out = Data(capacity: hex.count / 2)
        for i in stride(from: 0, to: hex.count, by: 2) { guard let a = v(hex[i]), let b = v(hex[i + 1]) else { return nil }; out.append(a << 4 | b) }
        return out
    }

    private static let filter = CIContext(options: [.cacheIntermediates: false])
    static func art(_ image: CGImage) -> Cover.Art? {
        let m = Double(min(image.width, image.height)), n = min(max(m, 1000), 1600).rounded(), z = n / 1000, space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let square = image.cropping(to: CGRect(x: (Double(image.width) - m) / 2, y: (Double(image.height) - m) / 2, width: m, height: m)),
              let c = CGContext(data: nil, width: Int(n) * 3, height: Int(n), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        // Mirrored on both sides, so the edges carry on without a seam.
        for k in 0..<3 {
            c.saveGState(); c.translateBy(x: Double(k) * n + (k == 1 ? 0 : n), y: 0); c.scaleBy(x: k == 1 ? 1 : -1, y: 1)
            c.draw(square, in: CGRect(x: 0, y: 0, width: n, height: n)); c.restoreGState()
        }
        guard let row = c.makeImage() else { return nil }
        let sharp = CIImage(cgImage: row), soft = sharp.clampedToExtent().applyingGaussianBlur(sigma: 46 * z).cropped(to: sharp.extent)
        func ramp(_ clear: Double, _ solid: Double) -> CIImage {
            CIFilter(name: "CISmoothLinearGradient", parameters: ["inputPoint0": CIVector(x: clear, y: 0), "inputPoint1": CIVector(x: solid, y: 0), "inputColor0": CIColor.black, "inputColor1": CIColor.white])!.outputImage!.cropped(to: sharp.extent)
        }
        let mask = ramp(960 * z, 1130 * z).applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": ramp(2040 * z, 1870 * z)])
        let mixed = sharp.applyingFilter("CIBlendWithMask", parameters: ["inputBackgroundImage": soft, "inputMaskImage": mask])
        guard let wide = filter.createCGImage(mixed, from: sharp.extent, format: .RGBA8, colorSpace: space) else { return nil }
        return Cover.Art(image: crisp(square), wide: wide, tone: tone(square), ring: ring(square))
    }

    /// Enlarged once with care and sharpened a little, so it holds up when it fills a big screen.
    static func crisp(_ square: CGImage, to n: Double = 2400) -> CGImage {
        let k = n / Double(square.width); guard k > 1 else { return square }
        let big = CIImage(cgImage: square).clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": k])
            .applyingFilter("CIUnsharpMask", parameters: ["inputRadius": 1.1 * k, "inputIntensity": 0.55])
        return filter.createCGImage(big, from: CGRect(x: 0, y: 0, width: n, height: n), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? square
    }

    /// The cover's colors added up in twelve hues around the wheel; the last number of each is its weight. Grays don't count, nor colors fainter than `faint` or, next to their own brightness, paler than `pale`.
    private static func hues(_ image: CGImage, faint: Float = 0.12, pale: Float = 0) -> [SIMD4<Float>] {
        var sums = [SIMD4<Float>](repeating: SIMD4(), count: 12)
        let n = 32
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return sums }
        c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let px = c.data?.assumingMemoryBound(to: UInt8.self) else { return sums }
        for i in 0..<n * n {
            let v = SIMD3(Float(px[i * 4]), Float(px[i * 4 + 1]), Float(px[i * 4 + 2])) / 255, top = v.max(), low = v.min(), d = top - low
            guard d > faint, d > top * pale else { continue }
            let h = top == v.x ? (v.y - v.z) / d : top == v.y ? 2 + (v.z - v.x) / d : 4 + (v.x - v.y) / d, w = d * d
            sums[Int(((h + 6.25) * 2).rounded(.down)) % 12] += SIMD4(v * w, w)
        }
        return sums
    }

    /// The cover's strongest color, light enough to read on something dark. White when it has none.
    static func tone(_ image: CGImage) -> SIMD4<Float> {
        guard let best = hues(image).max(by: { $0.w < $1.w }), best.w > 2 else { return SIMD4(1, 1, 1, 1) }
        let v = best / best.w, r = LyricLook.readable(SIMD4(v.x, v.y, v.z, 1))
        return r + (SIMD4(1, 1, 1, 1) - r) * 0.18
    }

    /// Two colors for the light: the cover's strongest, and the strongest that is clearly a different hue.
    /// A cover with one hue gets a paler shade of it as its second; one without any gets white.
    static func ring(_ image: CGImage) -> (low: SIMD4<Float>, high: SIMD4<Float>) {
        let sums = hues(image, faint: 0.05, pale: 0.25)       // a dim glow on a black cover is still its color
        guard let i = sums.indices.max(by: { sums[$0].w < sums[$1].w }), sums[i].w > 0.3 else { return (SIMD4(0.78, 0.82, 0.88, 1), SIMD4(1, 1, 1, 1)) }
        // Light can't be dark or muddy, so each color is brought to full strength and made a little purer.
        func bright(_ s: SIMD4<Float>) -> SIMD4<Float> {
            let c = SIMD3(s.x, s.y, s.z) / s.w, v = c / max(c.max(), 0.01), pure = 1 - v.min(), k = min(1.35, 0.92 / max(pure, 0.01))
            let out = SIMD3<Float>(repeating: 1) - (SIMD3<Float>(repeating: 1) - v) * max(k, 1)
            return SIMD4(out.x, out.y, out.z, 1)
        }
        let low = bright(sums[i])
        let far = sums.indices.filter { let d = abs($0 - i); return min(d, 12 - d) >= 2 && sums[$0].w > max(0.15, sums[i].w * 0.06) }
        if let j = far.max(by: { sums[$0].w < sums[$1].w }) { return (low, bright(sums[j])) }
        return (low, low + (SIMD4(1, 1, 1, 1) - low) * 0.55)
    }

    static func texture(_ image: CGImage) -> MTLTexture? {
        let n = 1000
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Fill the square; covers that aren't square lose a little at the sides.
        let k = Double(n) / Double(min(image.width, image.height)), w = Double(image.width) * k, h = Double(image.height) * k
        c.interpolationQuality = .high; c.draw(image, in: CGRect(x: (Double(n) - w) / 2, y: (Double(n) - h) / 2, width: w, height: h))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: false)
        guard let t = GlowRenderer.device?.makeTexture(descriptor: d), let data = c.data else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: data, bytesPerRow: n * 4)
        return t
    }

    /// The lock screen: cover, title and artist on the left, words on the right. Without words the cover takes the middle.
    static func layout(_ size: CGSize, words: Bool) -> (cover: CGRect, words: CGRect) {
        let side = min(size.height * 0.34, size.width * 0.27), x = words ? size.width * 0.25 : size.width / 2, y = size.height * 0.5
        return (CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side), CGRect(x: size.width * 0.43, y: size.height * 0.27, width: size.width * 0.54, height: size.height * 0.52))
    }
}
