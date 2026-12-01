import Foundation

// G48: taste signal. A song marked with the star (m.lib.liked) and a starred artist (AviStarStore, including the auto-star) count
// as strong evidence of what he likes (user 19:54). Before this, NOTHING in autoplay/recommendations read likes or stars.
// Weight per artist, in "seconds of listening" units so it adds to real listening time from AviStats:
//   real listening seconds (all months) + 3600 per starred artist + 1800 per starred song of that artist.
// Used to (1) order autoplay candidates, (2) pick the artists that seed the home rows. Uncompiled.
@MainActor enum AviTaste {
    static let starredArtistBonus = 3600.0
    static let starredSongBonus = 1800.0

    /// artist display name -> weight, from listening + stars + starred songs. `liked` is m.lib.liked.
    static func weights(liked: [AviTrack]) -> [String: Double] {
        var w: [String: Double] = [:]
        for (_, months) in AviStats.shared.artists { for (a, s) in months { w[a, default: 0] += s } }
        for a in AviStarStore.shared.artists { w[a.name, default: 0] += starredArtistBonus }
        for t in liked where !t.artist.isEmpty { w[t.artist, default: 0] += starredSongBonus }
        for k in Array(w.keys) where muted.contains(AviAPI.norm(k)) { w[k] = nil }   // P5 "פחות הצעות"
        return w
    }

    // P5: artists he asked to see less of (UserDefaults; leaves the taste weights, not playback).
    static var muted: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "avi.mutedArtists") ?? []) }
    static func mute(_ artist: String) {
        var s = muted; s.insert(AviAPI.norm(artist)); UserDefaults.standard.set(Array(s), forKey: "avi.mutedArtists")
    }

    static func topArtists(liked: [AviTrack]) -> [String] {
        weights(liked: liked).sorted { $0.value > $1.value }.map { $0.key }
    }

    /// Stable re-order of autoplay candidates: artists he stars or likes songs of come first, then by listening weight.
    /// Rotation in balancedAutoplay still alternates artists, so this changes WHICH artists lead, not the mix rule.
    static func rank(_ candidates: [AviTrack], liked: [AviTrack]) -> [AviTrack] {
        let w = weights(liked: liked)
        let keyed: [(String, Double)] = w.map { (AviAPI.autoplayArtistKey($0.key), $0.value) }
        func score(_ t: AviTrack) -> Double {
            let k = AviAPI.autoplayArtistKey(t.artist)
            guard !k.isEmpty else { return 0 }
            return keyed.filter { $0.0 == k || (!$0.0.isEmpty && ($0.0.contains(k) || k.contains($0.0))) }.map { $0.1 }.max() ?? 0
        }
        return candidates.enumerated().map { ($0.offset, $0.element, score($0.element)) }
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0 < $1.0 }.map { $0.1 }
    }
}
