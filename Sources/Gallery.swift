import SwiftUI

extension LyricStyle {
    /// Type large enough to read in a small picture. The phone screens set their own sizes.
    var tileSize: Double {
        switch self {
        case .messages, .payments, .map, .alerts: return 56
        case .record, .rose, .web, .branches: return 62
        case .billboard, .wall: return 74
        case .code, .board, .plan, .studio, .neon, .showreel, .skyline, .space: return 100
        default: return 88
        }
    }
}

/// Every style at once, each moving. Only the ones in view are drawn.
struct StyleGallery: View {
    @ObservedObject var settings: Settings
    let app: AppController, tone: Color, done: () -> Void
    @Namespace private var ring

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 380), spacing: 18)], alignment: .leading, spacing: 18) {
                    ForEach(LyricStyle.groups, id: \.name) { g in
                        Section { ForEach(g.styles, id: \.self) { tile($0).id($0) } } header: {
                            Text(g.name).font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14)
                        }
                    }
                }
                .padding(.horizontal, 28).padding(.top, 48).padding(.bottom, 32)
            }
            .scrollIndicators(.never)
            // Tiles fade before they reach the window's buttons.
            .mask { VStack(spacing: 0) { LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 62); Color.black } }
            .onAppear { scroll.scrollTo(settings.screenStyle, anchor: .center) }
            .onChange(of: settings.screenStyle) { _, s in withAnimation(Motions.glide) { scroll.scrollTo(s) } }
        }
        .background(Color(hex: 0x0C0D11).opacity(0.985))
        .animation(Motions.glide, value: settings.screenStyle)
    }

    private func tile(_ s: LyricStyle) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous), on = settings.screenStyle == s
        return Button { settings.screenStyle = s; done() } label: {
            VStack(alignment: .leading, spacing: 9) {
                LyricsSurfaceView(app: app, place: .tile(s)).allowsHitTesting(false)
                    .aspectRatio(1.6, contentMode: .fit)
                    .background(LinearGradient(colors: [tone.opacity(0.26), tone.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .background(Color(hex: 0x15171D)).clipShape(shape)
                    .overlay { if on { shape.stroke(.white, lineWidth: 2.5).padding(-4).matchedGeometryEffect(id: "chosen", in: ring) } }
                Text(s.rawValue).font(.system(size: 13, weight: on ? .semibold : .medium)).foregroundStyle(.white.opacity(on ? 1 : 0.7))
            }.contentShape(Rectangle())
        }
        .buttonStyle(Press(depth: 0.97)).accessibilityLabel(s.rawValue).accessibilityAddTraits(on ? .isSelected : [])
    }
}
