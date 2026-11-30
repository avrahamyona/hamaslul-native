import SwiftUI

// Stage 2: sketches 1 (timeline), 2 (habits), 3 (focus timer), 4 (exam countdown),
// 8 (quick add), 12 (ideas box). Own small store/JSON file, AppState untouched.

// MARK: - Data

struct IdeaItem: Codable, Identifiable, Equatable { var id: Int; var text: String; var done: Bool }
struct Chapter: Codable, Identifiable, Equatable {
    var id: Int; var title: String; var status: Int   // 0 טרם, 1 בתהליך, 2 הושלם
}
struct ExamItem: Codable, Identifiable, Equatable {
    var id: Int; var name: String; var date: Date; var chapters: [Chapter] = []
}
struct HabitItem: Codable, Identifiable, Equatable {
    var id: Int; var name: String; var days: [String] = []   // Store.key(of:) day keys
}
struct FitEntry: Codable, Identifiable, Equatable {
    var id: Int; var day: String; var run: String; var pushups: Int; var situps: Int
}
struct MoodEntry: Codable, Identifiable, Equatable {
    var id: Int; var day: String; var mood: Int; var energy: Int   // mood 0..4, energy 1..10
}
struct ExtrasData: Codable, Equatable {
    var ideas: [IdeaItem] = []
    var exams: [ExamItem] = []
    var habits: [HabitItem] = []
    var focusDays: [String] = []                              // one entry per finished session
    var fit: [FitEntry] = []
    var moods: [MoodEntry] = []
    var reviews: [String: [Int]] = [:]                        // week key -> checked item indexes
    var lastBackup: Date? = nil

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        ideas = try c.decodeIfPresent([IdeaItem].self, forKey: .ideas) ?? []
        exams = try c.decodeIfPresent([ExamItem].self, forKey: .exams) ?? []
        habits = try c.decodeIfPresent([HabitItem].self, forKey: .habits) ?? []
        focusDays = try c.decodeIfPresent([String].self, forKey: .focusDays) ?? []
        fit = try c.decodeIfPresent([FitEntry].self, forKey: .fit) ?? []
        moods = try c.decodeIfPresent([MoodEntry].self, forKey: .moods) ?? []
        reviews = try c.decodeIfPresent([String: [Int]].self, forKey: .reviews) ?? [:]
        lastBackup = try c.decodeIfPresent(Date.self, forKey: .lastBackup)
    }
    enum K: String, CodingKey { case ideas, exams, habits, focusDays, fit, moods, reviews, lastBackup }
}

final class ExtrasStore: ObservableObject {
    @Published var data = ExtrasData() { didSet { save() } }
    private var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("hamaslul-extras.json")
    }
    init() {
        if let d = try? Data(contentsOf: url),
           let v = try? JSONDecoder().decode(ExtrasData.self, from: d) { data = v }
    }
    private func save() {
        if let d = try? JSONEncoder().encode(data) { try? d.write(to: url, options: .atomic) }
    }
    static func newId() -> Int { Int(Date().timeIntervalSince1970 * 1000) }

    func streak(_ h: HabitItem) -> Int {
        let cal = Calendar.current
        var day = cal.startOfDay(for: Date())
        if !h.days.contains(Store.key(of: day)) { day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        var n = 0
        while h.days.contains(Store.key(of: day)) {
            n += 1
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return n
    }
}

func daysLeft(_ d: Date) -> Int {
    let c = Calendar.current
    return c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: d)).day ?? 0
}

// MARK: - Shared pieces

// Alternating charcoal / orange blocks, as in the sketches.
func blockFg(_ i: Int) -> Color { i % 2 == 0 ? .white : T.charcoal }
func blockBg(_ i: Int) -> Color { i % 2 == 0 ? T.charcoal : T.orange }

struct SketchScreen<C: View>: View {
    let title: String
    let subtitle: String
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: C
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.system(size: 30, weight: .regular)).foregroundStyle(T.charcoal)
                        Text(subtitle).font(.system(size: 15)).foregroundStyle(T.mut)
                    }
                    Spacer()
                    Button("סגור") { dismiss() }.foregroundStyle(T.charcoal)
                }
                content
            }
            .padding(20)
        }
        .background(Color.white)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

// MARK: - 1: daily timeline

struct TimelineView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        SketchScreen(title: "ציר זמן יומי", subtitle: "היום כולו במבט אחד") {
            let items = store.tasks(for: Store.todayKey)
            if items.isEmpty {
                Text("אין כלום להיום. הוסף משימה.").foregroundStyle(T.mut).padding(.top, 30)
            }
            HStack(alignment: .top, spacing: 0) {
                // line + dots (right side in RTL, first child)
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, _ in
                        Circle().fill(blockBg(i)).frame(width: 18, height: 18)
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .frame(height: 70, alignment: .center)
                        if i < items.count - 1 { Spacer().frame(height: 40) }
                    }
                }
                .frame(width: 24)
                .background(alignment: .center) {
                    Capsule().fill(T.charcoal).frame(width: 6)
                }
                VStack(spacing: 40) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, t in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.time.isEmpty ? "—" : t.time).font(.system(size: 20))
                            Text(t.title).font(.system(size: 15)).strikethrough(t.done)
                        }
                        .foregroundStyle(blockFg(i))
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
                        .background(blockBg(i))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(.trailing, 14)
            }
        }
    }
}

// MARK: - 2: habits and streaks

struct HabitsView: View {
    @EnvironmentObject var extras: ExtrasStore
    @State private var name = ""
    var body: some View {
        SketchScreen(title: "הרגלים ורצפים", subtitle: "כל יום מוסיף לשרשרת") {
            HStack(spacing: 8) {
                TextField("הרגל חדש", text: $name).textFieldStyle(.plain).fieldStyle()
                Button("הוסף") {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    guard !n.isEmpty else { return }
                    extras.data.habits.append(HabitItem(id: ExtrasStore.newId(), name: n)); name = ""
                }
                .buttonStyle(.borderedProminent).tint(T.orange).foregroundStyle(T.charcoal)
            }
            ForEach(Array(extras.data.habits.enumerated()), id: \.element.id) { i, h in
                let doneToday = h.days.contains(Store.todayKey)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(h.name).font(.system(size: 20))
                            Text("רצף נוכחי").font(.system(size: 13))
                        }
                        Spacer()
                        VStack(spacing: 0) {
                            Text("\(extras.streak(h))").font(.system(size: 44, weight: .regular))
                            Text("ימים").font(.system(size: 13))
                        }
                    }
                    HStack(spacing: 8) {
                        ForEach(0..<7, id: \.self) { k in
                            let d = Calendar.current.date(byAdding: .day, value: k - 6, to: Date()) ?? Date()
                            RoundedRectangle(cornerRadius: 7)
                                .fill(blockFg(i).opacity(h.days.contains(Store.key(of: d)) ? 1 : 0.25))
                                .frame(width: 34, height: 34)
                        }
                        Spacer()
                        Button(doneToday ? "בוטל" : "בוצע היום") {
                            toggle(h)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(blockFg(i)).foregroundStyle(blockBg(i))
                        .font(.system(size: 14, weight: .bold))
                    }
                }
                .foregroundStyle(blockFg(i))
                .padding(18)
                .background(blockBg(i))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contextMenu {
                    Button("מחק", role: .destructive) { extras.data.habits.removeAll { $0.id == h.id } }
                }
            }
        }
    }
    private func toggle(_ h: HabitItem) {
        guard let i = extras.data.habits.firstIndex(where: { $0.id == h.id }) else { return }
        let k = Store.todayKey
        if let j = extras.data.habits[i].days.firstIndex(of: k) { extras.data.habits[i].days.remove(at: j) }
        else { extras.data.habits[i].days.append(k) }
    }
}

// MARK: - 3: focus timer

struct FocusView: View {
    @EnvironmentObject var extras: ExtrasStore
    static let total: TimeInterval = 25 * 60
    @State private var endDate: Date?
    @State private var remaining: TimeInterval = FocusView.total
    private let tick = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var today: Int { extras.data.focusDays.filter { $0 == Store.todayKey }.count }
    private var weekCount: Int {
        let cal = Calendar.current
        let keys = Set((0..<7).map { Store.key(of: cal.date(byAdding: .day, value: -$0, to: Date()) ?? Date()) })
        return extras.data.focusDays.filter { keys.contains($0) }.count
    }
    private var clock: String {
        let s = Int(max(0, remaining.rounded(.up)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    var body: some View {
        SketchScreen(title: "טיימר ריכוז", subtitle: "25 דקות של ריכוז מלא") {
            VStack(spacing: 22) {
                ZStack {
                    Circle().stroke(T.charcoal, lineWidth: 40)
                    Circle().trim(from: 0, to: 1 - remaining / FocusView.total)
                        .stroke(T.orange, style: StrokeStyle(lineWidth: 40, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                    Text(clock).font(.system(size: 64, weight: .regular).monospacedDigit())
                        .foregroundStyle(T.charcoal)
                }
                .frame(width: 280, height: 280).padding(.top, 20)
                HStack(spacing: 12) {
                    ForEach(0..<4, id: \.self) { k in
                        Circle().fill(k < min(today, 4) ? T.charcoal : T.orange).frame(width: 18, height: 18)
                    }
                }
                Button(endDate == nil ? "התחל" : "עצור") {
                    if endDate == nil { endDate = Date().addingTimeInterval(remaining) }
                    else { endDate = nil; remaining = FocusView.total }
                }
                .font(.system(size: 22)).foregroundStyle(T.charcoal)
                .frame(width: 200, height: 64).background(T.orange).clipShape(Capsule())
                Text("היום: \(today) מפגשי ריכוז").foregroundStyle(T.charcoal)
                Text("סך הכל השבוע: \(weekCount) מפגשים").font(.callout).foregroundStyle(T.mut)
            }
            .frame(maxWidth: .infinity)
        }
        .onReceive(tick) { _ in
            guard let e = endDate else { return }
            remaining = e.timeIntervalSinceNow
            if remaining <= 0 {
                extras.data.focusDays.append(Store.todayKey)
                endDate = nil; remaining = FocusView.total
            }
        }
        .onDisappear { endDate = nil }
    }
}

// MARK: - 4: exam countdown

struct ExamsView: View {
    @EnvironmentObject var extras: ExtrasStore
    @State private var name = ""
    @State private var date = Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date()
    @State private var chapterTitle = ""
    private static let status = ["טרם", "בתהליך", "הושלם"]

    var body: some View {
        SketchScreen(title: "ספירה לאחור למבחן", subtitle: extras.data.exams.first.map { $0.name } ?? "הוסף מבחן") {
            if let ei = extras.data.exams.firstIndex(where: { daysLeft($0.date) >= 0 }) {
                let e = extras.data.exams[ei]
                let done = e.chapters.filter { $0.status == 2 }.count
                let frac = e.chapters.isEmpty ? 0 : Double(done) / Double(e.chapters.count)
                VStack(spacing: 8) {
                    Text("\(daysLeft(e.date))").font(.system(size: 120, weight: .light)).foregroundStyle(T.charcoal)
                    Text("ימים נותרו").font(.system(size: 20)).foregroundStyle(T.charcoal)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(T.charcoal)
                            Capsule().fill(T.orange).frame(width: g.size.width * frac)
                        }
                    }.frame(height: 16).padding(.vertical, 8)
                    Text(e.date.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Locale(identifier: "he_IL"))))
                        .foregroundStyle(T.charcoal)
                }
                .frame(maxWidth: .infinity)
                ForEach(Array(e.chapters.enumerated()), id: \.element.id) { i, c in
                    Button {
                        extras.data.exams[ei].chapters[i].status = (c.status + 1) % 3
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.title).font(.system(size: 17))
                            Text(Self.status[c.status]).font(.system(size: 13))
                        }
                        .foregroundStyle(blockFg(c.status == 1 ? 1 : 0))
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(blockBg(c.status == 1 ? 1 : 0))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }.buttonStyle(.plain)
                }
                HStack(spacing: 8) {
                    TextField("פרק חדש", text: $chapterTitle).textFieldStyle(.plain).fieldStyle()
                    Button("הוסף פרק") {
                        let t = chapterTitle.trimmingCharacters(in: .whitespaces)
                        guard !t.isEmpty else { return }
                        extras.data.exams[ei].chapters.append(Chapter(id: ExtrasStore.newId(), title: t, status: 0))
                        chapterTitle = ""
                    }.buttonStyle(.borderedProminent).tint(T.orange).foregroundStyle(T.charcoal)
                }
                Button("מחק מבחן", role: .destructive) { extras.data.exams.remove(at: ei) }.font(.caption)
            }
            Divider().overlay(T.line)
            TextField("שם המבחן (למשל מתמטיקה · יחידת לימוד 4)", text: $name).textFieldStyle(.plain).fieldStyle()
            DatePicker("מועד", selection: $date).tint(T.orange)
                .environment(\.locale, Locale(identifier: "he_IL"))
            Button("הוסף מבחן") {
                let n = name.trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty else { return }
                extras.data.exams.append(ExamItem(id: ExtrasStore.newId(), name: n, date: date))
                extras.data.exams.sort { $0.date < $1.date }; name = ""
            }.buttonStyle(.borderedProminent).tint(T.orange).foregroundStyle(T.charcoal)
        }
    }
}

// MARK: - 8: quick add

struct QuickAddView: View {
    @EnvironmentObject var store: Store
    @State private var text = ""
    @State private var when = 0        // 0 היום, 1 מחר, 2 השבוע
    private func dayKey() -> String {
        let cal = Calendar.current
        var d = Date()
        if when == 1 { d = cal.date(byAdding: .day, value: 1, to: d) ?? d }
        if when == 2 {   // upcoming Friday (today if already Friday)
            let wd = cal.component(.weekday, from: d)
            d = cal.date(byAdding: .day, value: (6 - wd + 7) % 7, to: d) ?? d
        }
        return Store.key(of: d)
    }
    var body: some View {
        SketchScreen(title: "הוספת משימה מהירה", subtitle: "משימה חדשה בשנייה") {
            HStack(spacing: 10) {
                TextField("", text: $text, prompt: Text("לכתוב סיכום שבועי…").foregroundColor(T.charcoal.opacity(0.7)))
                    .textFieldStyle(.plain).foregroundStyle(T.charcoal)
                    .padding(.horizontal, 16).frame(height: 60)
                    .background(T.orange).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button { add() } label: {
                    Image(systemName: "plus").font(.title2.bold()).foregroundStyle(.white)
                        .frame(width: 60, height: 60).background(T.charcoal).clipShape(Circle())
                }
            }
            HStack(spacing: 12) {
                ForEach(Array(["היום", "מחר", "השבוע"].enumerated()), id: \.offset) { i, l in
                    Button { when = i } label: {
                        Text(l).foregroundStyle(when == i ? .white : T.charcoal)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(when == i ? T.charcoal : T.orange)
                            .clipShape(Capsule())
                    }
                }
            }
            Text("משימות אחרונות").foregroundStyle(T.charcoal).padding(.top, 10)
            ForEach(Array(store.state.tasks.suffix(5).reversed().enumerated()), id: \.element.id) { i, t in
                Text(t.title).foregroundStyle(blockFg(i))
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .background(blockBg(i)).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
    private func add() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        store.state.tasks.append(TaskItem(id: ExtrasStore.newId(), title: t, area: "אחר",
                                          time: "", day: dayKey(), done: false))
        text = ""
    }
}

// MARK: - 12: ideas box

struct IdeasView: View {
    @EnvironmentObject var extras: ExtrasStore
    @State private var text = ""
    var body: some View {
        SketchScreen(title: "תיבת רעיונות", subtitle: "\(extras.data.ideas.filter { !$0.done }.count) פתוחים") {
            HStack(spacing: 8) {
                TextField("רעיון חדש", text: $text).textFieldStyle(.plain).fieldStyle()
                Button("הוסף") {
                    let t = text.trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty else { return }
                    extras.data.ideas.insert(IdeaItem(id: ExtrasStore.newId(), text: t, done: false), at: 0)
                    text = ""
                }.buttonStyle(.borderedProminent).tint(T.orange).foregroundStyle(T.charcoal)
            }
            ForEach(Array(extras.data.ideas.enumerated()), id: \.element.id) { i, idea in
                Button {
                    extras.data.ideas[i].done.toggle()
                } label: {
                    HStack {
                        Image(systemName: idea.done ? "checkmark.circle.fill" : "circle")
                        Text(idea.text).strikethrough(idea.done)
                        Spacer()
                    }
                    .foregroundStyle(blockFg(i)).opacity(idea.done ? 0.6 : 1)
                    .padding(16).background(blockBg(i))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .contextMenu { Button("מחק", role: .destructive) { extras.data.ideas.removeAll { $0.id == idea.id } } }
            }
        }
    }
}

// MARK: - Entry card for the More tab

struct ExtrasCard: View {
    @StateObject private var extras = ExtrasStore()
    @State private var sheet: Int?
    private let rows: [(String, String)] = [
        ("ציר זמן יומי", "clock"), ("הרגלים ורצפים", "flame"), ("טיימר ריכוז", "timer"),
        ("ספירה לאחור למבחן", "hourglass"), ("הוספת משימה מהירה", "plus.circle"), ("תיבת רעיונות", "lightbulb"),
        ("כושר קרבי", "figure.run"), ("סקירה שבועית", "checklist"), ("זמנים הלכתיים", "sun.max"),
        ("מצב רוח ואנרגיה", "face.smiling"), ("גיבוי ושחזור", "icloud")
    ]
    var body: some View {
        Card {
            SectionTitle(text: "כלים")
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                Button { sheet = i } label: {
                    HStack(spacing: 12) {
                        Image(systemName: r.1).foregroundStyle(T.charcoal)
                            .frame(width: 36, height: 36).background(T.orange)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text(r.0).font(.system(size: 16, weight: .bold)).foregroundStyle(T.ink)
                        Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .sheet(item: Binding(get: { sheet.map { SheetID(id: $0) } }, set: { sheet = $0?.id })) { s in
            Group {
                switch s.id {
                case 0: TimelineView()
                case 1: HabitsView()
                case 2: FocusView()
                case 3: ExamsView()
                case 4: QuickAddView()
                case 5: IdeasView()
                case 6: FitnessView()
                case 7: WeeklyReviewView()
                case 8: ZmanimView()
                case 9: MoodView()
                default: BackupView()
                }
            }.environmentObject(extras)
        }
    }
}
struct SheetID: Identifiable { let id: Int }
