import AppKit
import SwiftUI

/// Cartão "a tocar agora" pousado na secretária, por trás das janelas.
struct WidgetView: View {
    @ObservedObject var model: Model
    @ObservedObject var theme = Theme.shared
    static let size = CGSize(width: 300, height: 404)

    var body: some View {
        ZStack {
            background
            VStack(spacing: 12) {
                cover
                    .frame(width: 260, height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.45), radius: 16, y: 10)
                    .overlay(alignment: .topTrailing) {
                        Button { NotificationCenter.default.post(name: .showCover, object: nil) } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .bold))
                                .frame(width: 28, height: 28).background(Circle().fill(Color.black.opacity(0.45))).contentShape(Circle())
                        }
                        .buttonStyle(.plain).padding(8)
                        .help("Ecrã inteiro").accessibilityLabel("Ecrã inteiro")
                    }
                VStack(spacing: 2) {
                    Text(model.track?.title ?? "Nada a tocar").font(.system(size: 16, weight: .bold)).lineLimit(1)
                    Text(model.track?.artist ?? "Põe música no Spotify").font(.system(size: 12)).foregroundColor(.white.opacity(0.7)).lineLimit(1)
                }
                TrackBar(model: model, width: 260)
                PlayerButtons(model: model, size: 22)
            }
            .padding(20)
        }
        .foregroundColor(.white)
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.18)))
        .environment(\.colorScheme, .dark)
    }

    /// A própria capa, muito desfocada: o cartão fica com as cores do álbum.
    private var background: some View {
        ZStack {
            Color(white: 0.12)
            if let art = model.artwork {
                Image(nsImage: art).resizable().scaledToFill()
                    .frame(width: Self.size.width, height: Self.size.height)
                    .blur(radius: 45, opaque: true).saturation(1.4)
                Color.black.opacity(0.35)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())   // arrasta-se pelo fundo
    }

    private var cover: some View {
        Button { model.openPlayer() } label: {
            ZStack {
                if let art = model.artwork {
                    Image(nsImage: art).resizable().scaledToFill()
                } else {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note").font(.system(size: 60)).foregroundColor(theme.color)
                }
            }
            .frame(width: 260, height: 260)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Abrir a app de música")
    }
}

final class WidgetController {
    private final class Host: NSHostingView<WidgetView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    private let model: Model
    private(set) var panel: NSPanel?

    init(model: Model) { self.model = model }

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "widget") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "widget") }
    }

    func apply() {
        guard Self.enabled else { panel?.orderOut(nil); return }
        if panel == nil { panel = make() }
        panel?.orderFrontRegardless()
    }

    private func make() -> NSPanel {
        let size = WidgetView.size
        let p = NSPanel(contentRect: NSRect(origin: origin(), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Acima dos ícones da secretária e abaixo de todas as janelas.
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.canHide = false
        p.contentView = Host(rootView: WidgetView(model: model))
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: p, queue: .main) { [weak p] _ in
            if let o = p?.frame.origin { UserDefaults.standard.set([Double(o.x), Double(o.y)], forKey: "widgetOrigin") }
        }
        return p
    }

    /// A posição guardada, se ainda couber num ecrã; senão o canto inferior esquerdo.
    private func origin() -> NSPoint {
        if let saved = UserDefaults.standard.array(forKey: "widgetOrigin") as? [Double], saved.count == 2 {
            let frame = NSRect(origin: NSPoint(x: saved[0], y: saved[1]), size: WidgetView.size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) { return frame.origin }
        }
        let visible = NSScreen.screens[0].visibleFrame
        return NSPoint(x: visible.minX + 32, y: visible.minY + 32)
    }
}

func widgetSnapshot(_ path: String) {
    _ = NSApplication.shared
    let model = Model()
    model.track = Track(player: "Spotify", title: demoSong.title, artist: demoSong.artist, playing: true)
    model.artwork = sampleArtwork()
    model.setPosition(80, duration: 200)
    let view = NSHostingView(rootView: WidgetView(model: model))
    view.frame = NSRect(origin: .zero, size: WidgetView.size)
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func coverSnapshot(_ path: String) {
    _ = NSApplication.shared
    let model = Model()
    model.track = Track(player: "Spotify", title: demoSong.title, artist: demoSong.artist, playing: true)
    model.artwork = sampleArtwork()
    model.setPosition(80, duration: 200)
    let view = NSHostingView(rootView: FullCoverView(model: model) {})
    view.frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
