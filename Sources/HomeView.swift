import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var newTitle = ""
    @State private var newArea = Store.areas[0]
    @State private var newTime = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(store.greeting)
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(T.ink)
                    .padding(.horizontal, 20)
                    .padding(.top, 14)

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
                            Text(t.title)
                                .strikethrough(t.done)
                                .foregroundStyle(t.done ? T.mut : T.ink)
                            Text(t.area)
                                .font(.caption2).foregroundStyle(T.blue)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Color(hex: 0xeef3fb))
                                .clipShape(Capsule())
                            Spacer()
                            Text(t.time).font(.caption).foregroundStyle(T.mut)
                        }
                        .opacity(t.done ? 0.55 : 1)
                    }

                    VStack(spacing: 8) {
                        TextField("הוסף משימה או אירוע להיום", text: $newTitle)
                            .textFieldStyle(.plain).fieldStyle()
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
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .background(T.bg)
    }
}

extension View {
    func fieldStyle() -> some View {
        self.padding(11)
            .background(T.field)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(T.line))
    }
}
