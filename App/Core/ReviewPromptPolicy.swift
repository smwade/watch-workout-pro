import Foundation

struct ReviewPromptPolicy {
    static let historyKey = "reviewPromptHistory"
    static let reviewURL = URL(string: "https://apps.apple.com/app/id6822902745?action=write-review")!
    struct History: Codable {
        var firstUse: Date
        var requests: [Date] = []
        var lastVersion: String?
        var openedReviewPage = false
    }
    static func history(defaults: UserDefaults, now: Date) -> History {
        if let data = defaults.data(forKey: historyKey), let saved = try? JSONDecoder().decode(History.self, from: data) { return saved }
        return History(firstUse: now)
    }
    static func recordFirstUse(defaults: UserDefaults, now: Date = .now) {
        guard defaults.data(forKey: historyKey) == nil else { return }
        save(History(firstUse: now), defaults: defaults)
    }
    static func eligible(history: History, workoutsCreated: Int, schedule: [ScheduleEntry], version: String, now: Date, calendar: Calendar = .current) -> Bool {
        guard !history.openedReviewPage, calendar.startOfDay(for: now) > calendar.startOfDay(for: history.firstUse),
              now.timeIntervalSince(history.firstUse) >= 24 * 60 * 60, history.lastVersion != version else { return false }
        let usedScheduling = schedule.contains { $0.complete || ($0.published && $0.date < calendar.startOfDay(for: now)) }
        guard workoutsCreated >= 2 || usedScheduling else { return false }
        let recent = history.requests.filter { now.timeIntervalSince($0) < 365 * 24 * 60 * 60 }
        guard recent.count < 3 else { return false }
        if let last = history.requests.max(), now.timeIntervalSince(last) < 90 * 24 * 60 * 60 { return false }
        return true
    }
    static func recordRequest(defaults: UserDefaults, version: String, now: Date = .now) {
        var value = history(defaults: defaults, now: now)
        value.requests = value.requests.filter { now.timeIntervalSince($0) < 365 * 24 * 60 * 60 } + [now]
        value.lastVersion = version
        save(value, defaults: defaults)
    }
    static func recordReviewPageOpened(defaults: UserDefaults, now: Date = .now) {
        var value = history(defaults: defaults, now: now)
        value.openedReviewPage = true
        save(value, defaults: defaults)
    }
    private static func save(_ value: History, defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: historyKey) }
    }
}
