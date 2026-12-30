import AppKit

/// Uma leitura do Spotify, em segundos inteiros.
struct Reading {
    var album: String
    var remaining: Int
    var position: Int
    var playing: Bool
}

/// Decide, a partir de leituras sucessivas, se o álbum que a Ilha pôs a tocar acabou.
struct AlbumWatch {
    enum Result { case continuing, finished, abandoned }
    /// Margem para o intervalo entre leituras e para o crossfade do Spotify (até 12 s).
    static let margin = 14
    private var album: String?
    private var nearEnd = false

    mutating func observe(_ r: Reading?) -> Result {
        guard let r else { return album != nil && nearEnd ? .finished : .continuing }
        guard let expected = album else {
            if r.playing { album = r.album; nearEnd = r.remaining <= Self.margin }
            return .continuing
        }
        // Outro álbum: ou o nosso acabou (reprodução automática) ou mudaste tu de música.
        if r.album != expected { return nearEnd ? .finished : .abandoned }
        // Sem reprodução automática, o Spotify pára e volta ao início.
        if !r.playing && nearEnd && r.position <= 1 { return .finished }
        nearEnd = r.remaining <= Self.margin
        return .continuing
    }
}

/// nil quando o Spotify está parado.
func readSpotify() -> (ok: Bool, reading: Reading?) {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", """
    tell application "Spotify"
        if player state is stopped then return "stopped"
        set p to round (player position)
        set d to (duration of current track) div 1000
        return (album of current track) & linefeed & p & linefeed & d & linefeed & (player state as text)
    end tell
    """]
    p.standardOutput = out
    p.standardError = Pipe()
    guard (try? p.run()) != nil else { return (false, nil) }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { return (false, nil) }
    let lines = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines).components(separatedBy: "\n")
    if lines.first == "stopped" { return (true, nil) }
    guard lines.count == 4, let position = Int(lines[1]), let duration = Int(lines[2]) else { return (false, nil) }
    return (true, Reading(album: lines[0], remaining: duration - position, position: position, playing: lines[3] == "playing"))
}

/// Verificação sem tocar em nada: sequências de leituras e o resultado esperado.
func testAlbumWatch() -> Bool {
    func r(_ album: String, _ position: Int, _ duration: Int = 200, playing: Bool = true) -> Reading {
        Reading(album: album, remaining: duration - position, position: position, playing: playing)
    }
    let cases: [(String, [Reading?], AlbumWatch.Result)] = [
        ("faixa seguinte do mesmo álbum", [r("A", 5), r("A", 195), r("A", 2)], .continuing),
        ("fim com reprodução automática", [r("A", 5), r("A", 198), r("B", 1)], .finished),
        ("fim sem reprodução automática", [r("A", 5), r("A", 197), r("A", 0, playing: false)], .finished),
        ("fim com o Spotify parado", [r("A", 5), r("A", 197), nil], .finished),
        ("mudaste de álbum a meio", [r("A", 5), r("A", 60), r("B", 1)], .abandoned),
        ("pausa a meio", [r("A", 5), r("A", 60, playing: false), r("A", 60, playing: false)], .continuing),
    ]
    var allOK = true
    for (name, readings, expected) in cases {
        var watch = AlbumWatch(), result = AlbumWatch.Result.continuing
        for reading in readings where result == .continuing { result = watch.observe(reading) }
        print(result == expected ? "ok    " : "FALHA ", name)
        allOK = allOK && result == expected
    }
    return allOK
}
