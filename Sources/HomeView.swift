import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store
    @Binding var selectedTab: AppTab
    @State private var newTitle = ""
    @State private var newArea = Store.areas[0]
    @State private var newTime = ""
    @State private var editing: TaskItem?
    @FocusState private var addFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(store.greeting)
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(T.ink)
                    .padding(.horizontal, 20)
                    .padding(.top, 14)

                todayCard
                tilesStrip
                gibushMini
                socialMini
                CalendarCard()
            }
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg)
        .dismissKeyboardOnTap()
        .sheet(item: $editing) { t in EditTaskView(task: t) }
        .onChange(of: store.pendingAddFocus) { _, pending in
            if pending {
                addFocused = true
                store.pendingAddFocus = false
            }
        }
    }

    // MARK: Today

    private var todayCard: some View {
        Card {
            SectionTitle(text: "היום שלי")
            let today = store.tasks(for: Store.todayKey)
            if today.isEmpty {
                Text("אין כלום להיום. הוסף משימה למטה.")
                    .foregroundStyle(T.mut).font(.callout)
            }
            ForEach(today) { t in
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
                    Button { editing = t } label: {
                        HStack(spacing: 10) {
                            Text(t.title)
                                .strikethrough(t.done)
                                .foregroundStyle(t.done ? T.mut : T.ink)
                                .lineLimit(1)
                            Text(t.area)
                                .font(.caption2).foregroundStyle(T.blue)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Color(hex: 0xeef3fb))
                                .clipShape(Capsule())
                            Spacer()
                            Text(t.time).font(.caption).foregroundStyle(T.mut)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .opacity(t.done ? 0.55 : 1)
            }

            VStack(spacing: 8) {
                TextField("הוסף משימה או אירוע להיום", text: $newTitle)
                    .textFieldStyle(.plain).fieldStyle()
                    .focused($addFocused)
                HStack(spacing: 8) {
                    Picker("תחום", selection: $newArea) {
                        ForEach(Store.areas, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .fieldStyle()
                    TextField("שעה", text: $newTime)
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.center)
                        .frame(width: 84)
                        .fieldStyle()
                    Button("הוסף") {
                        let title = newTitle.trimmingCharacters(in: .whitespaces)
                        guard !title.isEmpty else { return }
                        store.addTask(title: title, area: newArea, time: newTime)
                        newTitle = ""; newTime = ""
                    }
                    .buttonStyle(.borderedProminent).tint(T.blue)
                    .font(.system(size: 16, weight: .bold))
                }
            }
        }
    }

    // MARK: Summary cards -> detail tabs

    private var tilesStrip: some View {
        Button { selectedTab = .tiles } label: {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(Store.groups.enumerated()), id: \.offset) { i, group in
                    let (name, areas) = group
                    VStack(spacing: 4) {
                        Text(name).font(.system(size: 14, weight: .bold)).foregroundStyle(T.ink)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Text("\(store.openCount(dayKey: Store.todayKey, areas: areas))")
                            .font(.system(size: 24, weight: .bold)).foregroundStyle(T.ink)
                        Text("פתוחות היום").font(.caption2).foregroundStyle(T.mut)
                    }
                    .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 96)
                    .padding(.horizontal, 8)
                    .background(T.tileColors[i % T.tileColors.count])
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }

    private var gibushMini: some View {
        Button { selectedTab = .fit } label: {
            Card {
                HStack {
                    SectionTitle(text: "הדרך לגיבוש")
                    Spacer()
                    Text("אימונים השבוע: \(store.state.gibush.week) מתוך \(store.state.gibush.goalWeek)")
                        .font(.callout).foregroundStyle(T.mut)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(T.line).frame(height: 10)
                        Capsule().fill(T.blue)
                            .frame(width: geo.size.width * min(1, Double(store.state.gibush.week) / Double(max(1, store.state.gibush.goalWeek))), height: 10)
                    }
                }
                .frame(height: 10)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var socialMini: some View {
        Button { selectedTab = .social } label: {
            Card {
                HStack {
                    SectionTitle(text: "סושיאל עלה הדס")
                    Spacer()
                    Text("מוכנים לאישור: \(store.state.social.ready) · בעריכה: \(store.state.social.edit)")
                        .font(.callout).foregroundStyle(T.mut)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct EditTaskView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let task: TaskItem
    @State private var title = ""
    @State private var area = ""
    @State private var time = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("עריכת משימה").font(.system(size: 20, weight: .heavy)).foregroundStyle(T.ink)
            TextField("שם המשימה", text: $title).textFieldStyle(.plain).fieldStyle()
            Picker("תחום", selection: $area) {
                ForEach(Store.areas, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu).labelsHidden()
            .frame(maxWidth: .infinity).fieldStyle()
            TextField("שעה", text: $time)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.center).fieldStyle()
            HStack(spacing: 10) {
                Button("שמור") {
                    if let i = store.state.tasks.firstIndex(where: { $0.id == task.id }) {
                        store.state.tasks[i].title = title
                        store.state.tasks[i].area = area
                        store.state.tasks[i].time = time
                    }
                    dismiss()
                }
                .buttonStyle(.borderedProminent).tint(T.blue)
                .font(.system(size: 16, weight: .bold))
                Spacer()
                Button("מחק משימה", role: .destructive) {
                    store.state.tasks.removeAll { $0.id == task.id }
                    dismiss()
                }
                .foregroundStyle(.red)
                .font(.system(size: 15, weight: .semibold))
            }
        }
        .padding(20)
        .presentationDetents([.medium])
        .onAppear {
            title = task.title; area = task.area; time = task.time
        }
    }
}
