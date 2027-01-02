import SwiftUI
import UniformTypeIdentifiers

struct NotchShape: Shape {
    var flare: CGFloat = 7
    var radius: CGFloat = 12
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - flare, y: r.minY + flare), control: CGPoint(x: r.maxX - flare, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - flare, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: r.maxX - flare - radius, y: r.maxY), control: CGPoint(x: r.maxX - flare, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + flare + radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + flare, y: r.maxY - radius), control: CGPoint(x: r.minX + flare, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + flare, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY), control: CGPoint(x: r.minX + flare, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Barras de som que se mexem enquanto a música toca.
struct Equalizer: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule().frame(width: 2.5, height: 4 + 9 * abs(sin(t * (2.6 + Double(i) * 0.7) + Double(i))))
                }
            }
            .frame(width: 18, height: 14)
        }
    }
}

/// Medidas e cores num só sítio. Monocromático; a cor só aparece quando informa algo.
enum Style {
    static let secondary = Color.white.opacity(0.55)
    static let surface = Color.white.opacity(0.10)
    static let corner: CGFloat = 12
    static var accent: Color { Theme.shared.color }
}

/// Realce ao passar o rato e resposta ao clique.
struct SoftButton: ButtonStyle {
    var selected = false
    var filled = false

    struct Highlight: View {
        let configuration: Configuration
        let selected: Bool
        let filled: Bool
        @StateObject var hover = Hover()
        var body: some View {
            configuration.label
                .background(Capsule().fill(Color.white.opacity(selected ? 0.16 : hover.on ? 0.10 : filled ? 0.08 : 0)))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hover.on)
                .onHover { hover.on = $0 }
        }
    }
    final class Hover: ObservableObject { @Published var on = false }

    func makeBody(configuration: Configuration) -> some View {
        Highlight(configuration: configuration, selected: selected, filled: filled)
    }
}

/// Desfoque para versões do macOS sem Liquid Glass.
struct Blur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct Island: View {
    @ObservedObject var model: Model
    @ObservedObject var theme = Theme.shared
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    static let gap: CGFloat = 6
    /// O histórico precisa de um cartão maior do que os outros separadores.
    static func cardSize(_ tab: Tab) -> CGSize {
        switch tab {
        case .history: return CGSize(width: 740, height: 500)
        case .windows: return CGSize(width: 600, height: 196)
        case .focus: return CGSize(width: 500, height: 196)
        case .music: return CGSize(width: 540, height: 262)
        default: return CGSize(width: 500, height: 164)
        }
    }

    var showsCard: Bool { model.expanded || model.snapping }

    /// Largura da ilha fechada: o notch, mais as "asas" quando há algo a mostrar.
    static func closedWidth(_ model: Model) -> CGFloat { model.notch.width + 14 + (model.active ? 88 : 0) }

    var card: CGSize { model.snapping ? SnapMetrics.card : Self.cardSize(model.tab) }

    var body: some View {
        VStack(spacing: Self.gap) {
            closed
            if showsCard {
                Group {
                    if model.snapping { SnapPicker(target: model.snapTarget) } else { open }
                }
                .frame(width: card.width, height: card.height, alignment: .top)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .background(glass)
                // Nasce do notch e volta para lá.
                .transition(.scale(scale: 0.4, anchor: .top).combined(with: .opacity))
            } else if let notice = model.notice {
                HStack(spacing: 6) {
                    if notice.icon == "headphones", model.artwork != nil { cover(size: 18, corner: 4) }
                    else { Image(systemName: notice.icon) }
                    Text(notice.text).lineLimit(1)
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 14).frame(height: 30)
                .background(Capsule().fill(Color.black.opacity(0.85)))
                .transition(.scale(scale: 0.6, anchor: .top).combined(with: .opacity))
            }
        }
        .animation(motion, value: model.expanded)
        .animation(motion, value: model.snapping)
        .animation(motion, value: model.tab)
        .animation(motion, value: model.active)
        .animation(motion, value: model.notice?.id)
        .animation(motion, value: model.artwork)
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    var motion: Animation? { reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86) }

    /// Vidro translúcido, um toque da cor da capa e um rebordo de luz.
    var glass: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return ZStack {
            if #available(macOS 26.0, *) {
                Color.clear.glassEffect(.regular.tint(.black.opacity(0.35)), in: shape)
            } else {
                Blur().clipShape(shape)
                shape.fill(Color.black.opacity(0.3))
            }
            // Garante contraste do texto, mesmo sobre janelas claras.
            shape.fill(Color.black.opacity(model.tab == .history || model.snapping ? 0.72 : 0.5))
            if let soft = model.backdrop {
                Color.clear
                    .overlay(Image(nsImage: soft).resizable().scaledToFill().saturation(1.6).opacity(model.tab == .music && !model.snapping ? 0.6 : 0.25))
                    .clipShape(shape)
            }
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08), .white.opacity(0.22)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
    }

    @ViewBuilder func cover(size: CGFloat, corner: CGFloat) -> some View {
        if let art = model.artwork {
            Image(nsImage: art).resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: corner))
        } else {
            Image(systemName: "music.note").font(.system(size: size * 0.4))
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: corner).fill(Style.surface))
        }
    }

    var closed: some View {
        HStack(spacing: 0) {
            if model.focus.remaining > 0 {
                if model.focus.session?.onBreak == true {
                    Image(systemName: "cup.and.saucer.fill").foregroundColor(Style.accent)
                } else if model.artwork != nil {
                    cover(size: max(model.notch.height - 12, 16), corner: 5)
                } else if let album = model.focus.chosen, !album.cover.isEmpty {
                    let side = max(model.notch.height - 12, 16)
                    Cover(url: album.cover).frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 5))
                } else {
                    Image(systemName: "headphones").foregroundColor(Style.accent)
                }
                Spacer()
                Text(clock(model.focus.remaining)).monospacedDigit()
            } else if model.remaining > 0 {
                ring(size: 14, line: 2.5)
                Spacer()
                Text(model.timerText).monospacedDigit().foregroundColor(Style.accent)
            } else if model.track?.playing == true {
                cover(size: max(model.notch.height - 12, 16), corner: 5)
                Spacer()
                Equalizer().foregroundColor(Style.accent)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 17)
        .opacity(showsCard ? 0 : 1)
        .frame(width: showsCard ? model.notch.width + 14 : Self.closedWidth(model), height: model.notch.height)
        .clipped()
        .background(NotchShape().fill(Color.black))
    }

    var open: some View {
        VStack(spacing: 10) {
            header
            ZStack {
                Group {
                    switch model.tab {
                case .music: music
                case .focus: FocusView(focus: model.focus)
                case .files: files
                case .timer: timer
                case .calendar: calendar
                case .windows: windows
                case .history: HistoryView(history: .shared)
                    }
                }
                .frame(width: Self.cardSize(model.tab).width - 36, height: Self.cardSize(model.tab).height - 62)
                .id(model.tab)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    var header: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases, id: \.self) { t in
                Button { model.tab = t } label: {
                    Image(systemName: t.icon)
                        .scaleEffect(model.tab == t && !reduceMotion ? 1.15 : 1)
                        .animation(motion, value: model.tab)
                        .foregroundColor(model.tab == t ? Style.accent : Style.secondary)
                        .frame(width: 27, height: 22)
                }
                .buttonStyle(SoftButton(selected: model.tab == t))
                .help(t.rawValue)
                .accessibilityLabel(t.rawValue)
            }
            Spacer()
            if let w = model.weather { Text(w).padding(.trailing, 4) }
            Button { model.toggleAwake() } label: {
                Image(systemName: "cup.and.saucer.fill").foregroundColor(model.awake ? Style.accent : Style.secondary)
                    .frame(width: 28, height: 22)
            }
            .buttonStyle(SoftButton(selected: model.awake))
            .help("Manter acordado")
            .accessibilityLabel("Manter acordado")
            if let level = model.headphones {
                HStack(spacing: 3) {
                    Image(systemName: "headphones")
                    Text("\(level)%")
                }
                .foregroundColor(level <= 20 ? .red : Style.secondary)
                .padding(.trailing, 4)
                .help("Bateria dos fones")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Bateria dos fones \(level)%")
            }
            Text(model.now, format: .dateTime.hour().minute())
            if let b = model.battery {
                Text("·").foregroundColor(Style.secondary)
                if model.charging { Image(systemName: "bolt.fill").foregroundColor(.green) }
                Text("\(b)%").foregroundColor(b <= 20 && !model.charging ? .red : Style.secondary)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .monospacedDigit()
        .frame(height: 24)
    }

    func control(_ icon: String, _ label: String, size: CGFloat, filled: Bool = false, _ command: String) -> some View {
        Button { model.control(command) } label: {
            Image(systemName: icon).font(.system(size: size * 0.42, weight: .semibold)).frame(width: size, height: size)
                .foregroundColor(filled ? Style.accent : .white)
        }
        .buttonStyle(SoftButton(filled: filled))
        .accessibilityLabel(label)
    }

    func tile(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 22)).foregroundColor(Style.secondary)
            .frame(width: 56, height: 56)
            .background(RoundedRectangle(cornerRadius: Style.corner).fill(Style.surface))
    }

    func message(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            tile(icon)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundColor(Style.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder var music: some View {
        if let t = model.track {
            HStack(spacing: 18) {
                Button { model.openPlayer() } label: {
                    ZStack {
                        cover(size: 180, corner: 18)
                            .id(model.artwork.map(ObjectIdentifier.init)).transition(.opacity)
                    }
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                }
                .buttonStyle(.plain)
                .help("Abrir \(t.player == "Music" ? "Música" : t.player)")
                .accessibilityLabel("Abrir a app de música")
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.title).font(.system(size: 18, weight: .bold)).lineLimit(2)
                        Text(t.artist).font(.system(size: 13)).foregroundColor(.white.opacity(0.7)).lineLimit(1)
                    }
                    TrackBar(model: model, width: 300)
                    HStack {
                        PlayerButtons(model: model, size: 22)
                        Spacer()
                        Button { NotificationCenter.default.post(name: .showCover, object: nil) } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 13, weight: .semibold))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(SoftButton(filled: true))
                        .help("Capa em ecrã inteiro").accessibilityLabel("Capa em ecrã inteiro")
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "speaker.fill")
                        Slider(value: Binding(get: { model.volume }, set: { model.setVolume($0) }), in: 0...100)
                            .controlSize(.small).tint(Style.accent)
                            .accessibilityLabel("Volume do \(t.player == "Music" ? "Música" : t.player)")
                        Image(systemName: "speaker.wave.3.fill")
                    }
                    .font(.system(size: 11)).foregroundColor(Style.secondary)
                }
                .frame(width: 300)
            }
        } else if let error = model.musicError {
            message("lock.fill", "Falta uma permissão", error)
        } else {
            message("music.note", "Nada a tocar", "Põe música no Spotify ou na app Música.")
        }
    }

    var files: some View {
        HStack(spacing: 10) {
            shelf
            airDropZone
        }
    }

    private func dropBackground(_ targeted: Bool) -> some View {
        RoundedRectangle(cornerRadius: Style.corner)
            .fill(targeted ? Style.accent.opacity(0.22) : Color.white.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: Style.corner).strokeBorder(Style.accent, lineWidth: targeted ? 2 : 0))
    }

    var shelf: some View {
        VStack(spacing: 4) {
            if model.files.isEmpty {
                Image(systemName: "tray.and.arrow.down").font(.system(size: 20))
                Text("Guardar na prateleira").font(.system(size: 12))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(model.files, id: \.self) { url in
                            VStack(spacing: 4) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 36, height: 36)
                                Text(url.lastPathComponent).font(.system(size: 10)).lineLimit(1).frame(width: 66)
                            }
                            .help(url.lastPathComponent)
                            .onDrag { NSItemProvider(object: url as NSURL) }
                            .contextMenu {
                                Button("Abrir") { NSWorkspace.shared.open(url) }
                                Button("Enviar por AirDrop") { model.airDrop([url]) }
                                Button("Tirar da lista") { model.files.removeAll { $0 == url } }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                }
                pill("Limpar lista") { model.files = [] }
            }
        }
        .foregroundColor(model.files.isEmpty ? Style.secondary : .white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dropBackground(model.overShelf))
        .contentShape(Rectangle())
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { model.overShelf }, set: { model.overShelf = $0 })) { providers in
            model.urls(from: providers) { $0.forEach(model.add) }
            return true
        }
    }

    /// Largar aqui envia logo; um clique envia o que está na prateleira.
    var airDropZone: some View {
        Button { model.airDrop(model.files) } label: {
            VStack(spacing: 4) {
                Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 22, weight: .semibold))
                    .foregroundColor(Style.accent)
                Text("AirDrop").font(.system(size: 12, weight: .semibold))
            }
            .frame(width: 110)
            .frame(maxHeight: .infinity)
            .background(dropBackground(model.overAirDrop))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Larga ficheiros para enviar por AirDrop")
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { model.overAirDrop }, set: { model.overAirDrop = $0 })) { providers in
            model.urls(from: providers) { model.airDrop($0) }
            return true
        }
    }

    func pill(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 4)
        }
        .buttonStyle(SoftButton(filled: true))
    }

    func ring(size: CGFloat, line: CGFloat) -> some View {
        ZStack {
            Circle().stroke(Style.surface, lineWidth: line)
            Circle().trim(from: 0, to: model.progress)
                .stroke(Style.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }

    var timer: some View {
        HStack(spacing: 16) {
            if model.remaining > 0 {
                ring(size: 56, line: 5)
                Text(model.timerText).font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                Spacer()
                pill("Parar") { model.stopTimer() }
            } else {
                ForEach([1, 5, 10, 25], id: \.self) { m in
                    Button { model.startTimer(minutes: m) } label: {
                        VStack(spacing: 0) {
                            Text("\(m)").font(.system(size: 20, weight: .medium, design: .rounded))
                            Text("min").font(.system(size: 10)).foregroundColor(Style.secondary)
                        }
                        .frame(width: 60, height: 60)
                    }
                    .buttonStyle(SoftButton(filled: true))
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}
