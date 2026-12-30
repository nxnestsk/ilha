import AppKit
import SwiftUI

extension Notification.Name { static let showCover = Notification.Name("ilha.showCover") }

/// A capa em grande, com o fundo nas cores do álbum. Sai com Esc ou no botão de fechar.
struct FullCoverView: View {
    @ObservedObject var model: Model
    @ObservedObject var theme = Theme.shared
    var close: () -> Void
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.height * 0.55, geo.size.width * 0.5)
            ZStack {
                Color.black
                if let art = model.artwork {
                    Image(nsImage: art).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 90, opaque: true).saturation(1.4)
                        .overlay(Color.black.opacity(0.45))
                        .id(ObjectIdentifier(art)).transition(.opacity)
                }
                VStack(spacing: 22) {
                    ZStack {
                        if let art = model.artwork {
                            Image(nsImage: art).resizable().scaledToFill()
                                .frame(width: side, height: side)
                                .id(ObjectIdentifier(art)).transition(.opacity)
                        } else {
                            Color.white.opacity(0.08)
                            Image(systemName: "music.note").font(.system(size: side * 0.3)).foregroundColor(theme.color)
                        }
                    }
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 24)
                    .scaleEffect(model.track?.playing == true || reduceMotion ? 1 : 0.94)
                    VStack(spacing: 6) {
                        Text(model.track?.title ?? "Nada a tocar").font(.system(size: 30, weight: .bold)).lineLimit(1)
                        Text(model.track?.artist ?? "Põe música no Spotify").font(.system(size: 18)).foregroundColor(.white.opacity(0.7)).lineLimit(1)
                    }
                    TrackBar(model: model, width: side)
                    PlayerButtons(model: model, size: 28)
                }
                .padding(40)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36).background(Circle().fill(Color.white.opacity(0.15))).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar")
                .help("Fechar (Esc)")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(28)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: model.artwork)
            .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.75), value: model.track?.playing)
        }
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
    }
}

/// Barra de progresso da faixa, usada no cartão, no widget e no ecrã inteiro.
struct TrackBar: View {
    @ObservedObject var model: Model
    @ObservedObject var theme = Theme.shared
    let width: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Capsule().fill(Color.white.opacity(0.22))
                .overlay(alignment: .leading) { Capsule().fill(theme.color).frame(width: width * model.playbackFraction(at: context.date)) }
                .frame(width: width, height: 4)
                .clipShape(Capsule())
        }
    }
}

struct PlayerButtons: View {
    @ObservedObject var model: Model
    let size: CGFloat

    var body: some View {
        let playing = model.track?.playing == true
        HStack(spacing: size * 1.2) {
            button("backward.fill", "Anterior", size * 0.7, "previous track")
            button(playing ? "pause.fill" : "play.fill", playing ? "Pausar" : "Tocar", size, "playpause")
            button("forward.fill", "Seguinte", size * 0.7, "next track")
        }
        .disabled(model.track == nil)
        .opacity(model.track == nil ? 0.4 : 1)
    }

    private func button(_ icon: String, _ label: String, _ points: CGFloat, _ command: String) -> some View {
        Button { model.control(command) } label: {
            Image(systemName: icon).font(.system(size: points, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size * 1.5, height: size * 1.3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

final class FullCoverController {
    private final class CoverWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }
    private let model: Model
    private(set) var window: NSWindow?
    private var monitor: Any?

    init(model: Model) { self.model = model }

    private var fade: TimeInterval { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.3 }

    func show(on screen: NSScreen) {
        guard window == nil else { return }
        let w = CoverWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        w.backgroundColor = .black
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.contentView = NSHostingView(rootView: FullCoverView(model: model) { [weak self] in self?.close() })
        w.setFrame(screen.frame, display: true)
        w.alphaValue = 0
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = fade; w.animator().alphaValue = 1 }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            self?.close()
            return nil
        }
        model.readMusic()
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard let w = window else { return }
        window = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = fade; w.animator().alphaValue = 0 }, completionHandler: { w.orderOut(nil) })
    }
}

/// Abre o widget e o ecrã inteiro por um instante e confirma posição, camada e fecho com Esc.
func testWindows() -> Bool {
    let app = NSApplication.shared
    let model = Model()
    var checks: [(String, Bool)] = []
    func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    let wasEnabled = WidgetController.enabled
    WidgetController.enabled = true
    let widget = WidgetController(model: model)
    widget.apply()
    wait(0.3)
    let panel = widget.panel
    checks.append(("widget visível num ecrã", panel?.isVisible == true && NSScreen.screens.contains { $0.frame.intersects(panel!.frame) }))
    checks.append(("widget por trás das janelas", (panel?.level.rawValue ?? 0) < NSWindow.Level.normal.rawValue))
    WidgetController.enabled = false
    widget.apply()
    checks.append(("widget esconde-se", panel?.isVisible == false))
    WidgetController.enabled = wasEnabled

    let cover = FullCoverController(model: model)
    cover.show(on: NSScreen.screens[0])
    wait(0.5)
    let window = cover.window
    checks.append(("capa ocupa o ecrã todo", window?.frame == NSScreen.screens[0].frame))
    if let window, let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                             context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
        app.postEvent(esc, atStart: false)
        if let event = app.nextEvent(matching: .keyDown, until: Date().addingTimeInterval(1), inMode: .default, dequeue: true) { app.sendEvent(event) }
    }
    wait(0.6)
    checks.append(("Esc fecha a capa", cover.window == nil && window?.isVisible == false))
    cover.close()
    for (name, ok) in checks { print(ok ? "ok    " : "FALHA ", name) }
    return checks.allSatisfy { $0.1 }
}
