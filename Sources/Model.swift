import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import EventKit

enum Tab: String, CaseIterable {
    case music = "Música", focus = "Foco", files = "Ficheiros", timer = "Temporizador", calendar = "Calendário", windows = "Janelas", history = "Histórico"
    var icon: String {
        switch self {
        case .music: return "music.note"
        case .focus: return "headphones"
        case .files: return "tray.fill"
        case .timer: return "timer"
        case .calendar: return "calendar"
        case .windows: return "macwindow"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

struct Notice {
    let id = UUID()
    let icon: String
    let text: String
}

struct Track: Equatable {
    let player: String
    let title: String
    let artist: String
    let playing: Bool
    var art = ""
}

final class Model: ObservableObject {
    @Published var expanded = false
    @Published var awake = false
    @Published var notice: Notice?
    @Published var events: [Event] = []
    @Published var weather: String?
    @Published var windowError: String?
    @Published var snapping = false
    @Published var snapTarget: SnapTarget?
    var assertion: IOPMAssertionID = 0
    let store = EKEventStore()
    let focus = Focus()
    @Published var tab = Tab.music
    @Published var track: Track? {
        didSet {
            if track == nil || track?.art.isEmpty == true { Theme.shared.use(nil) }
            loadArtwork()
        }
    }
    @Published var artwork: NSImage? {
        didSet {
            backdrop = artwork.flatMap(softened)
            if let artwork { Theme.shared.use(artwork) }
        }
    }
    /// A capa já desfocada, para os fundos.
    private(set) var backdrop: NSImage?
    private var artworkURL = ""
    @Published var musicError: String?
    /// Posição na faixa, em segundos, no momento da última leitura.
    @Published private var position = 0.0
    private var duration = 0.0
    private var positionRead = Date()
    /// Volume do próprio leitor (0 a 100), não o do Mac.
    @Published var volume = 100.0
    private var volumeChanged = Date.distantPast
    private var volumeSending = false
    @Published var files: [URL] = []
    @Published var overShelf = false
    @Published var overAirDrop = false
    @Published var remaining = 0
    @Published var total = 0
    @Published var battery: Int?
    @Published var charging = false
    /// Bateria dos fones Bluetooth em uso.
    @Published var headphones: Int?
    @Published var now = Date()
    var notch = CGSize(width: 190, height: 32)

    private var endDate: Date?
    private let queue = DispatchQueue(label: "ilha.music")
    private var polling = false
    var frozen = false   // modo --demo

    var active: Bool { track?.playing == true || remaining > 0 || focus.remaining > 0 }
    var progress: Double { total > 0 ? Double(remaining) / Double(total) : 0 }
    var timerText: String { String(format: "%d:%02d", remaining / 60, remaining % 60) }

    // MARK: temporizador

    func startTimer(minutes: Int) {
        endDate = Date().addingTimeInterval(Double(minutes * 60))
        remaining = minutes * 60
        total = minutes * 60
    }

    func stopTimer() { endDate = nil; remaining = 0 }

    func tick() {
        now = Date()
        focus.tick()
        guard let end = endDate else { return }
        remaining = max(0, Int(end.timeIntervalSinceNow.rounded(.up)))
        if remaining == 0 {
            endDate = nil
            NSSound(named: "Glass")?.play()
            tab = .timer
            NotificationCenter.default.post(name: .timerFinished, object: nil)
        }
    }

    // MARK: bateria

    func readBattery() {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let current = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            battery = current * 100 / max
            charging = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        }
    }

    func readHeadphones() {
        DispatchQueue.global(qos: .utility).async {
            let level = headphonesBattery()
            DispatchQueue.main.async { if self.headphones != level { self.headphones = level } }
        }
    }

    // MARK: música (Spotify e Música, só se já estiverem abertas)

    private static let players = [("Spotify", "com.spotify.client"), ("Music", "com.apple.Music")]

    private func openPlayers() -> [String] {
        Self.players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.1).isEmpty }.map { $0.0 }
    }

    private static func script(_ source: String) -> (String?, String?) {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source]
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return (nil, error.localizedDescription) }
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus != 0 { return (nil, String(decoding: e, as: UTF8.self)) }
        return (String(decoding: o, as: UTF8.self).trimmingCharacters(in: .newlines), nil)
    }

    func readMusic() {
        guard !polling, !frozen else { return }
        let open = openPlayers()
        polling = true
        queue.async {
            var best: Track?
            var problem: String?
            var level: Double?
            var timing = (0.0, 0.0)
            for player in open {
                // Só o Spotify dá um endereço para a capa.
                let art = player == "Spotify" ? "(artwork url of current track)" : "\"\""
                let (out, err) = Self.script("""
                tell application "\(player)"
                    if player state is stopped then return ""
                    return (name of current track) & linefeed & (artist of current track) & linefeed & (player state as text) & linefeed & (sound volume as text) & linefeed & \(art) & linefeed & (player position as text) & linefeed & ((duration of current track) as text)
                end tell
                """)
                if err?.contains("-1743") == true { problem = "Autoriza a Ilha em Privacidade e Segurança → Automação." }
                let lines = out?.components(separatedBy: "\n") ?? []
                guard lines.count >= 3 else { continue }
                let track = Track(player: player, title: lines[0], artist: lines[1], playing: lines[2] == "playing",
                                  art: lines.count > 4 ? lines[4] : "")
                let playerVolume = lines.count > 3 ? Double(lines[3]) : nil
                if best == nil || track.playing {
                    best = track
                    level = playerVolume
                    // O AppleScript pode escrever os decimais com vírgula. O Spotify dá a duração em milissegundos.
                    func number(_ i: Int) -> Double { lines.count > i ? Double(lines[i].replacingOccurrences(of: ",", with: ".")) ?? 0 : 0 }
                    timing = (number(5), player == "Spotify" ? number(6) / 1000 : number(6))
                }
                if track.playing { break }
            }
            DispatchQueue.main.async {
                self.track = best
                self.setPosition(timing.0, duration: timing.1)
                // Não puxar o controlo para trás enquanto está a ser arrastado.
                if let level, Date().timeIntervalSince(self.volumeChanged) > 2 { self.volume = level }
                self.musicError = problem
                self.polling = false
            }
        }
    }

    private func loadArtwork() {
        let address = track?.art ?? ""
        guard address != artworkURL else { return }
        artworkURL = address
        guard !address.isEmpty else { artwork = nil; return }
        Covers.shared.load(address) { [weak self] image in
            if self?.artworkURL == address { self?.artwork = image }
        }
    }

    /// Traz para a frente a app que está a tocar.
    func openPlayer() {
        guard let player = track?.player, let id = Self.players.first(where: { $0.0 == player })?.1,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func setVolume(_ value: Double) {
        volume = value
        volumeChanged = Date()
        sendVolume()
    }

    /// Envia um valor de cada vez, sempre o mais recente, para não acumular comandos ao arrastar.
    private func sendVolume() {
        guard !volumeSending, let player = track?.player, openPlayers().contains(player) else { return }
        volumeSending = true
        let sent = Int(volume.rounded())
        queue.async {
            _ = Self.script("tell application \"\(player)\" to set sound volume to \(sent)")
            DispatchQueue.main.async {
                self.volumeSending = false
                if Int(self.volume.rounded()) != sent { self.sendVolume() }
            }
        }
    }

    func control(_ command: String) {
        guard let player = track?.player, openPlayers().contains(player) else { return }
        // O botão responde logo; a leitura seguinte confirma o estado real.
        if command == "playpause", let t = track {
            setPosition(playbackFraction(at: Date()) * duration, duration: duration)
            track = Track(player: t.player, title: t.title, artist: t.artist, playing: !t.playing, art: t.art)
        }
        queue.async {
            _ = Self.script("tell application \"\(player)\" to \(command)")
            DispatchQueue.main.async { self.readMusic() }
        }
    }

    func setPosition(_ seconds: Double, duration total: Double) {
        duration = total
        positionRead = Date()
        position = seconds
    }

    /// Parte da faixa já ouvida (0 a 1); avança sozinha entre leituras enquanto toca.
    func playbackFraction(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        let elapsed = track?.playing == true ? max(0, date.timeIntervalSince(positionRead)) : 0
        return min(1, max(0, (position + elapsed) / duration))
    }

    // MARK: ficheiros (guarda só referências, nunca move nem apaga)

    func add(_ url: URL) { if !files.contains(url) { files.append(url) } }

    /// Abre a janela de AirDrop do macOS; és tu que escolhes o destinatário.
    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    /// Junta os endereços de tudo o que foi largado.
    func urls(from providers: [NSItemProvider], done: @escaping ([URL]) -> Void) {
        let group = DispatchGroup()
        var found: [URL] = []
        for p in providers {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    if let url, url.isFileURL { found.append(url) }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { done(found) }
    }
}

extension Notification.Name { static let timerFinished = Notification.Name("ilha.timerFinished") }
