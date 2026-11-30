import SwiftUI

// Stage 3: sketches 5 (fitness), 6 (weekly review), 7 (zmanim), 9 (mood), 11 (backup).

// MARK: - 5: combat fitness

struct FitnessView: View {
    @EnvironmentObject var extras: ExtrasStore
    @State private var run = ""
    @State private var pushups = ""
    @State private var situps = ""
    private let letters = ["א", "ב", "ג", "ד", "ה", "ו", "ש"]

    private func weekCounts() -> [Int] {
        let cal = Calendar.current
        let sun = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())) ?? Date()
        return (0..<7).map { i in
            let k = Store.key(of: cal.date(byAdding: .day, value: i, to: sun) ?? sun)
            return extras.data.fit.filter { $0.day == k }.count
        }
    }
    var body: some View {
        let counts = weekCounts()
        let total = counts.reduce(0, +)
        let last = extras.data.fit.last
        SketchScreen(title: "כושר קרבי", subtitle: "מעקב ביצועים שבועי") {
            HStack(spacing: 12) {
                stat(last?.situps ?? 0, "כפיפות בטן", 0)
                stat(last?.pushups ?? 0, "שכיבות שמיכה", 1)
                VStack(spacing: 6) {
                    Text(last?.run.isEmpty == false ? last!.run : "—").font(.system(size: 30))
                    Text("ריצת 2 ק\"מ").font(.system(size: 13))
                }
                .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 110).background(T.charcoal)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            Text("אימונים השבוע").foregroundStyle(T.charcoal).padding(.top, 8)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(i % 2 == 0 ? T.charcoal : T.orange)
                            .frame(height: CGFloat(max(counts[i], 0)) * 50 + 16)
                        Text(letters[i]).font(.callout).foregroundStyle(T.charcoal)
                    }.frame(maxWidth: .infinity)
                }
            }
            .frame(height: 260, alignment: .bottom)
            Text("מטרה שבועית: 5 אימונים · הושלמו \(total)").foregroundStyle(T.charcoal)
            Divider().overlay(T.line)
            Text("אימון חדש").font(.headline).foregroundStyle(T.charcoal)
            HStack(spacing: 8) {
                TextField("ריצה 8:45", text: $run).fieldStyle()
                TextField("שכיבות", text: $pushups).keyboardType(.numberPad).fieldStyle()
                TextField("כפיפות", text: $situps).keyboardType(.numberPad).fieldStyle()
            }
            Button("שמור אימון") {
                extras.data.fit.append(FitEntry(id: ExtrasStore.newId(), day: Store.todayKey, run: run,
                                                pushups: Int(pushups) ?? 0, situps: Int(situps) ?? 0))
                run = ""; pushups = ""; situps = ""
            }
            .buttonStyle(.borderedProminent).tint(T.orange).foregroundStyle(T.charcoal)
        }
    }
    private func stat(_ n: Int, _ label: String, _ i: Int) -> some View {
        VStack(spacing: 6) {
            Text("\(n)").font(.system(size: 30))
            Text(label).font(.system(size: 13))
        }
        .foregroundStyle(blockFg(i + 1)).frame(maxWidth: .infinity, minHeight: 110)
        .background(blockBg(i + 1))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - 6: weekly review

struct WeeklyReviewView: View {
    @EnvironmentObject var extras: ExtrasStore
    private let items = ["מה הושלם השבוע", "מה לא הושלם ולמה", "תכנון השבוע הבא", "הרגל אחד לחזק", "תודה על דבר אחד"]
    private var weekKey: String {
        let c = Calendar.current.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())
        return "\(c.yearForWeekOfYear ?? 0)-W\(c.weekOfYear ?? 0)"
    }
    var body: some View {
        let done = Set(extras.data.reviews[weekKey] ?? [])
        SketchScreen(title: "סקירה שבועית", subtitle: "מוצאי שבת · 20:00") {
            VStack(spacing: 26) {
                ForEach(0..<5, id: \.self) { i in
                    Button {
                        var s = done
                        if s.contains(i) { s.remove(i) } else { s.insert(i) }
                        extras.data.reviews[weekKey] = Array(s).sorted()
                    } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(done.contains(i) ? T.charcoal : Color.white)
                                .frame(width: 34, height: 34)
                            Text(items[i]).font(.system(size: 18)).foregroundStyle(T.charcoal)
                            Spacer()
                        }
                    }.buttonStyle(.plain)
                }
            }
            .padding(24).background(T.orange)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text("הושלמו \(done.count) מתוך 5 סעיפי הסקירה").foregroundStyle(T.charcoal)
                .frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(i < done.count ? T.charcoal : T.orange).frame(width: 22, height: 22)
                }
            }.frame(maxWidth: .infinity)
            if done.count == 5 { Text("שבוע טוב!").font(.title3).foregroundStyle(T.charcoal).frame(maxWidth: .infinity) }
        }
    }
}

// MARK: - 7: zmanim (computed on device, no network)

enum Zmanim {
    // Petah Tikva
    static let lat = 32.0871, lon = 34.8878

    // NOAA solar calculation. Returns minutes after local midnight (Asia/Jerusalem), or nil.
    static func sunMinutes(for date: Date, zenith: Double, rising: Bool) -> Double? {
        var cal = Calendar(identifier: .gregorian)
        let tz = TimeZone(identifier: "Asia/Jerusalem")!
        cal.timeZone = tz
        let doy = Double(cal.ordinality(of: .day, in: .year, for: date) ?? 1)
        let offset = Double(tz.secondsFromGMT(for: date)) / 3600
        let rad = Double.pi / 180
        let g = 2 * Double.pi / 365 * (doy - 1)
        let eqt = 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g) - 0.014615 * cos(2 * g) - 0.040849 * sin(2 * g))
        let decl = 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g) - 0.006758 * cos(2 * g) + 0.000907 * sin(2 * g)
            - 0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)
        let cosH = cos(zenith * rad) / (cos(lat * rad) * cos(decl)) - tan(lat * rad) * tan(decl)
        guard abs(cosH) <= 1 else { return nil }
        let ha = acos(cosH) / rad
        let noon = 720 - 4 * lon - eqt + offset * 60
        return rising ? noon - 4 * ha : noon + 4 * ha
    }
    static func fmt(_ m: Double) -> String {
        let t = Int(m.rounded())
        return String(format: "%02d:%02d", (t / 60) % 24, t % 60)
    }
    // (name, minutes) in order
    static func times(for date: Date) -> [(String, Double)] {
        guard let rise = sunMinutes(for: date, zenith: 90.833, rising: true),
              let set = sunMinutes(for: date, zenith: 90.833, rising: false),
              let tzeit = sunMinutes(for: date, zenith: 98.5, rising: false) else { return [] }
        let hour = (set - rise) / 12        // sha'a zmanit (GRA)
        return [("נץ החמה", rise),
                ("סוף זמן קריאת שמע", rise + 3 * hour),
                ("חצות היום", rise + 6 * hour),
                ("מנחה גדולה", rise + 6.5 * hour),
                ("שקיעת החמה", set),
                ("צאת הכוכבים", tzeit)]
    }
}

struct ZmanimView: View {
    var body: some View {
        let now = Date()
        let list = Zmanim.times(for: now)
        let cal = Calendar.current
        let nowMin = Double(cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now))
        let heb: String = {
            var h = Calendar(identifier: .hebrew); h.locale = Locale(identifier: "he_IL")
            let f = DateFormatter(); f.calendar = h; f.locale = Locale(identifier: "he_IL")
            f.dateFormat = "d בMMMM"; return f.string(from: now)
        }()
        SketchScreen(title: "זמנים הלכתיים", subtitle: "פתח תקווה · \(heb)") {
            ForEach(Array(list.enumerated()), id: \.offset) { i, z in
                HStack {
                    Text(z.0).font(.system(size: 18))
                    Spacer()
                    Text(Zmanim.fmt(z.1)).font(.system(size: 20).monospacedDigit())
                }
                .foregroundStyle(blockFg(i)).padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: 64).background(blockBg(i))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if let next = list.first(where: { $0.1 > nowMin }) {
                let diff = Int(next.1 - nowMin)
                Text("התזכורת הבאה: \(next.0) בעוד \(diff / 60) שעות ו-\(diff % 60) דקות")
                    .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 60)
                    .background(T.charcoal).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Text("חישוב לפי הגר״א, בקירוב. לא לפסיקה למעשה. תמיד לבדוק מול לוח מוסמך.")
                .font(.caption).foregroundStyle(T.mut)
        }
    }
}

// MARK: - 9: mood and energy

struct MoodView: View {
    @EnvironmentObject var extras: ExtrasStore
    @State private var mood = 2
    @State private var energy = 7
    private let names = ["קשה", "לא מי יודע מה", "בסדר", "טוב", "מצוין"]

    var body: some View {
        let week = Set((0..<7).map { Store.key(of: Calendar.current.date(byAdding: .day, value: -$0, to: Date()) ?? Date()) })
        let recent = extras.data.moods.filter { week.contains($0.day) }
        let avg = recent.isEmpty ? 0 : Double(recent.map { $0.mood + 1 }.reduce(0, +)) / Double(recent.count)
        SketchScreen(title: "מצב רוח ואנרגיה", subtitle: "איך אתה מרגיש היום?") {
            HStack(spacing: 12) {
                ForEach(0..<5, id: \.self) { i in
                    Button { mood = i } label: { face(i, selected: mood == i) }.buttonStyle(.plain)
                }
            }.frame(maxWidth: .infinity).padding(.top, 20)
            Text("מצב רוח: \(names[mood])").foregroundStyle(T.charcoal).frame(maxWidth: .infinity)
            Text("רמת אנרגיה").foregroundStyle(T.charcoal).padding(.top, 12)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(T.charcoal)
                    Capsule().fill(T.orange).frame(width: g.size.width * CGFloat(energy) / 10)
                }
            }.frame(height: 26)
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in })
            Stepper("\(energy) מתוך 10", value: $energy, in: 1...10).foregroundStyle(T.charcoal)
            Button("רשום") {
                extras.data.moods.removeAll { $0.day == Store.todayKey }
                extras.data.moods.append(MoodEntry(id: ExtrasStore.newId(), day: Store.todayKey, mood: mood, energy: energy))
            }
            .font(.system(size: 22)).foregroundStyle(T.charcoal)
            .frame(width: 200, height: 64).background(T.orange).clipShape(Capsule())
            .frame(maxWidth: .infinity)
            Text(recent.isEmpty ? "עוד אין רישומים השבוע" : String(format: "הממוצע השבועי: %.1f/5", avg))
                .font(.callout).foregroundStyle(T.charcoal).frame(maxWidth: .infinity)
        }
    }
    // Simple face: circle, two eyes, mouth that goes from frown to smile.
    private func face(_ i: Int, selected: Bool) -> some View {
        let size: CGFloat = selected ? 64 : 50
        return ZStack {
            Circle().fill(i % 2 == 0 ? T.charcoal : T.orange)
            VStack(spacing: size * 0.12) {
                HStack(spacing: size * 0.22) {
                    Circle().fill(i % 2 == 0 ? Color.white : T.charcoal).frame(width: size * 0.1)
                    Circle().fill(i % 2 == 0 ? Color.white : T.charcoal).frame(width: size * 0.1)
                }
                Capsule().fill(i % 2 == 0 ? Color.white : T.charcoal)
                    .frame(width: size * 0.3, height: size * CGFloat(0.04 + 0.04 * Double(i)))
            }
        }.frame(width: size, height: size)
    }
}

// MARK: - 11: backup and restore

struct BackupView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var extras: ExtrasStore
    @State private var fileURL: URL?

    private func size(_ d: Data) -> String {
        d.count > 1024 * 1024 ? String(format: "%.1f MB", Double(d.count) / 1048576)
                              : "\(max(1, d.count / 1024)) KB"
    }
    private func makeBackup() {
        struct Bundle: Codable { var app: AppState; var extras: ExtrasData }
        let b = Bundle(app: store.state, extras: extras.data)
        guard let d = try? JSONEncoder().encode(b) else { return }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("hamaslul-backup.json")
        try? d.write(to: u, options: .atomic)
        fileURL = u
        extras.data.lastBackup = Date()
    }
    var body: some View {
        let tasks = (try? JSONEncoder().encode(store.state.tasks)) ?? Data()
        let habits = (try? JSONEncoder().encode(extras.data.habits)) ?? Data()
        let settings = (try? JSONEncoder().encode([store.state.candle, store.state.havdalah])) ?? Data()
        SketchScreen(title: "גיבוי ושחזור", subtitle: "הנתונים שלך שמורים") {
            Image(systemName: "icloud.fill").font(.system(size: 80)).foregroundStyle(.white)
                .frame(width: 200, height: 200).background(T.charcoal).clipShape(Circle())
                .frame(maxWidth: .infinity)
            Text(extras.data.lastBackup.map { "גיבוי אחרון: \($0.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "he_IL"))))" } ?? "עוד לא גובה")
                .foregroundStyle(T.charcoal).frame(maxWidth: .infinity)
            ForEach(Array([("משימות", tasks), ("הרגלים ורצפים", habits), ("הגדרות", settings)].enumerated()), id: \.offset) { i, r in
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.0).font(.system(size: 18))
                    Text("גודל: \(size(r.1))").font(.system(size: 13))
                }
                .foregroundStyle(blockFg(i)).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(blockBg(i)).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if let u = fileURL {
                ShareLink(item: u) {
                    Text("שמור את הקובץ").font(.system(size: 22)).foregroundStyle(T.charcoal)
                        .frame(width: 240, height: 64).background(T.charcoal.opacity(0.1)).clipShape(Capsule())
                }.frame(maxWidth: .infinity)
            }
            Button("גבה עכשיו") { makeBackup() }
                .font(.system(size: 22)).foregroundStyle(T.charcoal)
                .frame(width: 240, height: 64).background(T.orange).clipShape(Capsule())
                .frame(maxWidth: .infinity)
            Text("הקובץ נשמר דרך גיליון השיתוף של האייפון (קבצים, מייל או כל מקום שתבחר). שחזור נמצא בלשונית עוד.")
                .font(.caption).foregroundStyle(T.mut)
        }
    }
}
