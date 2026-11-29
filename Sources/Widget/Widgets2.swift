import WidgetKit
import SwiftUI

private enum W {
    static let bg    = Color(hexValue: 0xf5f7fb)
    static let ink   = Color(hexValue: 0x12304f)
    static let mut   = Color(hexValue: 0x5b6b7c)
    static let line  = Color(hexValue: 0xe6ebf2)
    static let blue  = Color(hexValue: 0x2f7be0)
    static let shab  = Color(hexValue: 0xf28c1b)
    static let shabBg = Color(hexValue: 0xfff4e6)
    static let shabInk = Color(hexValue: 0x8a4b00)
}

// MARK: - 4. Shabbat status (small)

struct ShabbatWidgetView: View {
    let entry: SnapshotEntry

    private func mins(_ t: String) -> Int {
        let p = t.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : 0
    }
    private var active: Bool {
        guard let s = entry.snap else { return false }
        let d = entry.date
        let wd = Calendar.current.component(.weekday, from: d)
        let m = Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d)
        return (wd == 6 && m >= mins(s.candle)) || (wd == 7 && m < mins(s.havdalah))
    }

    var body: some View {
        let snap = entry.snap ?? .sample
        VStack(alignment: .trailing, spacing: 6) {
            HStack {
                Text("מצב שבת").font(.system(size: 13, weight: .bold)).foregroundStyle(W.ink)
                Spacer()
                Circle().fill(W.shab).frame(width: 10, height: 10)
            }
            Text("כניסת שבת (שישי)").font(.caption2).foregroundStyle(W.mut)
            Text(snap.candle).font(.system(size: 30, weight: .heavy)).foregroundStyle(W.ink)
            Text(active ? "מצב שבת פעיל" : "מצב שבת כבוי")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(active ? W.shabInk : W.mut)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(active ? W.shabBg : W.line)
                .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(W.bg, for: .widget)
    }
}

struct ShabbatWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShabbatWidget", provider: ShabbatProvider()) { entry in
            ShabbatWidgetView(entry: entry)
        }
        .configurationDisplayName("מצב שבת")
        .description("כניסת וצאת שבת")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - 5. Quick add (small, deep link)

struct QuickAddWidgetView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("+").font(.system(size: 54, weight: .bold)).foregroundStyle(.white)
            Text("הוסף משימה").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(W.blue, for: .widget)
        .widgetURL(URL(string: "hamaslul://add"))
    }
}

struct QuickAddWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickAddWidget", provider: SnapshotProvider()) { _ in
            QuickAddWidgetView()
        }
        .configurationDisplayName("הוסף משימה")
        .description("משימה חדשה בלחיצה")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - 6. Week strip (medium)

struct WeekWidgetView: View {
    let entry: SnapshotEntry
    private let letters = ["א", "ב", "ג", "ד", "ה", "ו", "ש"]

    var body: some View {
        let snap = entry.snap ?? .sample
        VStack(alignment: .trailing, spacing: 8) {
            Text("השבוע").font(.system(size: 16, weight: .heavy)).foregroundStyle(W.ink)
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let weekday = (Calendar.current.component(.weekday, from: entry.date) + i - 1) % 7
                    let isSat = weekday == 6
                    VStack(spacing: 4) {
                        Text(letters[weekday])
                            .font(.system(size: 15, weight: i == 0 ? .heavy : .medium))
                            .foregroundStyle(isSat ? W.shab : (i == 0 ? .white : W.ink))
                            .frame(width: 30, height: 30)
                            .background(i == 0 ? W.blue : .clear)
                            .clipShape(Circle())
                        Text(isSat ? "שבת" : "\(i < snap.weekCounts.count ? snap.weekCounts[i] : 0)")
                            .font(.caption2).foregroundStyle(isSat ? W.shab : W.mut)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(W.bg, for: .widget)
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeekWidget", provider: SnapshotProvider()) { entry in
            WeekWidgetView(entry: entry)
        }
        .configurationDisplayName("השבוע")
        .description("מפת המשימות השבועית")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 7. Day summary (medium)

struct DaySummaryWidgetView: View {
    let entry: SnapshotEntry
    var body: some View {
        let snap = entry.snap ?? .sample
        let goal = max(1, snap.gibushGoalWeek)
        VStack(alignment: .trailing, spacing: 8) {
            Text(snap.greeting).font(.system(size: 15, weight: .heavy)).foregroundStyle(W.ink)
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack {
                Text("\(snap.todayOpen)").font(.system(size: 34, weight: .heavy)).foregroundStyle(W.blue)
                Spacer()
                Text("משימות פתוחות היום").font(.caption).foregroundStyle(W.mut)
            }
            HStack(spacing: 8) {
                Text("הדרך לגיבוש").font(.caption2).foregroundStyle(W.mut)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(W.line).frame(height: 7)
                        Capsule().fill(W.blue)
                            .frame(width: geo.size.width * min(1, Double(snap.gibushWeek) / Double(goal)), height: 7)
                    }
                }
                .frame(height: 7)
                Text("\(snap.gibushWeek)/\(goal)").font(.caption2).foregroundStyle(W.mut)
            }
            HStack(spacing: 8) {
                Text("\(snap.socialReady) מוכנים")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(W.ink)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color(hexValue: 0xe1f3e6)).clipShape(Capsule())
                Text("\(snap.socialEdit) בעריכה")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(W.ink)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color(hexValue: 0xfff0dc)).clipShape(Capsule())
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(W.bg, for: .widget)
    }
}

struct DaySummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DaySummaryWidget", provider: SnapshotProvider()) { entry in
            DaySummaryWidgetView(entry: entry)
        }
        .configurationDisplayName("מבט על היום")
        .description("סיכום היום שלך")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Bundle

@main
struct HamaslulWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayTasksWidget()
        GibushWidget()
        SocialWidget()
        ShabbatWidget()
        QuickAddWidget()
        WeekWidget()
        DaySummaryWidget()
    }
}
