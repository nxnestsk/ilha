import Foundation

/// Uma sessão de trabalho ou estudo: blocos de foco separados por pausas.
/// Com 0 minutos não tem limite nem pausas. Com `Session.album`, dura o álbum que está a tocar.
struct Session {
    enum Change { case none, breakStarted, focusStarted, expired }

    static let album = -1
    let minutes: Int
    /// Duração do álbum em segundos (0 enquanto não se sabe) e o que já se ouviu dele.
    var albumLength = 0
    private(set) var listened = 0.0
    private(set) var onBreak = false
    private(set) var phaseStart: Date
    private(set) var round = 1

    init(minutes: Int, started: Date) {
        self.minutes = minutes
        phaseStart = started
    }

    var breakMinutes: Int { minutes >= 50 ? 10 : 5 }

    private var phaseEnd: Date? {
        minutes > 0 ? phaseStart.addingTimeInterval(Double((onBreak ? breakMinutes : minutes) * 60)) : nil
    }

    /// Segundos que faltam nesta fase; nil quando não há limite.
    func remaining(at now: Date) -> Int? {
        if minutes == Session.album { return albumLength > 0 ? max(0, Int((Double(albumLength) - listened).rounded(.up))) : nil }
        return phaseEnd.map { max(0, Int($0.timeIntervalSince(now).rounded(.up))) }
    }

    mutating func listen(_ seconds: Double) { listened += seconds }

    /// Música em pausa: empurra o fim do bloco, para a contagem ficar parada.
    mutating func hold(_ seconds: Double) {
        if minutes > 0 && !onBreak { phaseStart += seconds }
    }

    mutating func newAlbum(length: Int) {
        albumLength = length
        listened = 0
    }

    mutating func advance(at now: Date) -> Change {
        guard let end = phaseEnd, now >= end else { return .none }
        // Muito depois da hora (o Mac esteve a dormir): não recomeçar música sozinha.
        if now.timeIntervalSince(end) > 600 { return .expired }
        onBreak.toggle()
        phaseStart = now
        if !onBreak { round += 1 }
        return onBreak ? .breakStarted : .focusStarted
    }

    /// Escolher um álbum durante a pausa volta logo ao foco.
    mutating func resume(at now: Date) {
        guard onBreak else { return }
        onBreak = false
        phaseStart = now
        round += 1
    }
}

func clock(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

func duration(_ seconds: Double) -> String {
    let m = Int(seconds) / 60
    return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)"
}

/// Verificação das fases, sem música.
func testSession() -> Bool {
    func at(_ s: Double) -> Date { Date(timeIntervalSince1970: s) }
    var a = Session(minutes: 25, started: at(0))
    var checks: [(String, Bool)] = [("começa com 25:00", a.remaining(at: at(0)).map(clock) == "25:00")]
    checks.append(("a meio não muda", a.advance(at: at(700)) == .none))
    checks.append(("aos 25 min começa a pausa", a.advance(at: at(1500)) == .breakStarted && a.remaining(at: at(1500)) == 300))
    checks.append(("5 min depois volta ao foco", a.advance(at: at(1800)) == .focusStarted && a.round == 2))
    checks.append(("Mac adormecido termina a sessão", a.advance(at: at(9000)) == .expired))
    var long = Session(minutes: 50, started: at(0))
    checks.append(("50 min tem pausa de 10", long.advance(at: at(3000)) == .breakStarted && long.remaining(at: at(3000)) == 600))
    long.resume(at: at(3100))
    checks.append(("escolher álbum na pausa retoma o foco", !long.onBreak && long.remaining(at: at(3100)) == 3000))
    var open = Session(minutes: 0, started: at(0))
    checks.append(("sem limite não tem pausas", open.advance(at: at(99999)) == .none && open.remaining(at: at(5)) == nil))
    var held = Session(minutes: 25, started: at(0))
    held.hold(300)
    checks.append(("em pausa a contagem fica parada", held.remaining(at: at(900)) == 900 && held.advance(at: at(1500)) == .none))
    checks.append(("depois da pausa o bloco acaba mais tarde", held.advance(at: at(1800)) == .breakStarted))
    held.hold(100)
    checks.append(("a pausa entre blocos não é empurrada", held.remaining(at: at(1800)) == 300))
    var record = Session(minutes: Session.album, started: at(0))
    checks.append(("álbum sem duração conhecida não conta para baixo", record.remaining(at: at(0)) == nil))
    record.newAlbum(length: 2400)
    record.listen(600)
    checks.append(("dura o álbum e só desconta o que se ouviu", record.remaining(at: at(9999)) == 1800 && record.advance(at: at(9999)) == .none))
    record.newAlbum(length: 3000)
    checks.append(("álbum seguinte recomeça a contagem", record.remaining(at: at(0)) == 3000))
    let page = #"<script id="__NEXT_DATA__" type="application/json">{"a":{"trackList":[{"duration":61000},{"duration":59500}]}}</script>"#
    checks.append(("lê a duração da página do álbum", albumSeconds(inPage: page) == 120 && albumSeconds(inPage: "<html></html>") == nil))
    checks.append(("formato das horas", duration(5400) == "1 h 30" && duration(1500) == "25 min" && duration(7200) == "2 h"))
    for (name, ok) in checks { print(ok ? "ok    " : "FALHA ", name) }
    return checks.allSatisfy { $0.1 }
}
