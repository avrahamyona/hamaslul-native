import Foundation

// lyric-results.js: search songs by their lyrics. STAGED - unwired until the user's design
// pick (see lyric-search-wiring.txt). Requires avi3 + the G20 lyric-match helpers
// (AviLyrics.normTxt/lyricKey). Two layers like the site: a local index of lyrics that were
// actually shown (capped at 100, persisted), searched first so a known lyric-word match never
// waits for the network; then a remote seed chain (recent history + the site's fixed seed).
// Scoring is the site's lyricLineScore, including its anti-guess rules: a substring line is
// 100, one long rare word alone is 70, otherwise two independent anchors and 80% of the query
// words on one line, and a negated query needs a negated line.

struct AviLyricHit {
    var title: String
    var artist: String
    var id: String        // video id when the lyric came from a played track; may be empty
    var line: String
    var score: Int
}

struct AviLyricEntry: Codable {
    var title: String
    var artist: String
    var id: String
    var text: String
}

enum AviLyricSearch {
    // app.js LYRIC_FILLER + lyricWords: words that can never anchor a match.
    private static let filler: Set<String> = ["אני","את","אתה","היא","הוא","הם","אנחנו","לי","לו","לה","לנו","שלי","שלו","שלה","לפי","ש","כי","זה","זו","אחד","אחת"]
    static func lyricWords(_ s: String) -> [String] {
        AviLyrics.normTxt(s).split(separator: " ").map { $0 == "שלא" ? "לא" : String($0) }
            .filter { $0.count > 1 && !filler.contains($0) }
    }

    // app.js lyricLineScore, verbatim rules.
    static func lyricLineScore(_ line: String, _ query: String) -> Int {
        let nq = AviLyrics.normTxt(query), nl = AviLyrics.normTxt(line)
        guard !nq.isEmpty, !nl.isEmpty else { return 0 }
        if nl.contains(nq) { return 100 }
        let words = lyricWords(query)
        if words.count == 1 { return words[0].count >= 4 && lyricWords(line).contains(words[0]) ? 70 : 0 }
        guard words.count >= 2 else { return 0 }   // do not guess from one common word
        let lineWords = lyricWords(line)
        let hits = words.filter { lineWords.contains($0) }.count
        // two independent anchors on the same line, and most of the query
        guard hits >= 2, Double(hits) / Double(words.count) >= 0.8 else { return 0 }
        let neg = nq.range(of: #"(?:^| )(?:לא|שלא)(?: |$)"#, options: .regularExpression) != nil
        if neg, nl.range(of: #"(?:^| )(?:לא|שלא)(?: |$)"#, options: .regularExpression) == nil { return 0 }
        return 50 + Int(30.0 * Double(hits) / Double(words.count))
    }

    private static var indexURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("avi-lyric-index.json")
    }
    private static func loadIndex() -> [AviLyricEntry] {
        guard let d = try? Data(contentsOf: indexURL),
              let a = try? JSONDecoder().decode([AviLyricEntry].self, from: d) else { return [] }
        return a
    }

    /// lyric-results.js fetchLyrics wrapper: every verified lyric shown joins the local
    /// index (last 100). Call after a successful AviLyrics.fetch - see the wiring note.
    static func record(_ t: AviTrack, text: String) {
        guard !text.isEmpty else { return }
        var all = loadIndex()
        let keyT = AviLyrics.lyricKey(t.title), keyA = AviLyrics.lyricKey(t.artist)
        all.removeAll { AviLyrics.lyricKey($0.title) == keyT && AviLyrics.lyricKey($0.artist) == keyA }
        all.append(AviLyricEntry(title: AviLyrics.lyricQueryTitle(t.title), artist: AviLyrics.lyricQueryTitle(t.artist), id: t.id, text: text))
        all = Array(all.suffix(100))
        if let d = try? JSONEncoder().encode(all) { try? d.write(to: indexURL, options: .atomic) }
    }

    private static func bestLine(_ text: String, _ q: String) -> (String, Int) {
        text.split(separator: "\n", omittingEmptySubsequences: true)
            .map { (String($0).trimmingCharacters(in: .whitespaces), lyricLineScore(String($0), q)) }
            .sorted { $0.1 > $1.1 }.first ?? ("", 0)
    }

    /// searchLyrics(): local index first; a local hit never waits for the remote chain.
    static func search(_ q: String, history: [AviTrack]) async -> [AviLyricHit] {
        guard !AviLyrics.normTxt(q).isEmpty else { return [] }
        let local = loadIndex().compactMap { e -> AviLyricHit? in
            let (line, score) = bestLine(e.text, q)
            return score > 0 ? AviLyricHit(title: e.title, artist: e.artist, id: e.id, line: line, score: score) : nil
        }.sorted { $0.score > $1.score }
        if !local.isEmpty { return Array(local.prefix(5)) }

        // Remote chain: the site's fixed seed plus the last 4 played tracks, fetched live.
        var seeds = [AviTrack(id: "kQ5OFJxgL0M", title: "מחזיק לך את היד", artist: "Eyal Golan", dur: 0)]
        seeds.append(contentsOf: history.prefix(4))
        var found: [AviLyricHit] = []
        var seen = Set<String>()
        for t in seeds.prefix(5) {
            let key = AviLyrics.lyricKey(t.artist) + "|" + AviLyrics.lyricKey(t.title)
            guard seen.insert(key).inserted else { continue }
            guard let r = await AviLyrics.fetch(for: t) else { continue }
            let text = r.lines.map { $0.text }.joined(separator: "\n")
            let (line, score) = bestLine(text, q)
            if score > 0 { found.append(AviLyricHit(title: t.title, artist: t.artist, id: t.id, line: line, score: score)) }
        }
        return found.sorted { $0.score > $1.score }.prefix(5).map { $0 }
    }

    /// lyricResultTrack(): resolve a lyric hit to a playable track - known history/queue
    /// first, then a verified search. Covers and remixes are never accepted.
    static func resolveTrack(_ hit: AviLyricHit, known: [AviTrack]) async -> AviTrack? {
        let key = AviLyrics.lyricKey(hit.title), ak = AviLyrics.lyricKey(hit.artist)
        func matches(_ t: AviTrack) -> Bool {
            let tk = AviLyrics.lyricKey(AviLyrics.lyricQueryTitle(t.title))
            let ta = AviLyrics.lyricKey(AviLyrics.lyricQueryTitle(t.artist))
            let noCover = t.title.range(of: #"(קאבר|cover|remix|רמיקס)"#, options: [.regularExpression, .caseInsensitive]) == nil
            return noCover && (tk == key || tk.contains(key)) && (ta == ak || ta.contains(ak) || ak.contains(ta))
        }
        if let k = known.first(where: matches) { return k }
        let results = await AviAPI.search(hit.artist + " " + hit.title)
        return results.first(where: matches)
    }
}
