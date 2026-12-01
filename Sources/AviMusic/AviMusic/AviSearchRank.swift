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

// G23 (lyric search): the lyric-side of search-relevance.js v226 as its own type,
// alongside the song-ranking extension above (AviAPI.search's rankResults). Both stay.

enum AviSearchRank {
    static func words(_ s: String) -> [String] {
        AviLyrics.normTxt(s).split(separator: " ").map(String.init)
    }

    static func nameMatch(title: String, artist: String, qw: [String]) -> Bool {
        guard !qw.isEmpty else { return false }
        let hay = Set(words(title) + words(artist))
        let hayStr = " " + hay.joined(separator: " ") + " "
        return qw.allSatisfy { hay.contains($0) || ($0.count >= 4 && hayStr.contains($0)) }
    }

    static func anyOverlap(title: String, artist: String, qw: [String]) -> Bool {
        let hay = words(title + " " + artist)
        return qw.contains { w in
            hay.contains { h in h == w || (w.count >= 4 && (h.contains(w) || (w.contains(h) && h.count >= 4))) }
        }
    }

    /// searchMusicCached wrapper: stable-promote name matches, keep source order
    /// inside each group; with >=6 name matches drop no-overlap results.
    static func rank(_ tracks: [AviTrack], query: String) -> (tracks: [AviTrack], nameMatches: Int) {
        guard tracks.count >= 2 else { return (tracks, 0) }
        let qw = words(query)
        guard !qw.isEmpty else { return (tracks, 0) }
        let flags = tracks.map { nameMatch(title: $0.title, artist: $0.artist, qw: qw) }
        let matched = flags.filter { $0 }.count
        var out = zip(tracks, flags).enumerated().sorted { a, b in
            a.element.1 != b.element.1 ? a.element.1 : a.offset < b.offset   // stable promote: name matches first, original index breaks ties
        }
        if matched >= 6 {
            out = out.filter { $0.element.1 || anyOverlap(title: $0.element.0.title, artist: $0.element.0.artist, qw: qw) }
        }
        return (out.map { $0.element.0 }, matched)
    }

    /// searchLyrics wrapper: lyric hits lose to name matches, and a 1-2-word
    /// query is treated as a name unless a line contains it as an exact phrase
    /// (score >= 100) and fewer than 3 songs came back. `songs` is the RANKED
    /// song list, matching the site, where searchLyrics sees the wrapped search.
    static func gateLyrics(_ hits: [AviLyricHit], songs: [AviTrack], query: String) -> [AviLyricHit] {
        let qw = words(query)
        let named = songs.prefix(8).contains { nameMatch(title: $0.title, artist: $0.artist, qw: qw) }
        if named && qw.count <= 4 { return [] }
        if qw.count <= 2 {
            let nq = AviLyrics.normTxt(query)
            return hits.filter { AviLyrics.normTxt($0.line).contains(nq) && $0.score >= 100 && songs.count < 3 }
        }
        return hits
    }
}
