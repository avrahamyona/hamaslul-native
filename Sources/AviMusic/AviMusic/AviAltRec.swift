import Foundation

// source-health.js otherSongRecordings: a song that won't start is NEVER swapped for another
// song - but the SAME song may exist as another recording (another upload, another channel).
// Up to 6 alternates are found here and tried by AviModel.failed before the "not available"
// message, with the display identity of the original track untouched.
// Requires the G11 helpers (AviAPI.autoplayTitle/autoplayArtistKey/autoplayArtistMatch, avi21).
// Site pieces that do not exist natively and are omitted on purpose: the channel-id equality
// clause (AviTrack carries no channel) and the official/musicCatalog sort (search results
// carry no flags) - candidate order follows the search backend, like the pre-sort site list.
enum AviAltRec {
    // recordingIdentity(): a "Artist - Title" upload title contributes its prefix as the artist.
    static func recordingIdentity(_ t: AviTrack) -> AviTrack {
        let re = try! NSRegularExpression(pattern: #"^\s*(.{2,60}?)\s*[-–|]\s*"#)
        let r = NSRange(t.title.startIndex..., in: t.title)
        guard let m = re.firstMatch(in: t.title, range: r), m.numberOfRanges > 1,
              let gr = Range(m.range(at: 1), in: t.title) else { return t }
        return AviTrack(id: t.id, title: t.title, artist: String(t.title[gr]), dur: t.dur)
    }

    // sameSongRecording(): same cleaned title (or a close longer variant), the artist is
    // credited somewhere, and it is not a karaoke/instrumental/medley/full-album upload.
    static func sameSongRecording(_ seed0: AviTrack, _ t: AviTrack) -> Bool {
        let seed = recordingIdentity(seed0)
        let title = AviAPI.autoplayTitle(seed)
        let other = AviAPI.autoplayTitle(AviTrack(id: t.id, title: t.title, artist: seed.artist, dur: t.dur))
        guard !title.isEmpty, !other.isEmpty, t.id != seed.id else { return false }
        let titleMatch = title == other || (other.count > title.count && other.contains(title) && other.count < title.count + 40)
        let artistKey = AviAPI.autoplayArtistKey(seed.artist)
            .replacingOccurrences(of: "הערוץהרשמי|officialchannel", with: "", options: .regularExpression)
        let credited = AviAPI.autoplayArtistMatch(seed.artist, t.artist)
            || (!artistKey.isEmpty && AviAPI.autoplayArtistKey(t.title).contains(artistKey))
        let excluded = t.title.range(of: #"(karaoke|instrumental|קריוקי|ללא מילים|מחרוזת|full album)"#, options: [.regularExpression, .caseInsensitive]) != nil
        return titleMatch && credited && !excluded
    }

    // otherSongRecordings(): two lyric-flavored searches, same-song filter, dedupe, up to 6.
    static func otherSongRecordings(_ track0: AviTrack) async -> [AviTrack] {
        let track = recordingIdentity(track0)
        let title = AviAPI.autoplayTitle(track)
        guard !title.isEmpty, !track.artist.isEmpty else { return [] }
        let artist = track.artist
            .replacingOccurrences(of: "הערוץ הרשמי|official channel| - topic", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        async let a = AviAPI.search(artist + " " + title)
        async let b = AviAPI.search(artist + " " + title + " מילים")
        var seen = Set<String>()
        return await (a + b).filter { sameSongRecording(track, $0) && seen.insert($0.id).inserted }.prefix(6).map { $0 }
    }
}
