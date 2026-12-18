import Foundation

struct DayStats: Codable, Equatable {
    var pomodoros: Int = 0
    var focusSeconds: Double = 0
}

/// One completed focus session and what the user set out to do in it.
struct SessionRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var intention: String
    /// nil until the user answers "did you get it done?".
    var achieved: Bool?
}

struct DayEntry: Identifiable {
    let date: Date
    let stats: DayStats
    var id: Date { date }
}

/// Tracks completed pomodoros per calendar day, persisted to UserDefaults.
@MainActor
final class StatsStore: ObservableObject {
    private static let storageKey = "dailyStats"
    private let defaults = UserDefaults.standard

    @Published private(set) var days: [String: DayStats]
    /// Completed sessions that had an intention, oldest first.
    @Published private(set) var sessions: [SessionRecord] {
        didSet { defaults.set(try? JSONEncoder().encode(sessions), forKey: Self.sessionsKey) }
    }
    private static let sessionsKey = "sessionLog"
    private static let maxSessions = 1000

    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init() {
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([String: DayStats].self, from: data) {
            days = decoded
        } else {
            days = [:]
        }
        if let data = defaults.data(forKey: Self.sessionsKey),
           let decoded = try? JSONDecoder().decode([SessionRecord].self, from: data) {
            sessions = decoded
        } else {
            sessions = []
        }
    }

    /// Logs a finished session's intention and returns its id so the outcome can be set later.
    @discardableResult
    func recordIntention(_ intention: String, on date: Date = Date()) -> UUID {
        let record = SessionRecord(date: date, intention: intention)
        sessions.append(record)
        if sessions.count > Self.maxSessions { sessions.removeFirst(sessions.count - Self.maxSessions) }
        return record.id
    }

    func setOutcome(_ achieved: Bool?, for id: UUID) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[i].achieved = achieved
    }

    func deleteSession(_ id: UUID) {
        sessions.removeAll { $0.id == id }
    }

    /// Today's sessions with intentions, oldest first.
    var todaySessions: [SessionRecord] {
        let start = Calendar.current.startOfDay(for: Date())
        return sessions.filter { $0.date >= start }
    }

    /// Sessions with intentions from the last `count` days, newest first.
    func recentSessions(days count: Int) -> [SessionRecord] {
        let cal = Calendar.current
        guard let start = cal.date(byAdding: .day, value: -(count - 1), to: cal.startOfDay(for: Date())) else { return [] }
        return sessions.filter { $0.date >= start }.reversed()
    }

    static func key(for date: Date) -> String {
        keyFormatter.string(from: date)
    }

    var today: DayStats {
        days[Self.key(for: Date())] ?? DayStats()
    }

    func recordPomodoro(focusSeconds: TimeInterval, on date: Date = Date()) {
        let key = Self.key(for: date)
        var entry = days[key] ?? DayStats()
        entry.pomodoros += 1
        entry.focusSeconds += focusSeconds
        days[key] = entry
        persist()
    }

    func resetToday() {
        days[Self.key(for: Date())] = nil
        persist()
    }

    /// The last `count` days, oldest first, including days with no sessions.
    func history(days count: Int) -> [DayEntry] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return (0..<count).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: start) else { return nil }
            return DayEntry(date: date, stats: days[Self.key(for: date)] ?? DayStats())
        }
    }

    /// Highest daily count on any day other than today.
    var bestPreviousDay: Int {
        let todayKey = Self.key(for: Date())
        return days.filter { $0.key != todayKey }.map(\.value.pomodoros).max() ?? 0
    }

    var totalPomodoros: Int {
        days.values.reduce(0) { $0 + $1.pomodoros }
    }

    /// Consecutive days (ending today, or yesterday if today has none yet) with at least one pomodoro.
    var currentStreak: Int {
        let cal = Calendar.current
        var date = cal.startOfDay(for: Date())
        if (days[Self.key(for: date)]?.pomodoros ?? 0) == 0 {
            date = cal.date(byAdding: .day, value: -1, to: date)!
        }
        var streak = 0
        while (days[Self.key(for: date)]?.pomodoros ?? 0) > 0 {
            streak += 1
            date = cal.date(byAdding: .day, value: -1, to: date)!
        }
        return streak
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(days), forKey: Self.storageKey)
    }
}
