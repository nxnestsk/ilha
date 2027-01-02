import AppKit
import SwiftUI
import ServiceManagement

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    // Permite ficar por cima da barra de menus, colada ao topo do ecrã.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

/// A ilha com palmeira do logótipo, numa só cor: o macOS adapta-a à barra clara ou escura.
func menuBarIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
        // Usa as mesmas coordenadas do logótipo.
        let t = NSAffineTransform()
        t.scale(by: rect.width / 540)
        t.translateX(by: -256, yBy: -340)
        t.concat()
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 262, y: 342, width: 500, height: 120), xRadius: 60, yRadius: 60).fill()
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
        let trunk = NSBezierPath()
        trunk.move(to: pt(450, 450))
        trunk.curve(to: pt(550, 712), controlPoint1: pt(462, 570), controlPoint2: pt(500, 660))
        trunk.line(to: pt(606, 690))
        trunk.curve(to: pt(530, 450), controlPoint1: pt(556, 630), controlPoint2: pt(530, 560))
        trunk.close(); trunk.fill()
        let crown = pt(578, 706)
        for (tip, a, b) in [(pt(346, 686), pt(446, 846), pt(466, 718)), (pt(420, 850), pt(560, 884), pt(480, 766)),
                            (pt(650, 878), pt(636, 790), pt(528, 800)), (pt(786, 806), pt(668, 870), pt(668, 750)),
                            (pt(792, 640), pt(742, 790), pt(668, 676))] {
            let leaf = NSBezierPath()
            leaf.move(to: crown)
            leaf.curve(to: tip, controlPoint1: a, controlPoint2: a)
            leaf.curve(to: crown, controlPoint1: b, controlPoint2: b)
            leaf.close(); leaf.fill()
        }
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Ilha"
    return image
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = Model()
    var panel: IslandPanel!
    var statusItem: NSStatusItem!
    let loginItem = NSMenuItem(title: "Abrir ao iniciar sessão", action: #selector(toggleLogin), keyEquivalent: "")
    var ticks = 0
    var holdUntil = Date.distantPast
    var target = NSRect.zero
    var lastTab = Tab.music
    let snapper = SnapController()
    private var demoWindow: NSWindow?
    lazy var widget = WidgetController(model: model)
    lazy var fullCover = FullCoverController(model: model)
    let widgetItem = NSMenuItem(title: "Widget na secretária", action: #selector(toggleWidget), keyEquivalent: "")
    var bluetooth: BluetoothWatcher?
    var eyeTimer: Timer?
    let eyeItem = NSMenuItem(title: "Pausa para os olhos (20 min)", action: #selector(toggleEyes), keyEquivalent: "")

    /// O ecrã com notch, se houver; senão o principal.
    var screen: NSScreen { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens[0] }

    func applicationWillTerminate(_ notification: Notification) { FocusLog.shared.save() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false   // esconder as apps (⌘H, ambiente de trabalho) não leva a ilha
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: Island(model: model))
        host.sizingOptions = []   // a janela não muda de tamanho com o conteúdo
        panel.contentView = host
        panel.ignoresMouseEvents = true

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = menuBarIcon()
        let menu = NSMenu()
        menu.delegate = self
        widgetItem.target = self
        widgetItem.state = WidgetController.enabled ? .on : .off
        menu.addItem(widgetItem)
        let coverItem = NSMenuItem(title: "Capa em ecrã inteiro", action: #selector(showCover), keyEquivalent: "")
        coverItem.target = self
        menu.addItem(coverItem)
        NotificationCenter.default.addObserver(self, selector: #selector(showCover), name: .showCover, object: nil)
        eyeItem.target = self
        menu.addItem(eyeItem)
        let cityItem = NSMenuItem(title: "Cidade da meteorologia…", action: #selector(chooseCity), keyEquivalent: "")
        cityItem.target = self
        menu.addItem(cityItem)
        let historyItem = NSMenuItem(title: "Histórico de álbuns…", action: #selector(showHistory), keyEquivalent: "")
        historyItem.target = self
        menu.addItem(historyItem)
        NotificationCenter.default.addObserver(self, selector: #selector(showHistory), name: .showHistory, object: nil)
        NotificationCenter.default.addObserver(forName: .focusPhase, object: nil, queue: .main) { [weak self] note in
            guard let text = note.userInfo?["text"] as? String, let icon = note.userInfo?["icon"] as? String else { return }
            NSSound(named: "Glass")?.play()
            self?.model.show(icon, text, seconds: 8)
        }
        HotKey.register { [weak self] in self?.model.focus.toggleByShortcut() }
        History.shared.onPlay = { [weak self] item in self?.model.focus.replay(item) }
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: "Sair da Ilha", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        NotificationCenter.default.addObserver(forName: .timerFinished, object: nil, queue: .main) { [weak self] _ in
            self?.holdUntil = Date().addingTimeInterval(5)
        }
        model.readBattery()
        let demo = CommandLine.arguments.contains("--demo")
        if demo { showDemo() }
        layout()
        panel.orderFrontRegardless()
        if demo { return }
        let saved = model.focus.albums.values.flatMap { $0.map(\.cover) } + History.shared.entries.map(\.cover)
        Set(saved).forEach { _ = Covers.shared.image($0) }
        model.readMusic()
        model.readHeadphones()
        model.readCalendar()
        model.readWeather()
        widget.apply()
        setEyes(UserDefaults.standard.bool(forKey: "eyes"))
        bluetooth = BluetoothWatcher { [weak self] name in
            self?.model.show("dot.radiowaves.left.and.right", "\(name) ligado", seconds: 4)
        }

        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(timer, forMode: .common)
        // Reage logo ao rato, sem esperar pelo relógio.
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.hover() }
        NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in self?.hover(); return event }
    }

    private func showDemo() {
        let args = CommandLine.arguments
        let name = args.firstIndex(of: "--demo").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
        model.frozen = true
        model.tab = Tab.allCases.first { "\($0)" == name } ?? .music
        model.expanded = true
        model.track = Track(player: "Spotify", title: demoSong.title, artist: demoSong.artist, playing: true)
        model.artwork = sampleArtwork()
        model.setPosition(80, duration: 200)
        model.focus.albums["Trabalhar"] = demoAlbums()
        if model.tab == .history { demoHistory() }

        let backdrop = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.level = .floating
        backdrop.backgroundColor = NSColor(white: 0.16, alpha: 1)
        backdrop.orderFrontRegardless()
        demoWindow = backdrop
        // Fecha-se sozinho, para o fundo não ficar no ecrã.
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { NSApp.terminate(nil) }
    }

    // Clique no ícone da Dock: abre a ilha durante uns segundos.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        holdUntil = Date().addingTimeInterval(4)
        return false
    }

    func update() {
        ticks += 1
        if ticks % 4 == 0 { model.tick() }
        if ticks % 14 == 0 { model.readMusic(); model.focus.check() }
        if ticks % 70 == 0 { model.readHeadphones() }   // cerca de 10 s
        if ticks % 200 == 0 { model.readBattery(); model.readCalendar() }
        if ticks % 6000 == 0 { model.readWeather() }

        hover()
    }

    /// Abre e fecha a ilha conforme o rato. Corre no relógio e a cada movimento do rato.
    func hover() {
        // Ao mudar de separador o cartão muda de tamanho: dá tempo para o rato o acompanhar.
        if model.tab != lastTab {
            if lastTab == .history { holdUntil = Date().addingTimeInterval(2) }
            lastTab = model.tab
        }
        // Arrastar uma janela até ao notch tem prioridade sobre o resto.
        if snapper.update(model: model, screen: screen) {
            model.expanded = false
            layout()
            return
        }
        let mouse = NSEvent.mouseLocation
        let inside = target.insetBy(dx: -2, dy: -2).contains(mouse)
        let dragging = NSEvent.pressedMouseButtons != 0
        // Ao arrastar ficheiros até ao notch, abre logo no separador certo.
        if inside && !model.expanded && dragging { model.tab = .files }
        let open = inside || Date() < holdUntil || (model.expanded && dragging)
        if open != model.expanded {
            model.expanded = open
            if !open && model.tab == .history { model.tab = .focus; lastTab = .focus }
            if open {
                // As leituras esperam que a animação acabe, para não a engasgar.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.model.readBattery(); self?.model.readHeadphones(); self?.model.readMusic(); self?.model.readCalendar()
                }
            }
        }
        layout()
    }

    func layout() {
        let s = screen
        if let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea {
            model.notch = CGSize(width: s.frame.width - left.width - right.width, height: s.safeAreaInsets.top)
        }
        let size = model.snapping
            ? CGSize(width: SnapMetrics.card.width, height: model.notch.height + Island.gap + SnapMetrics.card.height)
            : model.expanded
            ? CGSize(width: Island.cardSize(model.tab).width,
                     height: model.notch.height + Island.gap + Island.cardSize(model.tab).height)
            : CGSize(width: max(Island.closedWidth(model), model.notice != nil ? 340 : 0), height: model.notch.height + (model.notice != nil ? Island.gap + 30 : 0))
        func top(_ size: CGSize) -> NSRect {
            NSRect(x: (s.frame.midX - size.width / 2).rounded(), y: s.frame.maxY - size.height, width: size.width, height: size.height)
        }
        target = top(size)
        // No modo --demo a janela tem o tamanho exato, para as capturas.
        let window = demoWindow != nil ? target : top(CGSize(width: 780, height: model.notch.height + Island.gap + 540))
        if panel.frame != window { panel.setFrame(window, display: true) }
        let outside = !target.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents != outside { panel.ignoresMouseEvents = outside }
    }

    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    func setEyes(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "eyes")
        eyeItem.state = on ? .on : .off
        eyeTimer?.invalidate()
        eyeTimer = on ? Timer.scheduledTimer(withTimeInterval: 20 * 60, repeats: true) { [weak self] _ in
            NSSound(named: "Glass")?.play()
            self?.model.show("eye", "Olha para longe durante 20 segundos", seconds: 20)
        } : nil
    }

    @objc func showCover() {
        holdUntil = .distantPast
        fullCover.show(on: screen)
    }

    @objc func toggleWidget() {
        WidgetController.enabled.toggle()
        widgetItem.state = WidgetController.enabled ? .on : .off
        widget.apply()
    }

    @objc func toggleEyes() { setEyes(eyeItem.state != .on) }

    @objc func chooseCity() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = UserDefaults.standard.string(forKey: "city") ?? ""
        let alert = NSAlert()
        alert.messageText = "Cidade da meteorologia"
        alert.informativeText = "O nome é enviado ao serviço Open-Meteo. Deixa vazio para desligar."
        alert.accessoryView = field
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        UserDefaults.standard.set(field.stringValue.trimmingCharacters(in: .whitespaces), forKey: "city")
        model.readWeather()
    }

    /// Abre a ilha no separador do histórico.
    @objc func showHistory() {
        History.shared.month = Date()
        History.shared.day = nil
        model.tab = .history
        holdUntil = Date().addingTimeInterval(6)
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
}

/// Canção usada nas capturas: `--song "Título" "Artista" capa.jpg`; sem isso, é inventada.
let demoSong: (title: String, artist: String, cover: String?) = {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: "--song"), args.count > i + 3 else { return ("Canção de exemplo", "Artista de exemplo", nil) }
    return (args[i + 1], args[i + 2], args[i + 3])
}()

func sampleArtwork() -> NSImage {
    if let path = demoSong.cover, let image = NSImage(contentsOfFile: path) { return image }
    return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
        NSGradient(colors: [NSColor(white: 0.45, alpha: 1), NSColor(white: 0.25, alpha: 1)])?.draw(in: rect, angle: 45)
        return true
    }
}

func demoAlbums() -> [Album] {
    var albums = (1...4).map { Album(id: "\($0)", title: "Exemplo \($0)", cover: "", played: $0 == 1) }
    if let cover = demoSong.cover {
        albums[0] = Album(id: "1", title: demoSong.title, cover: URL(fileURLWithPath: cover).absoluteString, played: true)
    }
    return albums
}

/// Desenha os três separadores em PNG, com dados de exemplo, sem tocar em nada.
func snapshot(_ folder: String) {
    _ = NSApplication.shared
    let model = Model()
    model.expanded = true
    model.readBattery()
    model.track = Track(player: "Spotify", title: demoSong.title, artist: demoSong.artist, playing: true)
    model.artwork = sampleArtwork()
    model.focus.albums["Trabalhar"] = demoAlbums()
    for tab in Tab.allCases {
        model.tab = tab
        let view = NSHostingView(rootView: Island(model: model))
        let card = Island.cardSize(tab)
        view.frame = NSRect(x: 0, y: 0, width: card.width, height: model.notch.height + Island.gap + card.height)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/ilha-\(tab).png"))
    }
}

func snapSnapshot(_ path: String) {
    _ = NSApplication.shared
    let model = Model()
    model.snapping = true
    model.snapTarget = SnapTarget(layout: 2, zone: 0)
    let view = NSHostingView(rootView: Island(model: model))
    view.frame = NSRect(x: 0, y: 0, width: SnapMetrics.card.width, height: model.notch.height + Island.gap + SnapMetrics.card.height)
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

@main
struct Main {
    static func main() {
        let args = CommandLine.arguments
        // Verificação: lê um link de álbum e mostra o nome, sem tocar nada.
        if let i = args.firstIndex(of: "--album-info"), args.count > i + 1, let id = albumIDs(in: args[i + 1]).first {
            let done = DispatchSemaphore(value: 0)
            albumInfo(id) { print($0.map { "\($0.title) | capa: \($0.cover.hasPrefix("https"))" } ?? "sem resposta"); done.signal() }
            _ = done.wait(timeout: .now() + 15)
            return
        }
        if let i = args.firstIndex(of: "--history-snapshot"), args.count > i + 1 { historySnapshot(args[i + 1]); return }
        // Desenha o ícone da barra, ampliado, para o verificar.
        if let i = args.firstIndex(of: "--menu-icon"), args.count > i + 1 {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 180, pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            menuBarIcon().draw(in: NSRect(x: 0, y: 0, width: 180, height: 180))
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[i + 1]))
            return
        }
        if let i = args.firstIndex(of: "--widget-snapshot"), args.count > i + 1 { widgetSnapshot(args[i + 1]); return }
        if let i = args.firstIndex(of: "--cover-snapshot"), args.count > i + 1 { coverSnapshot(args[i + 1]); return }
        if let i = args.firstIndex(of: "--shot"), args.count > i + 1 { runShot(args[i + 1]); return }
        if args.contains("--test-headphones") { exit(testHeadphones() ? 0 : 1) }
        if args.contains("--test-windows") { exit(testWindows() ? 0 : 1) }
        if args.contains("--test-colors") { exit(testColors() ? 0 : 1) }
        if args.contains("--test-snap") { exit(testSnap() ? 0 : 1) }
        if let i = args.firstIndex(of: "--snap-snapshot"), args.count > i + 1 { snapSnapshot(args[i + 1]); return }
        if args.contains("--test-session") { exit(testSession() ? 0 : 1) }
        if args.contains("--test-autonext") { exit(testAlbumWatch() ? 0 : 1) }
        if let i = args.firstIndex(of: "--snapshot"), args.count > i + 1 { snapshot(args[i + 1]); return }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Define o ícone da Dock diretamente, sem depender da cache do macOS.
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            app.applicationIconImage = icon
        }
        app.setActivationPolicy(.regular)
        app.run()
    }
}
