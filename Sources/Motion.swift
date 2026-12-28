import SwiftUI

/// Every movement in the interface comes from this short list, so the whole app moves like one thing.
/// Each starts softly, does most of its travel early and takes its time to settle. Nothing bounces more than a hair.
enum Motions {
    private static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private static func pick(_ a: Animation) -> Animation { still ? .linear(duration: 0.15) : a }
    /// Presses, hovers, small things.
    static var touch: Animation { pick(.spring(duration: 0.24, bounce: 0.12)) }
    /// One thing taking another's place: sections, words, buttons.
    static var glide: Animation { pick(.spring(duration: 0.38, bounce: 0)) }
    /// Large things changing shape: the cover filling the window, the settings sliding away.
    static var sweep: Animation { pick(.spring(duration: 0.62, bounce: 0.06)) }
    /// Colors and pictures melting into each other.
    static var melt: Animation { pick(.easeInOut(duration: 0.55)) }

    /// How far a value has to go in one frame to arrive smoothly.
    static func ease(_ dt: Double, _ time: Double) -> Double { 1 - exp(-dt / time) }
}

/// Gives under the finger and lights up under the pointer.
struct Press: ButtonStyle {
    var depth = 0.9
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, depth: depth) }
    private struct Face: View {
        let configuration: Configuration, depth: Double
        @State private var over = false
        var body: some View {
            configuration.label
                .brightness(over ? 0.12 : 0)
                .scaleEffect(configuration.isPressed ? depth : over ? 1.04 : 1)
                .animation(Motions.touch, value: configuration.isPressed).animation(Motions.touch, value: over)
                .onHover { over = $0 }
        }
    }
}

extension AnyTransition {
    /// Comes up out of a blur as the old one leaves the same way.
    static var swap: AnyTransition { AnyTransition(.blurReplace(.downUp)) }
    /// Gone before anything can slide across it, and back only once there is room.
    static var clear: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.16)), removal: .opacity.animation(.easeOut(duration: 0.09)))
    }
}
