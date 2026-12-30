import Foundation

/// Segundos de foco por dia ("2026-12-30") e por atividade.
final class FocusLog: ObservableObject {
    static let shared = FocusLog()
    @Published var days: [String: [String: Double]] = [:]
    @Published var goalHours = UserDefaults.standard.object(forKey: "goalHours") as? Int ?? 10 {
        didSet { UserDefaults.standard.set(goalHours, forKey: "goalHours") }
    }
    private var unsaved = 0.0
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Ilha/foco.json")

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([String: [String: Double]].self, from: data) { days = saved }
    }

    static func key(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    func add(_ seconds: Double, mood: String, date: Date = Date()) {
        days[Self.key(date), default: [:]][mood, default: 0] += seconds
        unsaved += seconds
        if unsaved >= 30 { save() }
    }

    func save() {
        guard unsaved > 0 else { return }
        unsaved = 0
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(days).write(to: file, options: .atomic)
    }

    /// mood = nil soma as duas atividades.
    func seconds(on date: Date, mood: String? = nil) -> Double {
        let entry = days[Self.key(date)] ?? [:]
        return mood.map { entry[$0] ?? 0 } ?? entry.values.reduce(0, +)
    }

    func week(_ calendar: Calendar, mood: String? = nil) -> Double {
        guard let start = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else { return 0 }
        return (0..<7).reduce(0) { $0 + seconds(on: calendar.date(byAdding: .day, value: $1, to: start)!, mood: mood) }
    }
}
