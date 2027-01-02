import AppKit
import SwiftUI

/// Fundo das capturas: manchas suaves, para o vidro ter o que desfocar.
private struct Wallpaper: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.34), Color(red: 0.42, green: 0.36, blue: 0.47), Color(red: 0.80, green: 0.62, blue: 0.52)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                blob(Color(red: 0.36, green: 0.56, blue: 0.66), w * 0.55).position(x: w * 0.14, y: h * 0.62)
                blob(Color(red: 0.93, green: 0.75, blue: 0.55), w * 0.42).position(x: w * 0.82, y: h * 0.30)
                blob(Color(red: 0.24, green: 0.20, blue: 0.40), w * 0.50).position(x: w * 0.60, y: h * 1.02)
            }
        }
    }

    private func blob(_ color: Color, _ size: CGFloat) -> some View {
        Circle().fill(color).frame(width: size, height: size).blur(radius: size * 0.12)
    }
}

/// `--shot music|focus|history|full`: uma janela com dados de exemplo, para as imagens do README. Fecha sozinha.
func runShot(_ name: String) {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let model = Model()
    model.frozen = true
    model.expanded = true
    model.headphones = 80
    model.tab = Tab.allCases.first { "\($0)" == name } ?? .music
    model.track = Track(player: "Spotify", title: demoSong.title, artist: demoSong.artist, playing: true)
    model.artwork = sampleArtwork()
    model.setPosition(80, duration: 200)
    demoHistory()   // só em memória
    // O calendário mostra o mês com mais dias de exemplo.
    History.shared.month = Date().addingTimeInterval(-15 * 86400)

    var seen = Set<String>()
    let albums = History.shared.entries.sorted { $0.albumID < $1.albumID }.filter { seen.insert($0.albumID).inserted }
        .map { Album(id: $0.albumID, title: $0.title, cover: $0.cover, played: $0.albumID == "0") }
    model.focus.albums["Trabalhar"] = albums
    model.focus.chosen = albums.first
    var session = Session(minutes: Session.album, started: Date())
    session.albumLength = 2640
    session.listen(754)
    model.focus.session = session
    model.focus.remaining = session.remaining(at: Date()) ?? 0

    let size: CGSize
    let content: AnyView
    // Margem que se recorta depois, para a imagem não ficar com os cantos redondos da janela.
    let margin: CGFloat = 24
    if name == "full" {
        size = CGSize(width: 900 + 2 * margin, height: 620 + 2 * margin)
        content = AnyView(FullCoverView(model: model) {}.padding(margin).background(Color.black))
    } else {
        let card = Island.cardSize(model.tab)
        size = CGSize(width: card.width + 120 + 2 * margin, height: model.notch.height + Island.gap + card.height + 56 + 2 * margin)
        content = AnyView(ZStack(alignment: .top) { Wallpaper(); Island(model: model).padding(.top, margin) })
    }
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    window.title = "Ilha (captura)"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: content.frame(width: size.width, height: size.height).ignoresSafeArea())
    host.sizingOptions = []
    window.contentView = host
    window.setContentSize(size)
    window.center()
    window.makeKeyAndOrderFront(nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { app.terminate(nil) }
    app.run()
}
