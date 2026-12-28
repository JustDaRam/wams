import SwiftUI

/// The Wams W, on the same 1024-point square as the logo files in `logo/`.
/// The Dock icon and the menu bar both draw it from here.
enum Logo {
    /// Two numbers are a straight line to a point; four are a curve, its control point first.
    private static let steps: [[Double]] = [
        [574.9, 644.5], [512.4, 412.5], [449.1, 644.5], [441.7, 670.8, 437.3, 682.3],
        [433.0, 693.8, 422.2, 702.9], [411.3, 712.0, 393.4, 712.0], [378.9, 712.0, 369.5, 706.6], [360.2, 701.2, 354.3, 691.3],
        [348.5, 681.4, 344.8, 667.8], [341.2, 654.2, 338.3, 642.6], [273.9, 382.2], [268.1, 359.5, 268.1, 347.6],
        [268.1, 332.6, 278.6, 322.3], [289.2, 312.0, 304.7, 312.0], [326.1, 312.0, 333.5, 325.7], [340.9, 339.4, 346.4, 365.6],
        [397.1, 591.4], [453.8, 380.1], [460.2, 355.8, 465.2, 343.1], [470.2, 330.5, 481.5, 321.2],
        [492.9, 312.0, 512.4, 312.0], [532.2, 312.0, 543.1, 321.6], [554.1, 331.3, 558.3, 342.6], [562.5, 354.0, 569.7, 380.1],
        [626.9, 591.4], [677.6, 365.6], [681.3, 347.9, 684.6, 337.9], [687.9, 327.8, 695.9, 319.9],
        [704.0, 312.0, 719.3, 312.0], [734.6, 312.0, 745.2, 322.2], [755.9, 332.3, 755.9, 347.6], [755.9, 358.4, 750.1, 382.2],
        [685.7, 642.6], [679.2, 669.0, 674.8, 681.3], [670.4, 693.5, 660.0, 702.8], [649.6, 712.0, 630.6, 712.0],
        [612.7, 712.0, 601.8, 703.0], [591.0, 694.1, 586.8, 682.8], [582.6, 671.6, 574.9, 644.5],
    ]

    static let w: Path = {
        var p = Path()
        for (i, s) in steps.enumerated() {
            let end = CGPoint(x: s[s.count - 2], y: s[s.count - 1])
            if i == 0 { p.move(to: end) } else if s.count == 4 { p.addQuadCurve(to: end, control: CGPoint(x: s[0], y: s[1])) } else { p.addLine(to: end) }
        }
        p.closeSubpath()
        return p
    }()

    /// The plain W for the menu bar. macOS colors it to suit the bar.
    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let box = w.boundingRect, k = 16 / box.width
            c.translateBy(x: r.midX, y: r.midY); c.scaleBy(x: k, y: k); c.translateBy(x: -box.midX, y: -box.midY)
            c.addPath(w.cgPath); c.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Wams"
        return image
    }()
}
