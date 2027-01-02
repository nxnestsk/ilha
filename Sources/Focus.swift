import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct Album: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var cover: String
    var played: Bool?   // opcional, para ler listas guardadas antes
}

/// Aceita links "open.spotify.com/album/ID" (com ou sem prefixo de idioma) e URIs "spotify:album:ID".
func albumIDs(in text: String) -> [String] {
    let regex = try! NSRegularExpression(pattern: "(?:open\\.spotify\\.com/(?:intl-[a-z-]+/)?album/|spotify:album:)([A-Za-z0-9]{22})")
    let ns = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
}

/// Nome e capa de um álbum, pelo serviço público oEmbed do Spotify (sem conta nem chaves).
func albumInfo(_ id: String, done: @escaping (Album?) -> Void) {
    var url = URLComponents(string: "https://open.spotify.com/oembed")!
    url.queryItems = [URLQueryItem(name: "url", value: "https://open.spotify.com/album/\(id)")]
    URLSession.shared.dataTask(with: url.url!) { data, _, _ in
        let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        done(json.flatMap { j in (j["title"] as? String).map { Album(id: id, title: $0, cover: (j["thumbnail_url"] as? String).flatMap { $0.hasPrefix("https://") ? $0 : nil } ?? "") } })
    }.resume()
}

/// Soma a duração das faixas que vêm na página de incorporação do álbum.
func albumSeconds(inPage html: String) -> Int? {
    guard let start = html.range(of: "<script id=\"__NEXT_DATA__\" type=\"application/json\">"),
          let end = html.range(of: "</script>", range: start.upperBound..<html.endIndex),
          let json = try? JSONSerialization.jsonObject(with: Data(html[start.upperBound..<end.lowerBound].utf8)) else { return nil }
    func tracks(_ value: Any) -> [[String: Any]]? {
        if let object = value as? [String: Any] {
            if let list = object["trackList"] as? [[String: Any]] { return list }
            return object.values.lazy.compactMap(tracks).first
        }
        return (value as? [Any])?.lazy.compactMap(tracks).first
    }
    let total = (tracks(json) ?? []).reduce(0.0) { $0 + (($1["duration"] as? NSNumber)?.doubleValue ?? 0) }
    return total > 0 ? Int(total / 1000) : nil
}

extension Notification.Name { static let showHistory = Notification.Name("ilha.showHistory")
    static let focusPhase = Notification.Name("ilha.focusPhase") }

enum Mood: String, CaseIterable, Codable { case work = "Trabalhar", study = "Estudar" }

final class Focus: ObservableObject {
    @Published var mood = Mood.work
    private var playingMood = Mood.work
    @Published var albums: [String: [Album]] = [:]
    @Published var chosen: Album?
    @Published var message: String?
    @Published var session: Session?
    @Published var remaining = 0
    /// Duração escolhida, em minutos (0 = sem limite, -1 = a do álbum).
    @Published var minutes = UserDefaults.standard.object(forKey: "focusLength") as? Int ?? Session.album {
        didSet { UserDefaults.standard.set(minutes, forKey: "focusLength") }
    }
    /// Falso quando o Spotify está em pausa: nesse caso o foco não avança.
    private var playing = true
    private var wantsSession = false
    private var lastTick = Date()
    /// Existe enquanto a Ilha acompanha um álbum para passar ao seguinte.
    @Published var watch: AlbumWatch?
    private var startedAt = Date.distantPast
    private var reading = false
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Ilha/albuns.json")

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([String: [Album]].self, from: data) { albums = saved }
    }

    var list: [Album] { albums[mood.rawValue] ?? [] }
    var playedCount: Int { list.filter { $0.played == true }.count }

    private func setPlayed(_ id: String?, _ value: Bool, in name: String) {
        guard var current = albums[name] else { return }
        for i in current.indices where id == nil || current[i].id == id { current[i].played = value }
        albums[name] = current
        save()
    }

    func resetPlayed() { setPlayed(nil, false, in: mood.rawValue) }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(albums).write(to: file, options: .atomic)
    }

    func add(_ text: String) {
        let ids = albumIDs(in: text)
        guard !ids.isEmpty else { message = "Copia o link de um álbum no Spotify e tenta outra vez."; return }
        message = nil
        let target = mood.rawValue
        for id in ids where !(albums[target] ?? []).contains(where: { $0.id == id }) {
            albumInfo(id) { album in
                DispatchQueue.main.async {
                    var current = self.albums[target] ?? []
                    guard !current.contains(where: { $0.id == id }) else { return }
                    current.append(album ?? Album(id: id, title: "Álbum sem nome", cover: ""))
                    self.albums[target] = current
                    self.save()
                }
            }
        }
    }

    func remove(_ album: Album) {
        albums[mood.rawValue]?.removeAll { $0.id == album.id }
        if chosen?.id == album.id { chosen = nil }
        save()
    }

    /// Sorteia um álbum que ainda não tocou; quando já tocaram todos, começa uma nova volta.
    func start() {
        if watch != nil { mood = playingMood }
        playingMood = mood
        guard !list.isEmpty else { return }
        wantsSession = true
        if playedCount == list.count { resetPlayed() }
        let fresh = list.filter { $0.played != true }
        let pick = fresh.filter { $0.id != chosen?.id }.randomElement() ?? fresh[0]
        begin(pick)
    }

    /// Álbum escolhido à mão na lista.
    func choose(_ album: Album) {
        playingMood = mood
        wantsSession = true
        begin(album)
    }

    /// Voltar a ouvir a partir do histórico.
    func replay(_ item: Listen) {
        mood = Mood(rawValue: item.mood) ?? mood
        playingMood = mood
        wantsSession = false
        begin(Album(id: item.albumID, title: item.title, cover: item.cover))
    }

    private func begin(_ album: Album) {
        chosen = album
        watch = nil
        playing = true
        session?.newAlbum(length: 0)
        play(album, list: mood.rawValue)
    }

    /// Conta o tempo de foco e muda entre foco e pausa.
    func tick() {
        let now = Date()
        // Intervalos grandes (Mac a dormir) não contam como foco.
        let gap = max(0, now.timeIntervalSince(lastTick))
        let elapsed = min(gap, 5)
        lastTick = now
        guard var current = session else { return }
        let albumMode = current.minutes == Session.album
        if !current.onBreak && (current.minutes == 0 || playing) {
            FocusLog.shared.add(max(0, elapsed), mood: playingMood.rawValue)
            if albumMode && current.albumLength > 0 { current.listen(max(0, elapsed)) }
        }
        // O intervalo inteiro: dormir em pausa também não gasta o bloco.
        if !playing { current.hold(gap) }
        let change = current.advance(at: now)
        session = current
        remaining = current.remaining(at: now) ?? 0
        // Mudaste de música e o tempo do álbum acabou: fecha a sessão sem parar o que estás a ouvir.
        if albumMode && watch == nil && current.remaining(at: now) == 0 {
            endSession(pause: false)
            return announce("Álbum terminado", icon: "checkmark.circle.fill")
        }
        switch change {
        case .none: break
        case .breakStarted:
            spotify("pause")
            announce("Pausa de \(current.breakMinutes) minutos", icon: "cup.and.saucer.fill")
        case .focusStarted:
            startedAt = now
            spotify("play")
            announce("De volta ao foco", icon: "headphones")
        case .expired: endSession()
        }
    }

    private func announce(_ text: String, icon: String) {
        NotificationCenter.default.post(name: .focusPhase, object: nil, userInfo: ["text": text, "icon": icon])
    }

    /// Só envia comandos se o Spotify já estiver aberto.
    private func spotify(_ command: String) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else { return }
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "tell application \"Spotify\" to \(command)"]
            try? p.run()
        }
    }

    /// Termina a sessão: pausa o Spotify e deixa de passar ao álbum seguinte.
    func endSession(pause: Bool = true) {
        session = nil
        remaining = 0
        watch = nil
        chosen = nil
        wantsSession = false
        startedAt = Date()   // ignora leituras que ainda estejam a caminho
        FocusLog.shared.save()
        if pause { spotify("pause") }
    }

    /// Atalho de teclado: começa uma sessão ao acaso, ou termina a que está a decorrer.
    func toggleByShortcut() {
        if session != nil {
            endSession()
            announce("Sessão terminada", icon: "stop.fill")
        } else if list.isEmpty {
            announce("Junta um álbum à lista \(mood.rawValue) primeiro", icon: "headphones")
        } else {
            start()
            announce("A começar: \(chosen?.title ?? mood.rawValue)", icon: "headphones")
        }
    }

    /// Chamado de poucos em poucos segundos.
    func check() {
        // Os primeiros segundos ainda podem mostrar a música anterior.
        guard watch != nil, !reading, session?.onBreak != true, Date().timeIntervalSince(startedAt) > 4 else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else {
            watch = nil
            return
        }
        reading = true
        let started = startedAt
        DispatchQueue.global().async {
            let now = readSpotify()
            DispatchQueue.main.async {
                self.reading = false
                guard now.ok, started == self.startedAt, var watch = self.watch else { return }
                self.playing = now.reading?.playing ?? false
                switch watch.observe(now.reading) {
                case .continuing: self.watch = watch
                case .finished: self.start()
                case .abandoned: self.watch = nil; self.playing = true
                }
            }
        }
    }

    /// Duração do álbum: guardada no Mac, ou lida da página de incorporação do Spotify.
    private func readLength(of id: String) {
        var known = UserDefaults.standard.dictionary(forKey: "albumSeconds") as? [String: Int] ?? [:]
        func use(_ seconds: Int) {
            guard chosen?.id == id, session != nil else { return }
            session?.albumLength = seconds
            remaining = session?.remaining(at: Date()) ?? 0
        }
        if let seconds = known[id] { return use(seconds) }
        guard let url = URL(string: "https://open.spotify.com/embed/album/\(id)") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let seconds = data.flatMap { albumSeconds(inPage: String(decoding: $0, as: UTF8.self)) }
            DispatchQueue.main.async {
                guard let seconds else {
                    if self.chosen?.id == id { self.message = "Não consegui ler a duração do álbum." }
                    return
                }
                known[id] = seconds
                UserDefaults.standard.set(known, forKey: "albumSeconds")
                use(seconds)
            }
        }.resume()
    }

    private func play(_ album: Album, list name: String) {
        let id = album.id
        // Pode vir de um ficheiro editado à mão: só letras e números entram no AppleScript.
        guard id.range(of: "^[A-Za-z0-9]{22}$", options: .regularExpression) != nil else {
            message = "Este álbum tem um identificador inválido."
            return
        }
        DispatchQueue.global().async {
            // O identificador só tem letras e números (validado em albumIDs).
            let p = Process(), err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "tell application \"Spotify\"\nset repeating to false\nplay track \"spotify:album:\(id)\"\nend tell"]
            p.standardError = err
            var ok = false
            if (try? p.run()) != nil { p.waitUntilExit(); ok = p.terminationStatus == 0 }
            DispatchQueue.main.async {
                self.message = ok ? nil : "O Spotify não respondeu. Confirma que está instalado e autorizado."
                if ok {
                    self.setPlayed(id, true, in: name)
                    History.shared.record(album, mood: name)
                    self.startedAt = Date()
                    self.watch = AlbumWatch()
                    self.session?.resume(at: Date())
                    if self.wantsSession && self.session == nil {
                        self.session = Session(minutes: self.minutes, started: Date())
                        self.remaining = self.session?.remaining(at: Date()) ?? 0
                    }
                    if self.session?.minutes == Session.album { self.readLength(of: id) }
                }
            }
        }
    }
}

struct FocusView: View {
    @ObservedObject var focus: Focus
    @ObservedObject var theme = Theme.shared

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Mood.allCases, id: \.self) { mood in
                    Button { focus.mood = mood; focus.chosen = nil; focus.message = nil } label: {
                        Text(mood.rawValue).font(.system(size: 11, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 4)
                    }
                    .buttonStyle(SoftButton(selected: focus.mood == mood))
                }
                Spacer()
                menu
                button("Histórico") { NotificationCenter.default.post(name: .showHistory, object: nil) }
                button("Colar álbum") { focus.add(NSPasteboard.general.string(forType: .string) ?? "") }
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            sessionBar
            if let m = focus.message { Text(m).font(.system(size: 10)).foregroundColor(.orange).lineLimit(1) }
        }
        // Também se pode arrastar um álbum do Spotify para aqui.
        .contentShape(Rectangle())
        .onDrop(of: [UTType.url, UTType.plainText], isTargeted: nil) { providers in
            for p in providers {
                if p.canLoadObject(ofClass: URL.self) {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in if let url { DispatchQueue.main.async { focus.add(url.absoluteString) } } }
                } else {
                    _ = p.loadObject(ofClass: String.self) { text, _ in if let text { DispatchQueue.main.async { focus.add(text) } } }
                }
            }
            return true
        }
    }

    @ViewBuilder var sessionBar: some View {
        HStack(spacing: 4) {
            if let session = focus.session {
                Image(systemName: session.onBreak ? "cup.and.saucer.fill" : "timer").foregroundColor(Style.accent)
                if session.minutes > 0 || session.albumLength > 0 { Text(clock(focus.remaining)).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit() }
                else { Text(session.minutes == Session.album ? "Álbum" : "Sem limite").font(.system(size: 12, weight: .semibold)) }
                Text(session.onBreak ? "Pausa" : session.minutes > 0 ? "Foco · bloco \(session.round)" : session.albumLength > 0 ? "Foco · até o álbum acabar" : "Sessão a decorrer").font(.system(size: 11)).foregroundColor(Style.secondary).padding(.leading, 4)
                Spacer()
                button("Terminar") { focus.endSession() }
            } else {
                Text("Duração · ⌃⌥F").font(.system(size: 11)).foregroundColor(Style.secondary)
                Spacer()
                ForEach([Session.album, 25, 50, 0], id: \.self) { m in
                    Button { focus.minutes = m } label: {
                        Text(m == Session.album ? "Álbum" : m == 0 ? "Sem limite" : m == 25 ? "25 + 5" : "50 + 10").font(.system(size: 11, weight: .medium))
                            .foregroundColor(focus.minutes == m ? Style.accent : .white)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    .buttonStyle(SoftButton(selected: focus.minutes == m))
                }
            }
        }
        .frame(height: 24)
    }

    var menu: some View {
        Menu("\(focus.playedCount)/\(focus.list.count)") {
            if focus.list.isEmpty { Text("Lista vazia") }
            ForEach(focus.list) { album in
                Menu("\(album.played == true ? "✓" : "○")  \(album.title)") {
                    Button("Tirar da lista") { focus.remove(album) }
                }
            }
            if focus.playedCount > 0 {
                Divider()
                Button("Limpar os vistos") { focus.resetPlayed() }
            }
        }
        .menuStyle(.borderlessButton).fixedSize().font(.system(size: 11))
    }

    func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 4)
        }
        .buttonStyle(SoftButton(filled: true))
    }

    @ViewBuilder var content: some View {
        if focus.list.isEmpty {
            Text("No Spotify, copia o link de um álbum e carrega em Colar álbum, ou arrasta-o para aqui.")
                .font(.system(size: 12)).foregroundColor(Style.secondary).multilineTextAlignment(.center)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    // Primeira casa: deixar ao acaso.
                    tile("Sortear", action: focus.start) {
                        Image(systemName: "shuffle").font(.system(size: 18, weight: .semibold))
                    }
                    ForEach(focus.list) { album in
                        tile(album.title, selected: focus.chosen?.id == album.id, action: { focus.choose(album) }) {
                            Cover(url: album.cover)
                                .overlay(alignment: .topTrailing) {
                                    if album.played == true {
                                        Image(systemName: "checkmark.circle.fill").font(.system(size: 13))
                                            .foregroundStyle(.white, .green).padding(2)
                                    }
                                }
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    func tile<Art: View>(_ title: String, selected: Bool = false, action: @escaping () -> Void,
                         @ViewBuilder art: () -> Art) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                art()
                    .frame(width: 50, height: 50)
                    .background(Style.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Style.accent, lineWidth: selected ? 2 : 0))
                Text(title).font(.system(size: 9)).lineLimit(1).frame(width: 58)
                    .foregroundColor(selected ? .white : Style.secondary)
            }
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}
