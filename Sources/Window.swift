import SwiftUI

/// What's playing, on a piece of glass over the scene.
struct PlayerStrip: View {
    @ObservedObject var player: Player
    @ObservedObject var covers: CoverFinder
    let open: () -> Void

    var body: some View {
        Group {
            if let t = player.track {
                HStack(spacing: 16) {
                    if let a = covers.latest?.art {
                        Image(decorative: a.image, scale: 1).resizable().interpolation(.high).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.headline).lineLimit(1)
                        Text(t.artist).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }.frame(minWidth: 90, maxWidth: 190, alignment: .leading)
                    SongBar(player: player).frame(minWidth: 80)
                    HStack(spacing: 2) {
                        button("backward.fill", "Previous song", player.previous)
                        button(t.playing ? "pause.fill" : "play.fill", t.playing ? "Pause" : "Play", player.toggle, size: 22)
                        button("forward.fill", "Next song", player.next)
                        button("quote.bubble", "Open the lyrics window", open)
                    }
                }
            } else if player.linked {
                Text(player.note.isEmpty ? "Looking for your music." : player.note)
            } else {
                HStack {
                    Text("Show the song and control it from here.")
                    Spacer()
                    Button { player.link() } label: { Text("Link Spotify or Music").fontWeight(.semibold).padding(.horizontal, 14).frame(height: 32).background(.white.opacity(0.16), in: Capsule()) }.buttonStyle(Press())
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: 720, minHeight: 52, alignment: .leading)
        .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .task { while !Task.isCancelled { player.refresh(); try? await Task.sleep(for: .seconds(8)) } }
    }

    private func button(_ icon: String, _ name: String, _ act: @escaping () -> Void, size: Double = 16) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: size)).contentTransition(.symbolEffect(.replace)).frame(width: 38, height: 40).contentShape(Rectangle()) }
            .buttonStyle(Press()).help(name).accessibilityLabel(name)
    }
}

/// The settings on the left, and on the right the song over plain black, with the lyrics while they are being set.
struct MainWindow: View {
    let settings: Settings
    let app: AppController

    var body: some View {
        HStack(spacing: 0) {
            // Room at the top for the window's own buttons, so nothing runs into them.
            ControlPanel(settings: settings, app: app, inWindow: true).padding(.top, 30)
            Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
            ZStack(alignment: .bottom) {
                Previews(settings: settings, switches: settings.switches, app: app)
                PlayerStrip(player: app.player, covers: app.covers, open: app.openScreen).padding(16)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .background(.black)
        .frame(minWidth: 860, minHeight: 560)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }
}

private struct Previews: View {
    let settings: Settings
    @ObservedObject var switches: Switches
    let app: AppController
    var body: some View {
        Tabs(names: ["Light", "Lyrics", "Lock"], shown: switches.section, fills: true) { [settings, app] name in
            switch name {
            case "Lyrics": AnyView(LyricsView(settings: settings, switches: settings.switches, app: app).padding(.bottom, 110).padding(.top, 30))
            case "Lock": AnyView(LockPreview(settings: settings, switches: settings.switches, app: app).padding(.horizontal, 28).padding(.top, 44).padding(.bottom, 120).frame(maxWidth: .infinity, maxHeight: .infinity))
            default: AnyView(Color.clear)
            }
        }
    }
}
