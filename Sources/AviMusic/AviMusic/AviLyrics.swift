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

    // app.js normTxt: lowercase, strip Hebrew niqqud, punctuation -> spaces, collapse.
    static func normTxt(_ s: String) -> String {
        var t = s.lowercased()
        t = t.replacingOccurrences(of: "[\\u0591-\\u05C7]", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"["'“”״׳.,!?:;()\[\]\-]"#, with: " ", options: .regularExpression)
        return t.components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
    }
    // app.js lyricQueryTitle: NFKC, unify quotes, drop trailing "- Topic"/"(Official ...)" tags.
    static func lyricQueryTitle(_ s: String) -> String {
        var t = s.precomposedStringWithCompatibilityMapping
        for p in ["[\\u05F3\\u2018\\u2019\\u0060\\u00B4]"] { t = t.replacingOccurrences(of: p, with: "'", options: .regularExpression) }
        t = t.replacingOccurrences(of: "[\\u05F4\\u201C\\u201D]", with: "\"", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s*[-–—]\s*(?:topic|הערוץ הרשמי|official(?: music)? (?:video|audio))\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"\s*\((?:official(?: music)? (?:video|audio)|audio only|lyrics?)\)\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    // app.js lyricKey
    static func lyricKey(_ s: String) -> String {
        normTxt(lyricQueryTitle(s)).replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // BEYOND-PARITY (approved via main 1.12): an upload titled "Artist - Song" gets lyrics
    // too. The prefix is stripped before keying ONLY when it is the track's own artist -
    // after stripping, both keys stay strict equality exactly as G20.
    static func stripArtistPrefix(_ title: String, artist: String) -> String {
        let qa = lyricQueryTitle(artist)
        let qt = lyricQueryTitle(title)
        guard !qa.isEmpty, qt.lowercased().hasPrefix(qa.lowercased()) else { return qt }
        var rest = String(qt.dropFirst(qa.count))
        while let c = rest.first, c == " " || "-–—|:•·".contains(c) { rest.removeFirst() }
        return rest.isEmpty ? qt : rest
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

    // lyrics-modes.js lyricMatch (the version that wins on the site): a record counts only
    // for the exact same song - strict title and artist key equality. Timing is
    // version-specific, so synced lyrics whose duration is more than 8 s off the track are
    // used as plain text only; untimed text never gets made-up timestamps. Instrumental is
    // reported, not treated as missing.
    static func fetch(for t: AviTrack) async -> (lines: [LyricLine], synced: Bool, instrumental: Bool)? {
        let title = cleanTitle(t.title)
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: t.artist)]
        var arr = await lrclib(comps.url!)
        if arr.isEmpty {   // fall back to a free-text query
            comps.queryItems = [URLQueryItem(name: "q", value: title + " " + t.artist)]
            arr = await lrclib(comps.url!)
        }
        let keyT = lyricKey(stripArtistPrefix(t.title, artist: t.artist)), keyA = lyricKey(t.artist)
        guard !keyT.isEmpty, !keyA.isEmpty else { return nil }
        arr = arr.filter { r in
            lyricKey((r["trackName"] as? String) ?? (r["name"] as? String) ?? "") == keyT
                && lyricKey((r["artistName"] as? String) ?? "") == keyA
        }
        // prefer a result whose duration is close to the track's
        let best = arr.sorted {
            abs(($0["duration"] as? Double ?? 0) - Double(t.dur)) < abs(($1["duration"] as? Double ?? 0) - Double(t.dur))
        }
        for r in best {
            if let s = r["syncedLyrics"] as? String, !s.isEmpty {
                let l = parseLRC(s)
                if l.isEmpty { continue }
                let rd = r["duration"] as? Double ?? 0
                let durOK = t.dur == 0 || rd == 0 || abs(rd - Double(t.dur)) <= 8
                if durOK { return (l, true, false) }
                if let p = r["plainLyrics"] as? String, !p.isEmpty {   // wrong-version timing: plain only
                    return (p.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                        .map { LyricLine(id: $0.offset, time: nil, text: String($0.element)) }, false, false)
                }
                continue
            }
        }
        for r in best {
            if let p = r["plainLyrics"] as? String, !p.isEmpty {
                return (p.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                    .map { LyricLine(id: $0.offset, time: nil, text: String($0.element)) }, false, false)
            }
        }
        if arr.contains(where: { ($0["instrumental"] as? Bool) == true }) { return ([], false, true) }   // "שיר אינסטרומנטלי" - only when no record had text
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
    @State private var instrumental = false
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
            else if state == 2 { Spacer(); Text(instrumental ? "שיר אינסטרומנטלי" : "אין מילים זמינות לשיר הזה").foregroundStyle(.secondary); Spacer() }
            else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(lines) { l in
                                Text(l.text.isEmpty ? " " : l.text)
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundStyle(synced ? (l.id == activeId ? Color.primary : Color.secondary.opacity(0.4)) : Color.primary)
                                    .onTapGesture { if let t = l.time { m.seek(t) } }
                                    .id(l.id)
                            }
                        }.padding(24).padding(.bottom, 120)
                        .animation(.easeInOut(duration: 0.3), value: activeId)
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
            if let r = await AviLyrics.fetch(for: t) {
                if r.instrumental { instrumental = true; state = 2 }
                else { lines = r.lines; synced = r.synced; state = 1 }
                AviLyricSearch.record(t, text: r.lines.map { $0.text }.joined(separator: "\n"))
            } else { state = 2 }
        }
    }
}
