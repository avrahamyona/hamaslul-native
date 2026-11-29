import Foundation
import Combine
import WidgetKit

struct TaskItem: Codable, Identifiable, Equatable {
    var id: Int
    var title: String
    var area: String
    var time: String
    var day: String
    var done: Bool
}

struct Gibush: Codable, Equatable {
    var best: String = "14:10"
    var goal: String = "12:30"
    var week: Int = 0
    var goalWeek: Int = 3
}

struct Social: Codable, Equatable {
    var ready: Int = 0
    var edit: Int = 0
}

// Same JSON schema as the web app (mislol.v1) so exports import cleanly.
// Every field is optional at decode time so older backups (web app, v0.2) still load.
struct AppState: Codable, Equatable {
    var tasks: [TaskItem] = []
    var auto: Bool = true
    var candle: String = "16:16"
    var havdalah: String = "17:20"
    var manual: Bool = false
    var gibush: Gibush = Gibush()
    var social: Social = Social()
    var showCalRem: Bool = true

    private enum CodingKeys: String, CodingKey {
        case tasks, auto, candle, havdalah, manual, gibush, social, showCalRem
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tasks = try c.decodeIfPresent([TaskItem].self, forKey: .tasks) ?? []
        auto = try c.decodeIfPresent(Bool.self, forKey: .auto) ?? true
        candle = try c.decodeIfPresent(String.self, forKey: .candle) ?? "16:16"
        havdalah = try c.decodeIfPresent(String.self, forKey: .havdalah) ?? "17:20"
        manual = try c.decodeIfPresent(Bool.self, forKey: .manual) ?? false
        gibush = try c.decodeIfPresent(Gibush.self, forKey: .gibush) ?? Gibush()
        social = try c.decodeIfPresent(Social.self, forKey: .social) ?? Social()
        showCalRem = try c.decodeIfPresent(Bool.self, forKey: .showCalRem) ?? true
    }
}

final class Store: ObservableObject {
    @Published var state = AppState() { didSet { persist() } }
    @Published var pendingAddFocus = false

    static let areas = ["לימודים", "מד״א", "הדרכה", "עלה הדס", "כושר", "הרחבת אופקים", "אחר"]
    static let groups: [(String, [String])] = [
        ("לימודים", ["לימודים"]),
        ("התנדבות", ["מד״א", "הדרכה", "עלה הדס"]),
        ("הרחבת אופקים", ["הרחבת אופקים", "אישי", "אחר"])
    ]

    private var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("hamaslul-state.json")
    }

    init() { load() }

    func load() {
        guard let data = try? Data(contentsOf: url),
              let s = try? JSONDecoder().decode(AppState.self, from: data) else { return }
        state = s
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: url, options: .atomic)
        publishWidgetSnapshot()
    }

    // Share a tiny snapshot with the widget extension via the App Group,
    // then ask WidgetKit to refresh. No-op if the group is not provisioned.
    func publishWidgetSnapshot() {
        let today = Store.todayKey
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let counts = (0..<7).map { i -> Int in
            let d = cal.date(byAdding: .day, value: i, to: start) ?? start
            return state.tasks.filter { $0.day == Store.key(of: d) && !$0.done }.count
        }
        let snap = WidgetSnapshot(
            updated: Date(),
            greeting: greeting,
            todayOpen: state.tasks.filter { $0.day == today && !$0.done }.count,
            todayTasks: tasks(for: today).prefix(3).map { SnapTask(title: $0.title, area: $0.area, time: $0.time, done: $0.done) },
            gibushWeek: state.gibush.week,
            gibushGoalWeek: state.gibush.goalWeek,
            socialReady: state.social.ready,
            socialEdit: state.social.edit,
            candle: state.candle,
            havdalah: state.havdalah,
            shabbatActive: state.manual,
            weekCounts: counts)
        WidgetSnapshotStore.save(snap)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func exportData() -> Data {
        (try? JSONEncoder().encode(state)) ?? Data()
    }

    func importData(_ data: Data) -> Bool {
        guard let s = try? JSONDecoder().decode(AppState.self, from: data) else { return false }
        state = s
        return true
    }

    // MARK: - Dates

    static func key(of d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    static var todayKey: String { key(of: Date()) }

    private static func mins(_ t: String) -> Int {
        let p = t.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return 0 }
        return p[0] * 60 + p[1]
    }

    func shabbatNow(_ d: Date = Date()) -> Bool {
        if state.manual { return true }
        if !state.auto { return false }
        let c = Calendar.current
        let weekday = c.component(.weekday, from: d) // 1=Sun ... 6=Fri, 7=Sat
        let m = c.component(.hour, from: d) * 60 + c.component(.minute, from: d)
        return (weekday == 6 && m >= Store.mins(state.candle)) ||
               (weekday == 7 && m < Store.mins(state.havdalah))
    }

    // Any reminder code must check this first (parity with the web app).
    func canNotify() -> Bool { !shabbatNow() }

    var greeting: String {
        let hr = Calendar.current.component(.hour, from: Date())
        let g: String
        switch hr {
        case ..<5: g = "לילה טוב"
        case ..<12: g = "בוקר טוב"
        case ..<18: g = "צהריים טובים"
        default: g = "ערב טוב"
        }
        return g + ", אברהם"
    }

    static let hebrewDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "EEEE d.M"
        return f
    }()

    func tasks(for dayKey: String) -> [TaskItem] {
        state.tasks.filter { $0.day == dayKey }
            .sorted { ($0.time.isEmpty ? "99" : $0.time) < ($1.time.isEmpty ? "99" : $1.time) }
    }

    func openCount(dayKey: String, areas: [String]) -> Int {
        state.tasks.filter { areas.contains($0.area) && $0.day == dayKey && !$0.done }.count
    }

    func addTask(title: String, area: String, time: String) {
        state.tasks.append(TaskItem(id: Int(Date().timeIntervalSince1970 * 1000),
                                    title: title, area: area, time: time,
                                    day: Store.todayKey, done: false))
    }
}
