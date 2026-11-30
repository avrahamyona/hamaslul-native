import SwiftUI

// Stage 2: sketch 12 (תיבת רעיונות, checkable list) and sketch 4 (ספירה לאחור למבחן).
// Own small store in its own JSON file, so AppState / backup schema are untouched.
// (Stage 5 folds this into the backup export.)

struct IdeaItem: Codable, Identifiable, Equatable {
    var id: Int
    var text: String
    var done: Bool
}

struct ExamItem: Codable, Identifiable, Equatable {
    var id: Int
    var name: String
    var date: Date
}

struct ExtrasData: Codable, Equatable {
    var ideas: [IdeaItem] = []
    var exams: [ExamItem] = []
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
    func addIdea(_ t: String) {
        data.ideas.insert(IdeaItem(id: Int(Date().timeIntervalSince1970 * 1000), text: t, done: false), at: 0)
    }
    func addExam(_ n: String, _ d: Date) {
        data.exams.append(ExamItem(id: Int(Date().timeIntervalSince1970 * 1000), name: n, date: d))
        data.exams.sort { $0.date < $1.date }
    }
}

func daysLeft(_ d: Date) -> Int {
    let c = Calendar.current
    return c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: d)).day ?? 0
}

// Entry card for the "More" tab.
struct ExtrasCard: View {
    @StateObject private var extras = ExtrasStore()
    @State private var showIdeas = false
    @State private var showExams = false

    var body: some View {
        Card {
            SectionTitle(text: "כלים")
            Button { showIdeas = true } label: { row("תיבת רעיונות", "\(extras.data.ideas.filter { !$0.done }.count) פתוחים", "lightbulb") }
                .buttonStyle(.plain)
            Divider().overlay(T.line)
            Button { showExams = true } label: {
                let next = extras.data.exams.first { daysLeft($0.date) >= 0 }
                row("ספירה לאחור למבחן", next.map { "עוד \(daysLeft($0.date)) ימים" } ?? "אין מבחן", "hourglass")
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $showIdeas) { IdeasView().environmentObject(extras) }
        .sheet(isPresented: $showExams) { ExamsView().environmentObject(extras) }
    }

    private func row(_ title: String, _ sub: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(T.charcoal)
                .frame(width: 36, height: 36).background(T.orange)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(T.ink)
            Spacer()
            Text(sub).font(.caption).foregroundStyle(T.mut)
        }
        .contentShape(Rectangle())
    }
}

struct IdeasView: View {
    @EnvironmentObject var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("תיבת רעיונות").font(.system(size: 26, weight: .heavy)).foregroundStyle(T.ink)
                Spacer()
                Button("סגור") { dismiss() }.foregroundStyle(T.ink)
            }
            HStack(spacing: 8) {
                TextField("רעיון חדש", text: $text).textFieldStyle(.plain).fieldStyle()
                Button("הוסף") {
                    let t = text.trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty else { return }
                    extras.addIdea(t); text = ""
                }
                .buttonStyle(.borderedProminent).tint(T.orange).foregroundStyle(T.charcoal)
                .font(.system(size: 16, weight: .bold))
            }
            List {
                ForEach($extras.data.ideas) { $i in
                    Button { i.done.toggle() } label: {
                        HStack(spacing: 10) {
                            Image(systemName: i.done ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(i.done ? T.orange : T.line)
                            Text(i.text).strikethrough(i.done)
                                .foregroundStyle(i.done ? T.mut : T.ink)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.white)
                }
                .onDelete { extras.data.ideas.remove(atOffsets: $0) }
            }
            .listStyle(.plain)
            .overlay { if extras.data.ideas.isEmpty { Text("אין רעיונות עדיין").foregroundStyle(T.mut) } }
        }
        .padding(16)
        .background(T.bg)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct ExamsView: View {
    @EnvironmentObject var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var date = Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ספירה לאחור למבחן").font(.system(size: 26, weight: .heavy)).foregroundStyle(T.ink)
                Spacer()
                Button("סגור") { dismiss() }.foregroundStyle(T.ink)
            }
            if let next = extras.data.exams.first(where: { daysLeft($0.date) >= 0 }) {
                VStack(spacing: 2) {
                    Text("\(daysLeft(next.date))").font(.system(size: 64, weight: .heavy)).foregroundStyle(T.charcoal)
                    Text("ימים עד \(next.name)").font(.system(size: 16, weight: .bold)).foregroundStyle(T.charcoal)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 20)
                .background(T.orange)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            TextField("שם המבחן", text: $name).textFieldStyle(.plain).fieldStyle()
            HStack {
                DatePicker("תאריך", selection: $date, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "he_IL")).tint(T.orange)
                Button("הוסף") {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    guard !n.isEmpty else { return }
                    extras.addExam(n, date); name = ""
                }
                .buttonStyle(.borderedProminent).tint(T.orange).foregroundStyle(T.charcoal)
                .font(.system(size: 16, weight: .bold))
            }
            List {
                ForEach(extras.data.exams) { e in
                    HStack {
                        Text(e.name).foregroundStyle(T.ink)
                        Spacer()
                        Text(daysLeft(e.date) >= 0 ? "עוד \(daysLeft(e.date)) ימים" : "עבר")
                            .font(.caption).foregroundStyle(T.mut)
                    }
                    .listRowBackground(Color.white)
                }
                .onDelete { extras.data.exams.remove(atOffsets: $0) }
            }
            .listStyle(.plain)
        }
        .padding(16)
        .background(T.bg)
        .environment(\.layoutDirection, .rightToLeft)
    }
}
