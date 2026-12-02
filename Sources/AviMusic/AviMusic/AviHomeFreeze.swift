import SwiftUI

// G76 (user 17:29, via main): "ההמלצות כל הזמן מוחלפות בזמן אמת" - home recommendations may refresh ONLY at
// 06:00, 15:00 and 18:00 (Asia/Jerusalem) and stay frozen between those points. The snapshot below is captured
// at each boundary, persisted in UserDefaults, and every recommendation row reads from it instead of the live
// stats/taste stores. History displays ("הושמעו לאחרונה", album visits) and his own stars stay live - they are
// his actions, not recommendations. Uncompiled; the builder's CI is the first compile.

// The three daily slots, pure date math (no actor).
enum AviHomeSlot {
    private static var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!; return c }

    /// Slot identity, e.g. "2026-12-02-18": the start of the current slot in Asia/Jerusalem.
    static var current: String {
        let c = cal, now = Date()
        let dayStart = c.startOfDay(for: now)
        let hour = c.component(.hour, from: now)
        let slotDay = hour < 6 ? c.date(byAdding: .day, value: -1, to: dayStart)! : dayStart
        let slotHour = hour < 6 ? 18 : (hour < 15 ? 6 : (hour < 18 ? 15 : 18))
        let f = DateFormatter(); f.calendar = c; f.timeZone = c.timeZone; f.dateFormat = "yyyy-MM-dd-HH"
        return f.string(from: c.date(byAdding: .hour, value: slotHour, to: slotDay)!)
    }

    /// The slot's anchor hour (6, 15 or 18) - the mood row's leading tile follows this, not the live clock (G76 q2).
    static var anchorHour: Int {
        let hour = cal.component(.hour, from: Date())
        return hour < 6 ? 18 : (hour < 15 ? 6 : (hour < 18 ? 15 : 18))
    }

    /// Monotonically increasing number per slot - the shuffle seed (AviDaily.day), so every seeded pick is
    /// stable inside a slot and rotates exactly at the boundaries.
    static var ordinal: Int {
        let c = cal, now = Date()
        let days = c.ordinality(of: .day, in: .era, for: now) ?? 0
        let hour = c.component(.hour, from: now)
        if hour < 6 { return (days - 1) * 3 + 2 }
        return days * 3 + (hour < 15 ? 0 : (hour < 18 ? 1 : 2))
    }
}

struct AviFrozenSong: Codable {
    var id: String
    var title: String
    var artist: String
    var seconds: Double
    var plays: Int
}

struct AviHomeSnapshot: Codable {
    var slot = ""
    var topArtists: [String] = []            // AviTaste ordering at capture time
    var artistTotals: [String: Double] = [:] // stats seconds per artist (summary card)
    var songs: [AviFrozenSong] = []          // aggregated stats across all months, sorted by plays then seconds (Replay + summary)
    var mostPlayed: [AviTrack] = []          // history-count leaders for the "המושמעים ביותר שלך" card
    var recRows: [AviRecRow] = []            // G80+G81: style-similar recommended rows, one per seed artist, built async per slot (old saved blobs simply fail decode and re-capture)
    var popular: [AviTrack] = []             // G86: "פופולרי" - YouTube IL trends, fetched once per slot
}

struct AviRecRow: Codable {
    var artist: String        // the seed artist - the row title is "מעריצי <artist> אוהבים" (G81)
    var tracks: [AviTrack]    // related songs by OTHER artists (X's own songs are filtered out, Apple's "fans of X like")
}

@MainActor final class AviHomeFreezeStore: ObservableObject {
    static let shared = AviHomeFreezeStore()
    @Published private(set) var snap = AviHomeSnapshot()
    private let key = "avi_homefreeze_v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode(AviHomeSnapshot.self, from: d) { snap = s }
    }

    /// Called when the home appears and when the app becomes active. Re-captures only on a slot boundary.
    func refreshIfNeeded(liked: [AviTrack], history: [AviTrack]) {
        let slot = AviHomeSlot.current
        guard snap.slot != slot else { return }
        var totals: [String: Double] = [:]
        for (_, months) in AviStats.shared.artists { for (a, s) in months { totals[a, default: 0] += s } }
        var agg: [String: AviFrozenSong] = [:]
        for months in AviStats.shared.songs.values { for (id, s) in months {
            var x = agg[id] ?? AviFrozenSong(id: id, title: s.title, artist: s.artist, seconds: 0, plays: 0)
            x.seconds += s.seconds; x.plays += s.plays; agg[id] = x } }
        var counts: [String: (AviTrack, Int)] = [:]
        for t in history { counts[t.id] = (t, (counts[t.id]?.1 ?? 0) + 1) }
        snap = AviHomeSnapshot(
            slot: slot,
            topArtists: AviTaste.topArtists(liked: liked),
            artistTotals: totals,
            songs: agg.values.sorted { $0.plays != $1.plays ? $0.plays > $1.plays : $0.seconds > $1.seconds },
            mostPlayed: counts.values.sorted { $0.1 > $1.1 }.prefix(30).map { $0.0 },
            recRows: [])
        save()
        // G80: the recommended-song rows are network-built; fill them asynchronously for the new slot.
        let seeds = Array(snap.songs.prefix(12))
        let exclude = Set(history.map { $0.id })
        Task {
            async let rec = Self.buildRecommended(seeds: seeds, excluding: exclude)
            async let pop = AviAPI.trending()          // G86: one trends fetch per slot
            let (rows, popular) = await (rec, pop)
            guard snap.slot == slot else { return }
            if snap.recRows.isEmpty, !rows.isEmpty { snap.recRows = rows }
            if snap.popular.isEmpty, !popular.isEmpty { snap.popular = popular }
            save()
        }
    }

    private func save() { if let d = try? JSONEncoder().encode(snap) { UserDefaults.standard.set(d, forKey: key) } }

    /// G80 (user 17:34, via main): songs in the STYLE of what he listens to - related tracks of a slot-seeded,
    /// varying pair of his frozen top artists, excluding anything already in his history and the seed artist's own
    /// songs (G81: the row is "מעריצי X אוהבים", Apple's fans-also-like). Built once per slot, two rows of up to 10.
    static func buildRecommended(seeds: [AviFrozenSong], excluding: Set<String>) async -> [AviRecRow] {
        var rows: [AviRecRow] = []
        var usedArtists = Set<String>()
        for s in AviDaily.shuffled(seeds, salt: 21) {
            let key = AviAPI.norm(s.artist)
            guard !key.isEmpty, usedArtists.insert(key).inserted else { continue }
            var seen = excluding
            var tracks: [AviTrack] = []
            for t in await AviAPI.related(to: AviTrack(id: s.id, title: s.title, artist: s.artist)) {
                let ta = AviAPI.norm(t.artist)
                if !ta.isEmpty && (ta.contains(key) || key.contains(ta)) { continue }   // not X himself
                guard seen.insert(t.id).inserted else { continue }
                tracks.append(t)
                if tracks.count >= 10 { break }
            }
            if tracks.count >= 6 { rows.append(AviRecRow(artist: s.artist, tracks: tracks)) }
            if rows.count == 2 { break }
        }
        return rows
    }

    /// Frozen top artists; falls back to the live taste ordering until the first snapshot exists.
    func artists(liked: [AviTrack]) -> [String] { snap.topArtists.isEmpty ? AviTaste.topArtists(liked: liked) : snap.topArtists }

    /// Frozen Replay/summary songs; empty until the first snapshot.
    var frozenSongs: [AviFrozenSong] { snap.songs }
}
