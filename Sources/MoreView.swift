import SwiftUI
import UniformTypeIdentifiers

struct JSONDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        .init(regularFileWithContents: data)
    }
}

struct MoreView: View {
    @EnvironmentObject var store: Store
    @State private var exporting = false
    @State private var importing = false
    @State private var importNote = ""
    @State private var pickedDay: DayPick?

    private var weekDays: [Date] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ExtrasCard()
                Card {
                    SectionTitle(text: "השבוע")
                    ForEach(weekDays, id: \.self) { d in
                        let isSat = Calendar.current.component(.weekday, from: d) == 7
                        let open = store.tasks(for: Store.key(of: d)).filter { !$0.done }.count
                        Button { pickedDay = DayPick(date: d) } label: {
                            HStack {
                                Text(Store.hebrewDay.string(from: d))
                                Spacer()
                                Text(isSat ? "שבת" : "\(open) פתוחות")
                                    .font(.caption2)
                                    .foregroundStyle(isSat ? T.shab : T.blue)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color(hex: 0xeef3fb))
                                    .clipShape(Capsule())
                            }
                            .font(isSat ? .callout.weight(.bold) : .callout)
                            .foregroundStyle(isSat ? T.shab : T.ink)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Card {
                    SectionTitle(text: "מצב שבת")
                    Toggle("הפסקת התראות אוטומטית בשבת", isOn: bind(store, \.auto))
                        .tint(T.blue).foregroundStyle(T.ink)
                    HStack {
                        Text("כניסת שבת (שישי)").foregroundStyle(T.ink)
                        Spacer()
                        TextField("16:16", text: bind(store, \.candle))
                            .multilineTextAlignment(.center)
                            .keyboardType(.numbersAndPunctuation)
                            .frame(width: 84).fieldStyle()
                    }
                    HStack {
                        Text("צאת שבת (שבת)").foregroundStyle(T.ink)
                        Spacer()
                        TextField("17:20", text: bind(store, \.havdalah))
                            .multilineTextAlignment(.center)
                            .keyboardType(.numbersAndPunctuation)
                            .frame(width: 84).fieldStyle()
                    }
                    Text("הזמנים נקבעים ידנית בגרסה הראשונה. אפשר לעדכן אותם כל שבוע לפי לוח הזמנים.")
                        .font(.caption).foregroundStyle(T.mut)
                    Button(store.state.manual ? "כבה מצב שבת ידני" : "הפעל מצב שבת עכשיו (ידני)") {
                        store.state.manual.toggle()
                    }
                    .buttonStyle(.borderedProminent).tint(Color(hex: 0xeaf1fb))
                    .foregroundStyle(T.blue)
                    .font(.system(size: 16, weight: .bold))
                    Text(store.shabbatNow() ? "מצב שבת פעיל: אין התראות." : "מצב שבת כבוי: התראות פעילות.")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x8a4b00))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(hex: 0xfff4e6))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Card {
                    SectionTitle(text: "שילובים")
                    Toggle("הצג לוח שנה ותזכורות במסך הבית", isOn: bind(store, \.showCalRem))
                        .tint(T.blue).foregroundStyle(T.ink)
                }

                Card {
                    SectionTitle(text: "גיבוי")
                    HStack(spacing: 8) {
                        Button("ייצוא נתונים לקובץ") { exporting = true }
                            .buttonStyle(.borderedProminent).tint(Color(hex: 0xeaf1fb))
                            .foregroundStyle(T.blue)
                            .font(.system(size: 16, weight: .bold))
                        Button("שחזור מקובץ") { importing = true }
                            .buttonStyle(.borderedProminent).tint(Color(hex: 0xeaf1fb))
                            .foregroundStyle(T.blue)
                            .font(.system(size: 16, weight: .bold))
                    }
                    if !importNote.isEmpty {
                        Text(importNote).font(.caption).foregroundStyle(T.mut)
                    }
                }
            }
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg)
        .dismissKeyboardOnTap()
        .sheet(item: $pickedDay) { pick in DayTasksView(day: pick.date) }
        .fileExporter(isPresented: $exporting,
                      document: JSONDoc(data: store.exportData()),
                      contentType: .json,
                      defaultFilename: "hamaslul-backup") { _ in }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), store.importData(data) {
                importNote = "הנתונים שוחזרו בהצלחה."
            } else {
                importNote = "לא הצלחתי לקרוא את הקובץ."
            }
        }
    }
}

struct DayPick: Identifiable {
    let date: Date
    var id: TimeInterval { date.timeIntervalSince1970 }
}

struct DayTasksView: View {
    @EnvironmentObject var store: Store
    let day: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Store.hebrewDay.string(from: day))
                .font(.system(size: 20, weight: .heavy)).foregroundStyle(T.ink)
            let tasks = store.tasks(for: Store.key(of: day))
            if tasks.isEmpty {
                Text("אין משימות ליום זה.").foregroundStyle(T.mut).font(.callout)
            }
            ForEach(tasks) { t in
                HStack(spacing: 10) {
                    Button {
                        if let i = store.state.tasks.firstIndex(where: { $0.id == t.id }) {
                            store.state.tasks[i].done.toggle()
                        }
                    } label: {
                        Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(t.done ? T.blue : Color(hex: 0xb9c6d6))
                    }
                    .buttonStyle(.plain)
                    Text(t.title)
                        .strikethrough(t.done)
                        .foregroundStyle(t.done ? T.mut : T.ink)
                    Spacer()
                    Text(t.time).font(.caption).foregroundStyle(T.mut)
                }
            }
            Spacer()
        }
        .padding(20)
        .presentationDetents([.medium])
    }
}
