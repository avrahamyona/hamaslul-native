import Foundation

// Port of the site's similar-autoplay.js selection layer: artist rotation and
// title dedupe for single-song autoplay. Depends on G10 (AviDedupe.swift) for
// canonicalSongTitle and songArtistIdentity.
// Deliberate deviations from the site, labeled:
// - The site's refill loop (ensureUpNext keeping 10 ahead) is NOT ported; the
//   native app fetches related tracks once. So balancedAutoplay takes a limit
//   and the play() call site passes 25 (the current native count), not the
//   site's 10. Rotation and filtering match; count stays as it is natively.
// - autoplayTitle on the site also strips piyyut-domain and taste artist
//   names; those lists are site state and do not exist natively. Only the
//   seed's own artist is stripped.
// - lessSuggestions and genre/style pools (categoryDomains, homeVibes,
//   neighbors) are site state; not ported. Candidates come from related().
extension AviAPI {
    static func autoplayArtistKey(_ name: String) -> String {
        let stripped = name.replacingOccurrences(of: #"\b(?:vevo|official|topic)\b"#, with: "", options: [.regularExpression, .caseInsensitive])
        return norm(stripped).unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    static func autoplayArtistMatch(_ a: String, _ b: String) -> Bool {
        let x = autoplayArtistKey(a), y = autoplayArtistKey(b)
        return !x.isEmpty && !y.isEmpty && (x == y || x.contains(y) || y.contains(x))
    }

    private static let bracketsRe = try! NSRegularExpression(pattern: #"\[[^\]]*\]|\([^)]*\)"#)
    private static let dashPrefixRe = try! NSRegularExpression(pattern: #"^\s*(.{2,50}?)\s*[-–|]\s+"#)
    private static let piyyutRe = try! NSRegularExpression(pattern: #"בלעדי לפורטל חזנות ופיוט|מוואל|בפקר"#, options: [.caseInsensitive])
    private static let alBaoniRe = try! NSRegularExpression(pattern: #"אל בעניי|אל בעני|אל בעוניי"#)
    private static let versionRe = try! NSRegularExpression(
        pattern: #"\b(?:live|remix|cover|version|acoustic|instrumental|official|audio|video)\b|בהופעה חיה|הופעה חיה|ביצוע חי|גרסה|גירסה|רמיקס|קאבר|אקוסטי|מילים|קריוקי"#,
        options: [.caseInsensitive])

    private static func reReplace(_ re: NSRegularExpression, _ s: String, _ with: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with)
    }

    static func autoplayTitle(_ t: AviTrack) -> String {
        var raw = reReplace(bracketsRe, t.title, " ")
        if !t.artist.isEmpty {
            let full = NSRange(raw.startIndex..., in: raw)
            if let m = dashPrefixRe.firstMatch(in: raw, range: full), m.numberOfRanges > 1,
               let g = Range(m.range(at: 1), in: raw), let whole = Range(m.range(at: 0), in: raw),
               autoplayArtistMatch(String(raw[g]), t.artist) {
                raw = String(raw[whole.upperBound...])
            }
        }
        var title = canonicalSongTitle(AviTrack(id: t.id, title: raw, artist: t.artist, dur: t.dur))
        // Strip the seed's own artist name (the site also strips domain/taste names; those lists are not native).
        let n = reReplace(nonLetterKeepSpaceRe, norm(t.artist), "").trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { title = title.replacingOccurrences(of: n, with: " ") }
        title = reReplace(piyyutRe, title, " ")
        title = reReplace(alBaoniRe, title, "אל בעוני")
        title = reReplace(versionRe, title, " ")
        title = reReplace(multiSpaceRe, title, " ")
        return title.trimmingCharacters(in: .whitespaces)
    }

    private static let nonLetterKeepSpaceRe = try! NSRegularExpression(pattern: #"[^\p{L}\p{N}\s]"#)
    private static let multiSpaceRe = try! NSRegularExpression(pattern: #"\s+"#)

    // setSignals from the site's discovery-1.js: DJ/mix/generic long uploads.
    // 3 = explicit long set, 2 = mix/generic long, 1 = explicit/mix short, 0 = song.
    static func setSignals(_ t: AviTrack) -> Int {
        let title = norm(t.title), artist = norm(t.artist), long = t.dur > 900
        let explicit = titleArtistMatches(#"(?:\bdj\b|\bd j\b|די גיי|דיג יי|סט חתונה|סט לחתונה|סט להיטים|סט רמיקס|סט רמיקסים|\blive set\b|\bdj set\b|\bnonstop\b|נון סטופ)"#, title + " " + artist)
        let mix = titleArtistMatches(#"(?:מיקס|מיקסטייפ|רמיקס|\bmix(?:es|tape)?\b|\bremix\b|חתונות|wedding)"#, title)
        let generic = titleArtistMatches(#"(?:הלהיטים הגדולים|שירים ברצף|כל הלהיטים|מיטב הלהיטים|פלייליסט|\bplaylist\b|\bbest hits\b)"#, title)
        if explicit && long { return 3 }
        if (mix && long) || (generic && long) { return 2 }
        if explicit || mix { return 1 }
        return 0
    }

    private static func titleArtistMatches(_ pattern: String, _ s: String) -> Bool {
        (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]))?
            .firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static let autoplayBlockRe = try! NSRegularExpression(
        pattern: #"(נחמן|ברסלב|breslov|nachman|ballad|בלדה|בלדות|שירי ילדים|full album|האלבום המלא)"#,
        options: [.caseInsensitive])

    static func autoplayAllowed(_ t: AviTrack) -> Bool {
        guard !t.id.isEmpty, setSignals(t) < 2, t.dur <= 900 || t.dur == 0 else { return false }
        return autoplayBlockRe.firstMatch(in: t.title + " " + t.artist, range: NSRange((t.title + " " + t.artist).startIndex..., in: t.title + " " + t.artist)) == nil
    }

    // balancedAutoplay from the site: group by artist identity, rotate artists
    // (the artist of the last queued song goes last), fuzzy title dedupe
    // (equal, or 7+ char containment in either direction).
    static func balancedAutoplay(_ candidates: [AviTrack], seed: AviTrack, existing: [AviTrack], limit: Int = 10) -> [AviTrack] {
        var ids = Set(existing.map { $0.id })
        var titles = existing.map { autoplayTitle($0) }
        titles.append(autoplayTitle(seed)); ids.insert(seed.id)
        var artists: [String: [AviTrack]] = [:]
        var order: [String] = []
        for t in candidates {
            let title = autoplayTitle(t)
            guard autoplayAllowed(t), !title.isEmpty, !ids.contains(t.id) else { continue }
            if titles.contains(where: { k in k == title || (k.count >= 7 && title.count >= 7 && (k.contains(title) || title.contains(k))) }) { continue }
            ids.insert(t.id); titles.append(title)
            let k = songArtistIdentity(t)
            if artists[k] == nil { artists[k] = []; order.append(k) }
            artists[k]!.append(t)
        }
        var out: [AviTrack] = []
        var last = songArtistIdentity(existing.last ?? seed)
        while out.count < limit {
            let avail = order.filter { artists[$0]?.isEmpty == false }
            if avail.isEmpty { break }
            // Stable: every non-last artist in insertion order, then the last artist.
            let keys = avail.filter { $0 != last } + avail.filter { $0 == last }
            guard let k = keys.first, var group = artists[k], !group.isEmpty else { break }
            out.append(group.removeFirst())
            artists[k] = group.isEmpty ? nil : group
            last = k
        }
        return out
    }
                                                            }
