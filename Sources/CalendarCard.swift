import SwiftUI
import EventKit

struct CalendarCard: View {
    @EnvironmentObject var store: Store
    @StateObject private var service = CalendarService()

    var body: some View {
        if store.state.showCalRem {
            Card {
                HStack {
                    SectionTitle(text: "מלוח השנה והתזכורות")
                    Spacer()
                    Button { service.refresh() } label: {
                        Image(systemName: "arrow.clockwise").foregroundStyle(T.blue)
                    }
                    .buttonStyle(.plain)
                }
                if service.calendarDenied && service.remindersDenied {
                    Text("כדי לראות כאן אירועים ותזכורות, אשר גישה בלחיצה:")
                        .font(.callout).foregroundStyle(T.mut)
                    Button("אשר גישה ללוח שנה ולתזכורות") { service.refresh() }
                        .buttonStyle(.borderedProminent).tint(T.blue)
                        .font(.system(size: 16, weight: .bold))
                } else {
                    if service.events.isEmpty && service.reminders.isEmpty {
                        Text("אין אירועים או תזכורות להיום.")
                            .font(.callout).foregroundStyle(T.mut)
                    }
                    ForEach(service.events, id: \.eventIdentifier) { ev in
                        HStack(spacing: 10) {
                            Image(systemName: "calendar").foregroundStyle(T.blue)
                            Text(ev.title ?? "").foregroundStyle(T.ink).lineLimit(1)
                            Spacer()
                            Text(ev.isAllDay ? "כל היום" : CalendarCardViewModel.timeFmt.string(from: ev.startDate))
                                .font(.caption).foregroundStyle(T.mut)
                        }
                    }
                    ForEach(service.reminders, id: \.calendarItemIdentifier) { r in
                        HStack(spacing: 10) {
                            Image(systemName: "bell").foregroundStyle(T.amber)
                            Text(r.title ?? "").foregroundStyle(T.ink).lineLimit(1)
                            Spacer()
                        }
                    }
                }
            }
            .onAppear { service.refresh() }
        }
    }
}
