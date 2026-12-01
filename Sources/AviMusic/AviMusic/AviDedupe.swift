import Foundation

// Port of the site's list-integrity.js: collapse alternate uploads of the same
// song in discovery-style lists, while retaining named live/remix versions
// (they canonicalize differently and survive). Two uploads are "the same song"
// when canonical title AND artist identity match.
// Differences from the site, labeled:
// - Native AviTrack has no channel id, so the channel-specific Ya Alby->Ya Albi
//   fix and the channel-id identity fallback do not exist here.
// - Applied to related()/autoplay only in this stage. Plain search results stay
//   untouched (the site does not dedupe plain search either); mood/browse lists
//   can opt in later at their call sites.
extension AviAPI {
    private static let markerRe = try! NSRegularExpression(
        pattern: #"\b(?:official\s*(?:music\s*)?(?:video|audio)|lyrics?(?:\s*video)?|hd|hq|4k)\b|קליפ רשמי|אודיו רשמי|קליפ מילים"#,
        options: [.caseInsensitive])
    private static let emptyParensRe = try! NSRegularExpression(pattern: #"\(\s*\)"#)
    private static let nonLetterRe = try! NSRegularExpression(pattern: #"[^\p{L}\p{N}\s]"#, options: [])
    private static let spacesRe = try! NSRegularExpression(pattern: #"\s+"#)

    private static func stripMarkers(_ re: NSRegularExpression, _ s: String, _ replacement: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: replacement)
    }

    static func canonicalSongTitle(_ t: AviTrack) -> String {
        var title = t.title.precomposedStringWithCompatibilityMapping
        // Arabic diacritics and tatweel, same ranges as the site.
        title = String(title.unicodeScalars.filter { !(0x064B...0x065F).contains($0.value) && $0.value != 0x0670 && $0.value != 0x0640 })
        let artist = t.artist.replacingOccurrences(of: #"\s*-\s*Topic$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        if !artist.isEmpty, title.lowercased().hasPrefix(artist.lowercased()) {
            title = String(title.dropFirst(artist.count))
            title = title.replacingOccurrences(of: #"^\s*[-|:–]\s*"#, with: "", options: .regularExpression)
        }
        title = stripMarkers(markerRe, title, "")
        title = stripMarkers(emptyParensRe, title, "")
        title = stripMarkers(nonLetterRe, norm(title), "")
        title = stripMarkers(spacesRe, title, " ")
        return title.trimmingCharacters(in: .whitespaces)
    }

    static func songArtistIdentity(_ t: AviTrack) -> String {
        // Fixed Arabic catalog aliases, same as the site.
        let catalogAliases = [
            "Om Kolthoum": "omkolthoum",
            "Mohamed Abdel Wahab": "mohamedabdelwahab",
            "Mohamed Abd El Wahab": "mohamedabdelwahab",
            "Farid El Atrash": "faridalatrash",
            "Farid Al Atrash": "faridalatrash",
            "Farid al-Atrash": "faridalatrash",
        ]
        if let a = catalogAliases[t.artist] { return a }
        return norm(t.artist.replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive))
    }

    // Keeps the first occurrence per (artist identity | canonical title); a
    // track with no usable identity keeps its own id as key (never deduped).
    static func uniqueSongs(_ tracks: [AviTrack]) -> [AviTrack] {
        var ids = Set<String>(), keys = Set<String>()
        return tracks.filter { t in
            if t.id.isEmpty || ids.contains(t.id) { return false }
            let name = canonicalSongTitle(t), artist = songArtistIdentity(t)
            let key = (!artist.isEmpty && !name.isEmpty) ? artist + "|" + name : t.id
            if keys.contains(key) { return false }
            ids.insert(t.id); keys.insert(key)
            return true
        }
    }
}
