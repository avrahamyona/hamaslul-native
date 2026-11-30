import SwiftUI

struct LyricLine: Identifiable { let id: Int; let time: Double?; let text: String }

enum AviLyrics {
    // "Song (Official Video) - Artist" -> "Song"
    static func cleanTitle(_ s: String) -> String {
        var t = s
        for pat in ["\\(.*?\\)", "\\[.*?\\]", "(?i)official.*$", "(?i)lyrics?.*$", "(?i)clip.*$", "קליפ.*$"] {
            t = t.replacingOccurrences(of: pat, with: "", options: .regularExpression)
        }
        if let r = t.range(of: " - ") { // keep the part that is not the artist when "Artist - Title"
            let a = String(t[..<r.lowerBound]), b = String(t[r.upperBound...])
            t = b.isEmpty ? a : b
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseLRC(_ s: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for (i, raw) in s.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
            let line = String(raw)
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let stamp = line[line.index(after: line.startIndex)..<close]
            let parts = stamp.split(separator: ":")
            guard parts.count == 2, let m = Double(parts[0]), let sec = Double(parts[1]) else { continue }
            let text = String(line[line.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            out.append(LyricLine(id: i, time: m * 60 + sec, text: text))
        }
        return out
    }

    static func fetch(for t: AviTrack) async -> (lines: [LyricLine], synced: Bool)? {
        let title = cleanTitle(t.title)
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: t.artist)]
        var arr = await lrclib(comps.url!)
        if arr.isEmpty {   // fall back to a free-text query
            comps.queryItems = [URLQueryItem(name: "q", value: title + " " + t.artist)]
            arr = await lrclib(comps.url!)
        }
        // prefer a result whose duration is close to the track's
        let best = arr.sorted {
            abs(($0["duration"] as? Double ?? 0) - Double(t.dur)) < abs(($1["duration"] as? Double ?? 0) - Double(t.dur))
        }
        for r in best {
            if let s = r["syncedLyrics"] as? String, !s.isEmpty {
                let l = parseLRC(s); if !l.isEmpty { return (l, true) }
            }
        }
        for r in best {
            if let p = r["plainLyrics"] as? String, !p.isEmpty {
                return (p.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                    .map { LyricLine(id: $0.offset, time: nil, text: String($0.element)) }, false)
            }
        }
        return nil
    }
    private static func lrclib(_ u: URL) async -> [[String: Any]] {
        var req = URLRequest(url: u); req.timeoutInterval = 10
        guard let (d, _) = try? await URLSession.shared.data(for: req),
              let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
        return a
    }
}

struct LyricsView: View {
    @EnvironmentObject var m: AviModel
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [LyricLine] = []
    @State private var synced = false
    @State private var state = 0   // 0 loading, 1 ready, 2 none

    private var activeId: Int? {
        guard synced else { return nil }
        return lines.last(where: { ($0.time ?? .infinity) <= m.position + 0.3 })?.id
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text(m.current?.title ?? "").font(.headline).lineLimit(1)
                    Text(m.current?.artist ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("סגור") { dismiss() }.tint(aviRed)
            }.padding(16)
            Divider()
            if state == 0 { Spacer(); ProgressView(); Spacer() }
            else if state == 2 { Spacer(); Text("אין מילים זמינות לשיר הזה").foregroundStyle(.secondary); Spacer() }
            else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(lines) { l in
                                Text(l.text.isEmpty ? " " : l.text)
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundStyle(synced ? (l.id == activeId ? Color.primary : Color.secondary.opacity(0.55)) : Color.primary)
                                    .onTapGesture { if let t = l.time { m.seek(t) } }
                                    .id(l.id)
                            }
                        }.padding(24).padding(.bottom, 120)
                    }
                    .onChange(of: activeId) { _, id in
                        if let id { withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(id, anchor: .center) } }
                    }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .task(id: m.current?.id) {
            state = 0
            guard let t = m.current else { state = 2; return }
            if let r = await AviLyrics.fetch(for: t) { lines = r.lines; synced = r.synced; state = 1 } else { state = 2 }
        }
    }
}
