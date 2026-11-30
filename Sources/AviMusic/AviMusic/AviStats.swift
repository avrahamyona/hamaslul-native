import SwiftUI

// Real listened time on this phone only (the site's monthly-listening.js rule: never infer from a queued or tapped song).
// Stored locally. Seconds per day and per artist per month.
@MainActor
final class AviStats: ObservableObject {
    static let shared = AviStats()
    @Published private(set) var days: [String: Double] = [:]          // yyyy-MM-dd -> seconds
    @Published private(set) var artists: [String: [String: Double]] = [:]  // yyyy-MM -> artist -> seconds
    private let ud = UserDefaults.standard
    private var dirty = 0
    private let df: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()

    init() {
        days = (ud.dictionary(forKey: "avi.stats.days") as? [String: Double]) ?? [:]
        artists = (ud.dictionary(forKey: "avi.stats.artists") as? [String: [String: Double]]) ?? [:]
    }
    private var lastPos: Double = -1
    private var lastID: String?
    /// Counts only real advance of the playhead (0.1 to 2 s since the last tick), so buffering, seeking and stalls add nothing.
    func tick(position: Double, id: String?, artist: String?) {
        defer { lastPos = position; lastID = id }
        guard id == lastID, lastPos >= 0 else { return }
        let d = position - lastPos
        if d > 0.1 && d < 2 { add(d, artist: artist) }
    }
    func add(_ secs: Double, artist: String?) {
        let d = df.string(from: Date())
        days[d, default: 0] += secs
        if let a = artist, !a.isEmpty { artists[String(d.prefix(7)), default: [:]][a, default: 0] += secs }
        dirty += 1
        if dirty >= 20 { flush() }
    }
    func flush() {
        dirty = 0
        ud.set(days, forKey: "avi.stats.days")
        ud.set(artists, forKey: "avi.stats.artists")
    }
    func seconds(lastDays n: Int) -> Double {
        (0..<n).reduce(0) { acc, i in
            let d = df.string(from: Calendar.current.date(byAdding: .day, value: -i, to: Date())!)
            return acc + (days[d] ?? 0)
        }
    }
    var today: Double { seconds(lastDays: 1) }
    var month: Double { let p = String(df.string(from: Date()).prefix(7)); return days.filter { $0.key.hasPrefix(p) }.values.reduce(0, +) }
    var total: Double { days.values.reduce(0, +) }
    var topArtists: [(String, Double)] {
        let p = String(df.string(from: Date()).prefix(7))
        return (artists[p] ?? [:]).sorted { $0.value > $1.value }.prefix(10).map { ($0.key, $0.value) }
    }
}

struct StatsView: View {
    @ObservedObject private var s = AviStats.shared
    private func fmt(_ x: Double) -> String {
        let m = Int(x / 60)
        return m >= 60 ? "\(m / 60) שע׳ \(m % 60) דק׳" : "\(m) דק׳"
    }
    var body: some View {
        List {
            Section("זמן האזנה משוער לשירים, במכשיר הזה בלבד") {
                row("היום", s.today)
                row("7 ימים אחרונים", s.seconds(lastDays: 7))
                row("החודש", s.month)
                row("מההתחלה", s.total)
            }
            Section("האמנים של החודש") {
                if s.topArtists.isEmpty { Text("עוד אין נתונים").foregroundStyle(.secondary) }
                ForEach(s.topArtists, id: \.0) { a in row(a.0, a.1) }
            }
        }
        .navigationTitle("סטטיסטיקות")
        .onDisappear { s.flush() }
    }
    private func row(_ t: String, _ x: Double) -> some View {
        HStack { Text(t); Spacer(); Text(fmt(x)).foregroundStyle(.secondary) }
    }
}
