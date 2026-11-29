import Foundation
import SwiftUI

// Shared between the app and the widget extension.

public enum AppGroup {
    public static let configured = "group.app.hamaslul.sheli"

    // AltStore/SideStore rewrite App Group identifiers to team-unique names at
    // install time and publish them in ALTAppGroups in each bundle's Info.plist.
    // Resolve the provisioned name at runtime; fall back to the configured one.
    public static var suiteName: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let alt = (info["ALTAppGroups"] as? [String])?
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("group.") } ?? []
        if let provisioned = alt.first(where: {
            $0 == configured || $0.hasPrefix(configured + ".")
        }) {
            return provisioned
        }
        if alt.count == 1, let only = alt.first { return only }
        return configured
    }

    public static var defaults: UserDefaults? {
        UserDefaults(suiteName: suiteName)
    }
}

public struct SnapTask: Codable, Equatable {
    public var title: String
    public var area: String
    public var time: String
    public var done: Bool
}

public struct WidgetSnapshot: Codable, Equatable {
    public var updated: Date
    public var greeting: String
    public var todayOpen: Int
    public var todayTasks: [SnapTask]
    public var gibushWeek: Int
    public var gibushGoalWeek: Int
    public var socialReady: Int
    public var socialEdit: Int
    public var candle: String
    public var havdalah: String
    public var shabbatActive: Bool
    public var weekCounts: [Int] // 7 entries, starting today

    public static let sample = WidgetSnapshot(
        updated: Date(), greeting: "בוקר טוב, אברהם", todayOpen: 3,
        todayTasks: [
            SnapTask(title: "אימון ריצה 3 ק״מ", area: "כושר", time: "17:00", done: false),
            SnapTask(title: "חזרה לשיעור 4", area: "לימודים", time: "", done: false),
            SnapTask(title: "עריכת קטע קצר", area: "עלה הדס", time: "", done: true)
        ],
        gibushWeek: 2, gibushGoalWeek: 3, socialReady: 4, socialEdit: 2,
        candle: "16:16", havdalah: "17:20", shabbatActive: false,
        weekCounts: [3, 1, 0, 2, 4, 0, 0])
}

public enum WidgetSnapshotStore {
    public static let key = "hamaslul.widget.snapshot"

    public static func load() -> WidgetSnapshot? {
        guard let data = AppGroup.defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    public static func save(_ snap: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snap) else { return }
        AppGroup.defaults?.set(data, forKey: key)
    }
}

extension Color {
    public init(hexValue: UInt32) {
        self.init(red: Double((hexValue >> 16) & 0xff) / 255,
                  green: Double((hexValue >> 8) & 0xff) / 255,
                  blue: Double(hexValue & 0xff) / 255)
    }
}
