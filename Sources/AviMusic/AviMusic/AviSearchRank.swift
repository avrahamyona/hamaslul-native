import Foundation

// v226 port of the site's search-relevance.js (song ranking only).
// Rule: a query that names an artist or a song title returns artist/title
// matches first; unrelated results (no word overlap at all) are dropped once
// enough real matches exist. The lyric-fallback rules of the site are not
// ported: the native search screen has no lyric-results section.
// Difference from the site: Piped results carry no musicCatalog flag, so the
// "keep catalog items" clause of the drop rule does not exist here.
extension AviAPI {
    static func searchWords(_ s: String) -> [String] {
        norm(s).split(separator: " ").map(String.init)
    }

    // Every query word appears in the title/artist word set; a word of 4+
    // letters also counts when it appears inside the haystack string.
    static func nameMatch(_ t: AviTrack, _ qw: [String]) -> Bool {
        if qw.isEmpty { return false }
        let hay = Set(searchWords(t.title) + searchWords(t.artist))
        let hayStr = " " + hay.joined(separator: " ") + " "
        return qw.allSatisfy { hay.contains($0) || ($0.count >= 4 && hayStr.contains($0)) }
    }

    static func anyOverlap(_ t: AviTrack, _ qw: [String]) -> Bool {
        let hay = searchWords(t.title + " " + t.artist)
        return qw.contains { w in
            hay.contains { h in h == w || (w.count >= 4 && (h.contains(w) || (w.contains(h) && h.count >= 4))) }
        }
    }

    // Re-ranks an already score-sorted list: name matches first (keeping the
    // score order inside each group); with 6+ name matches, results sharing
    // nothing with the query are dropped.
    static func rankResults(_ sorted: [AviTrack], _ q: String) -> [AviTrack] {
        let qw = searchWords(q)
        guard sorted.count >= 2, !qw.isEmpty else { return sorted }
        let named = sorted.filter { nameMatch($0, qw) }
        let rest = sorted.filter { !nameMatch($0, qw) }
        var out = named + rest
        if named.count >= 6 {
            out = out.filter { nameMatch($0, qw) || anyOverlap($0, qw) }
        }
        return out
    }
}
