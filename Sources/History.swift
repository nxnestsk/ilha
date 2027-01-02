import AppKit
import SwiftUI

struct Listen: Codable, Identifiable {
    var id = UUID()
    let albumID: String
    let title: String
    let cover: String
    let mood: String
    let date: Date
}

final class History: ObservableObject {
    static let shared = History()
    @Published var entries: [Listen] = []
    @Published var month = Date()
    @Published var day: Date?
    @Published var mood: Mood?
    @Published var query = ""
    @Published var allTime = false
    /// Ligado pela app: toca um álbum escolhido no histórico.
    var onPlay: ((Listen) -> Void)?

    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "pt_PT")
        c.firstWeekday = 2
        return c
    }()
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Ilha/historico.json")

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Listen].self, from: data) { entries = saved }
    }

    func record(_ album: Album, mood: String) {
        entries.append(Listen(albumID: album.id, title: album.title, cover: album.cover, mood: mood, date: Date()))
        save()
    }

    func delete(_ item: Listen) {
        entries.removeAll { $0.id == item.id }
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }

    /// Audições que passam os filtros de atividade e de pesquisa.
    var filtered: [Listen] {
        entries.filter {
            (mood == nil || $0.mood == mood?.rawValue) && (query.isEmpty || $0.title.localizedStandardContains(query))
        }
    }

    func entries(on day: Date) -> [Listen] {
        filtered.filter { calendar.isDate($0.date, inSameDayAs: day) }.sorted { $0.date > $1.date }
    }

    var monthEntries: [Listen] {
        filtered.filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }.sorted { $0.date > $1.date }
    }

    /// Álbuns distintos, do mais ouvido para o menos ouvido.
    func ranking(_ list: [Listen]) -> [(item: Listen, count: Int)] {
        Dictionary(grouping: list, by: \.albumID).values
            .map { (item: $0.max { $0.date < $1.date }!, count: $0.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.item.date > $1.item.date }
    }

    func activeDays(_ list: [Listen]) -> Int { Set(list.map { calendar.startOfDay(for: $0.date) }).count }

    /// Dias seguidos com música, a contar até hoje (ou até ontem, se hoje ainda não ouviste nada).
    var streak: Int {
        let days = Set(entries.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: Date()), count = 0
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        while days.contains(day) { count += 1; day = calendar.date(byAdding: .day, value: -1, to: day)! }
        return count
    }

    /// Os dias do mês, com nil nas casas vazias antes do dia 1.
    var grid: [Date?] {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start,
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let empty = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: empty) + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    func move(_ months: Int) {
        month = calendar.date(byAdding: .month, value: months, to: month) ?? month
        day = nil
    }

    func format(_ date: Date, _ template: String) -> String {
        let f = DateFormatter()
        f.locale = calendar.locale
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }
}

struct Cover: View {
    let url: String
    @ObservedObject var covers = Covers.shared
    var body: some View {
        if let image = covers.image(url) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            ZStack { Color.gray.opacity(0.25); Image(systemName: "opticaldisc").foregroundColor(.secondary) }
        }
    }
}

private var accent: Color { Theme.shared.color }

private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.10)))
    }
}

struct HistoryView: View {
    @ObservedObject var history: History
    @ObservedObject var theme = Theme.shared
    @ObservedObject var log = FocusLog.shared

    private var scope: [Listen] { history.allTime ? history.filtered : history.monthEntries }

    var body: some View {
        VStack(spacing: 10) {
            toolbar
            stats
            HStack(alignment: .top, spacing: 12) {
                Group { if history.allTime { gallery } else { calendarCard } }.frame(width: 400)
                sidebar.frame(maxWidth: .infinity)
            }
        }
    }

    private func chip(_ title: String, _ selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 14).padding(.vertical, 6)
                .foregroundColor(selected ? .black : .white)
                .background(Capsule().fill(selected ? accent : Color.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            chip("Mês", !history.allTime) { history.allTime = false }
            chip("Sempre", history.allTime) { history.allTime = true; history.day = nil }
            Spacer()
            chip("Tudo", history.mood == nil) { history.mood = nil }
            ForEach(Mood.allCases, id: \.self) { m in chip(m.rawValue, history.mood == m) { history.mood = m } }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundColor(.white.opacity(0.5))
                TextField("Procurar álbum", text: Binding(get: { history.query }, set: { history.query = $0 }))
                    .textFieldStyle(.plain)
            }
            .font(.system(size: 12)).padding(.horizontal, 10).padding(.vertical, 6).frame(width: 160)
            .background(Capsule().fill(Color.white.opacity(0.10)))
        }
    }

    private var stats: some View {
        let list = scope
        let mood = history.mood?.rawValue
        let calendar = history.calendar
        let monthSeconds = history.grid.compactMap { $0 }.reduce(0) { $0 + log.seconds(on: $1, mood: mood) }
        let total = history.allTime
            ? log.days.values.reduce(0) { sum, day in sum + (mood.map { day[$0] ?? 0 } ?? day.values.reduce(0, +)) }
            : monthSeconds
        return HStack(spacing: 8) {
            stat("timer", duration(total), history.allTime ? "de foco no total" : "de foco no mês")
            weekGoal(log.week(calendar, mood: mood))
            stat("square.stack.fill", "\(Set(list.map(\.albumID)).count)", "álbuns diferentes")
            stat("flame.fill", "\(history.streak)", history.streak == 1 ? "dia seguido" : "dias seguidos")
        }
    }

    /// Progresso da semana; um clique muda a meta.
    private func weekGoal(_ seconds: Double) -> some View {
        let goals = [5, 10, 15, 20, 30]
        return Button { log.goalHours = goals.first { $0 > log.goalHours } ?? goals[0] } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(duration(seconds)).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("de \(log.goalHours) h").font(.system(size: 10)).foregroundColor(.white.opacity(0.6))
                }
                ProgressView(value: min(1, seconds / Double(log.goalHours * 3600))).tint(accent).controlSize(.mini).frame(height: 6)
                Text("meta da semana").font(.system(size: 10)).foregroundColor(.white.opacity(0.6))
            }
            .padding(.horizontal, 10).frame(height: 50)
            .modifier(Card())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Clica para mudar a meta semanal")
    }

    private func stat(_ icon: String, _ number: String, _ label: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 17)).foregroundColor(accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(number).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                Text(label).font(.system(size: 10)).lineLimit(1).foregroundColor(.white.opacity(0.6))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).frame(height: 50)
        .modifier(Card())
    }

    private var calendarCard: some View {
        VStack(spacing: 6) {
            HStack {
                arrow("chevron.left", "Mês anterior") { history.move(-1) }
                Spacer()
                Text(history.format(history.month, "MMMM yyyy").prefix(1).uppercased() + history.format(history.month, "MMMM yyyy").dropFirst())
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                arrow("chevron.right", "Mês seguinte") { history.move(1) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(48), spacing: 5), count: 7), spacing: 4) {
                ForEach(Array(["SEG", "TER", "QUA", "QUI", "SEX", "SÁB", "DOM"].enumerated()), id: \.offset) {
                    Text($0.element).font(.system(size: 10, weight: .bold)).foregroundColor(.white.opacity(0.4))
                }
                ForEach(Array(history.grid.enumerated()), id: \.offset) { _, date in
                    if let date { cell(date) } else { Color.clear.frame(width: 48, height: 40) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxHeight: .infinity)
        .modifier(Card())
    }

    private func arrow(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .bold)).frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func cell(_ date: Date) -> some View {
        let heard = history.entries(on: date)
        let selected = history.day.map { history.calendar.isDate($0, inSameDayAs: date) } ?? false
        let today = history.calendar.isDateInToday(date)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { history.day = selected ? nil : date } label: {
            ZStack(alignment: .topLeading) {
                if let first = heard.first {
                    Color.clear.overlay(Cover(url: first.cover))
                    LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .topLeading, endPoint: .center)
                } else {
                    Color.white.opacity(0.05)
                }
                Text("\(history.calendar.component(.day, from: date))")
                    .font(.system(size: 10, weight: .bold)).padding(4)
                    .foregroundColor(today ? accent : .white.opacity(heard.isEmpty ? 0.55 : 1))
                let focused = log.seconds(on: date, mood: history.mood?.rawValue)
                if focused >= 60 {
                    Text(focused < 3600 ? "\(Int(focused) / 60)m" : String(format: "%d:%02d", Int(focused) / 3600, Int(focused) % 3600 / 60))
                        .font(.system(size: 9, weight: .bold)).foregroundColor(accent)
                        .padding(.horizontal, 3).background(Capsule().fill(Color.black.opacity(0.6)))
                        .padding(2).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                if heard.count > 1 {
                    Text("+\(heard.count - 1)").font(.system(size: 10, weight: .bold)).foregroundColor(.black)
                        .padding(.horizontal, 4).background(Capsule().fill(accent))
                        .padding(2).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .frame(width: 48, height: 40)
            .clipShape(shape)
            .overlay(shape.strokeBorder(selected ? accent : today ? accent.opacity(0.6) : .clear, lineWidth: selected ? 3 : 1))
        }
        .buttonStyle(.plain)
        .help(heard.map(\.title).joined(separator: "\n"))
        .accessibilityLabel("\(history.format(date, "d MMMM")), \(heard.count) álbuns")
    }

    /// Vista "Sempre": parede com todas as capas.
    private var gallery: some View {
        ScrollView(showsIndicators: false) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 10), count: 4), spacing: 10) {
                ForEach(history.ranking(history.filtered), id: \.item.albumID) { entry in
                    Button { history.onPlay?(entry.item) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Color.clear.overlay(Cover(url: entry.item.cover)).frame(width: 84, height: 84)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Text(entry.item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            Text(entry.count == 1 ? "1 audição" : "\(entry.count) audições")
                                .font(.system(size: 10)).foregroundColor(.white.opacity(0.55))
                        }
                        .frame(width: 84)
                    }
                    .buttonStyle(.plain)
                    .help("Tocar \(entry.item.title)")
                }
            }
            .padding(14)
        }
        .frame(maxHeight: .infinity)
        .modifier(Card())
    }

    private var sidebar: some View {
        let shown = history.day.map { history.entries(on: $0) } ?? scope
        let top = Array(history.ranking(scope).prefix(3))
        return VStack(alignment: .leading, spacing: 10) {
            if history.day == nil && !top.isEmpty {
                Text("Mais ouvidos").font(.system(size: 13, weight: .bold))
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(top.enumerated()), id: \.element.item.albumID) { position, entry in
                        VStack(spacing: 4) {
                            Color.clear.overlay(Cover(url: entry.item.cover)).frame(width: 80, height: 80)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(alignment: .bottomLeading) {
                                    Text("\(position + 1)").font(.system(size: 12, weight: .heavy)).foregroundColor(.black)
                                        .frame(width: 20, height: 20).background(Circle().fill(accent)).padding(4)
                                }
                            Text(entry.item.title).font(.system(size: 10)).lineLimit(1).frame(width: 80)
                        }
                        .help("\(entry.item.title): \(entry.count)×")
                    }
                }
                .padding(.bottom, 4)
            }
            HStack {
                Text(history.day.map { history.format($0, "EEEE d MMMM") } ?? "Linha do tempo").font(.system(size: 13, weight: .bold))
                Spacer()
                if history.day != nil {
                    Button("Ver tudo") { history.day = nil }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundColor(accent)
                }
            }
            if shown.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "opticaldisc").font(.system(size: 36)).foregroundColor(.white.opacity(0.3))
                    Text(history.entries.isEmpty ? "Põe um álbum a tocar no Foco\ne ele aparece aqui." : "Nada para mostrar com estes filtros.")
                        .font(.system(size: 12)).multilineTextAlignment(.center).foregroundColor(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 8) { ForEach(shown) { row($0) } }
                }
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(Card())
    }

    private func row(_ item: Listen) -> some View {
        Button { history.onPlay?(item) } label: {
            HStack(spacing: 10) {
                Color.clear.overlay(Cover(url: item.cover)).frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text("\(history.format(item.date, "d MMM HH:mm")) · \(item.mood)")
                        .font(.system(size: 10)).foregroundColor(.white.opacity(0.55))
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 10)).foregroundColor(accent)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Tocar de novo")
        .contextMenu {
            Button("Abrir no Spotify") {
                if let url = URL(string: "spotify:album:\(item.albumID)") { NSWorkspace.shared.open(url) }
            }
            Button("Apagar do histórico") { history.delete(item) }
        }
    }
}

/// Histórico e horas de foco inventados, só em memória: nada é gravado.
func demoHistory() {
    // Capas inventadas em tons discretos.
    func tone(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    let tones = [tone(0.36, 0.42, 0.48), tone(0.55, 0.50, 0.43), tone(0.40, 0.46, 0.41), tone(0.48, 0.41, 0.43), tone(0.32, 0.32, 0.35)]
    var covers = tones.enumerated().map { n, color -> String in
        let image = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            let dark = color.shadow(withLevel: 0.55)!, light = color.highlight(withLevel: 0.45)!
            NSGradient(colors: [dark, color, light])!.draw(in: rect, angle: CGFloat(35 + n * 55))
            // Um sol e um horizonte, em posições diferentes em cada capa.
            NSColor.white.withAlphaComponent(0.75).setFill()
            NSBezierPath(ovalIn: NSRect(x: 35 + n * 20, y: 95, width: 55, height: 55)).fill()
            dark.withAlphaComponent(0.85).setFill()
            let hill = NSBezierPath()
            hill.move(to: NSPoint(x: 0, y: 0))
            hill.line(to: NSPoint(x: 0, y: 55 + n * 6))
            hill.curve(to: NSPoint(x: 200, y: 75 - n * 7), controlPoint1: NSPoint(x: 60, y: 120 - n * 12), controlPoint2: NSPoint(x: 130, y: 20 + n * 14))
            hill.line(to: NSPoint(x: 200, y: 0))
            hill.fill()
            return true
        }
        // Ficheiros temporários, fora da pasta do projeto.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ilha-capa-\(n).png")
        try! NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: url)
        return url.absoluteString
    }
    var titles = ["Maré Baixa", "Luz de Tarde", "Janela Aberta", "Noite Serena", "Café Lento"]   // inventados
    if let cover = demoSong.cover {
        covers[0] = URL(fileURLWithPath: cover).absoluteString
        titles[0] = demoSong.title
    }
    let history = History.shared   // só em memória: nada é gravado
    let plays = [(0, 0), (0, 1), (1, 0), (2, 2), (4, 3), (5, 0), (8, 4), (9, 1), (12, 2), (17, 0), (21, 3)]
    history.entries = plays.map { days, n in
        Listen(albumID: "\(n)", title: titles[n], cover: covers[n], mood: n % 2 == 0 ? "Trabalhar" : "Estudar",
               date: Date().addingTimeInterval(Double(-days * 86400)))
    }
    // Horas de foco inventadas, só em memória.
    FocusLog.shared.days = [:]
    for (days, minutes) in [(0, 95), (1, 150), (2, 50), (4, 25), (5, 180), (8, 75), (9, 120), (12, 50), (17, 100)] {
        let date = Date().addingTimeInterval(Double(-days * 86400))
        FocusLog.shared.days[FocusLog.key(date)] = ["Trabalhar": Double(minutes * 60)]
    }
}

/// Desenha o histórico com dados inventados, sem gravar nada.
func historySnapshot(_ path: String) {
    _ = NSApplication.shared
    demoHistory()
    let model = Model()
    model.expanded = true
    model.tab = .history
    if demoSong.cover != nil {
        model.artwork = sampleArtwork()
    }
    let size = Island.cardSize(.history)
    let view = NSHostingView(rootView: Island(model: model))
    view.frame = NSRect(x: 0, y: 0, width: size.width, height: model.notch.height + Island.gap + size.height)
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    RunLoop.main.run(until: Date().addingTimeInterval(2))
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
