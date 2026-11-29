import WidgetKit
import SwiftUI

// MARK: - Shared design tokens (mirror the app)

private enum W {
    static let bg    = Color(hexValue: 0xf5f7fb)
    static let ink   = Color(hexValue: 0x12304f)
    static let mut   = Color(hexValue: 0x5b6b7c)
    static let line  = Color(hexValue: 0xe6ebf2)
    static let blue  = Color(hexValue: 0x2f7be0)
    static let shab  = Color(hexValue: 0xf28c1b)
    static let tagBg = Color(hexValue: 0xeef3fb)
    static let shabBg = Color(hexValue: 0xfff4e6)
    static let shabInk = Color(hexValue: 0x8a4b00)
}

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snap: .sample)
    }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: Date(), snap: WidgetSnapshotStore.load() ?? .sample))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let entry = SnapshotEntry(date: now, snap: WidgetSnapshotStore.load())
        let next = Calendar.current.date(byAdding: .hour, value: 1, to: now) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

// Shabbat widget: entries at now, next candle/havdalah transition, then hourly.
struct ShabbatProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snap: .sample)
    }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: Date(), snap: WidgetSnapshotStore.load() ?? .sample))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let snap = WidgetSnapshotStore.load()
        var dates = [now]
        if let s = snap {
            // Add today's candle / havdalah clock times as refresh points.
            for t in [s.candle, s.havdalah] {
                let p = t.split(separator: ":").compactMap { Int($0) }
                if p.count == 2,
                   let d = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: now),
                   d > now {
                    dates.append(d)
                }
            }
        }
        dates.append(now.addingTimeInterval(3600))
        let entries = dates.sorted().map { SnapshotEntry(date: $0, snap: snap) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - 1. Today tasks (medium)

struct TodayTasksView: View {
    let entry: SnapshotEntry
    var body: some View {
        let snap = entry.snap ?? .sample
        VStack(alignment: .trailing, spacing: 8) {
            HStack {
                Text("היום שלי").font(.system(size: 16, weight: .heavy)).foregroundStyle(W.ink)
                Spacer()
                Text("\(snap.todayOpen) פתוחות").font(.caption).foregroundStyle(W.mut)
            }
            ForEach(Array(snap.todayTasks.prefix(3).enumerated()), id: \.offset) { _, t in
                HStack(spacing: 8) {
                    Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(t.done ? W.blue : Color(hexValue: 0xb9c6d6))
                    Text(t.title).font(.system(size: 13, weight: .medium)).foregroundStyle(W.ink)
                        .lineLimit(1).strikethrough(t.done)
                    Spacer()
                    Text(t.time).font(.caption2).foregroundStyle(W.mut)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(W.bg, for: .widget)
    }
}

struct TodayTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayTasksWidget", provider: SnapshotProvider()) { entry in
            TodayTasksView(entry: entry)
        }
        .configurationDisplayName("היום שלי")
        .description("המשימות שלך להיום")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 2. Gibush ring (small)

struct GibushWidgetView: View {
    let entry: SnapshotEntry
    var body: some View {
        let snap = entry.snap ?? .sample
        let goal = max(1, snap.gibushGoalWeek)
        VStack(spacing: 6) {
            Text("הדרך לגיבוש").font(.system(size: 13, weight: .bold)).foregroundStyle(W.ink)
            ZStack {
                Circle().stroke(W.line, lineWidth: 9)
                Circle()
                    .trim(from: 0, to: min(1, Double(snap.gibushWeek) / Double(goal)))
                    .stroke(W.blue, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(snap.gibushWeek)/\(goal)").font(.system(size: 20, weight: .bold)).foregroundStyle(W.ink)
            }
            .frame(width: 86, height: 86)
            Text("אימונים השבוע").font(.caption2).foregroundStyle(W.mut)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(W.bg, for: .widget)
    }
}

struct GibushWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GibushWidget", provider: SnapshotProvider()) { entry in
            GibushWidgetView(entry: entry)
        }
        .configurationDisplayName("הדרך לגיבוש")
        .description("אימוני השבוע")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - 3. Social counters (small)

struct SocialWidgetView: View {
    let entry: SnapshotEntry
    var body: some View {
        let snap = entry.snap ?? .sample
        VStack(alignment: .trailing, spacing: 10) {
            Text("סושיאל עלה הדס").font(.system(size: 13, weight: .bold)).foregroundStyle(W.ink)
            HStack {
                Text("\(snap.socialReady)").font(.system(size: 26, weight: .bold)).foregroundStyle(W.blue)
                Spacer()
                Text("מוכנים לאישור").font(.caption).foregroundStyle(W.ink)
            }
            HStack {
                Text("\(snap.socialEdit)").font(.system(size: 26, weight: .bold)).foregroundStyle(W.blue)
                Spacer()
                Text("בעריכה").font(.caption).foregroundStyle(W.ink)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(W.bg, for: .widget)
    }
}

struct SocialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SocialWidget", provider: SnapshotProvider()) { entry in
            SocialWidgetView(entry: entry)
        }
        .configurationDisplayName("עלה הדס")
        .description("מוני התוכן")
        .supportedFamilies([.systemSmall])
    }
}
