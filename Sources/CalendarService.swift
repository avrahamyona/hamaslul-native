import Foundation
import EventKit
import Combine

// On-device read of today's calendar events and due reminders (free, no backend).
final class CalendarService: ObservableObject {
    @Published var events: [EKEvent] = []
    @Published var reminders: [EKReminder] = []
    @Published var calendarDenied = false
    @Published var remindersDenied = false

    private let store = EKEventStore()

    func refresh() {
        requestCalendar()
        requestReminders()
    }

    private func requestCalendar() {
        if #available(iOS 17.0, *) {
            store.requestReadOnlyAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async {
                    self?.calendarDenied = !granted
                    if granted { self?.loadEvents() }
                }
            }
        }
    }

    private func requestReminders() {
        if #available(iOS 17.0, *) {
            store.requestFullAccessToReminders { [weak self] granted, _ in
                DispatchQueue.main.async {
                    self?.remindersDenied = !granted
                    if granted { self?.loadReminders() }
                }
            }
        }
    }

    private func loadEvents() {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: pred).sorted { $0.startDate < $1.startDate }
    }

    private func loadReminders() {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        let pred = store.predicateForReminders(in: nil)
        store.fetchReminders(matching: pred) { [weak self] list in
            let today = (list ?? []).filter { r in
                !r.isCompleted && (r.dueDateComponents?.date.map { $0 >= start && $0 < end } ?? false)
            }
            DispatchQueue.main.async { self?.reminders = today }
        }
    }
}

extension DateComponents {
    var date: Date? { Calendar.current.date(from: self) }
}

struct CalendarCardViewModel {
    static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateFormat = "HH:mm"
        return f
    }()
}
