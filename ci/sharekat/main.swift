import Foundation

// Known-answer check for AviShare (share-code-kat.txt). Compiled in CI with:
//   swiftc -O -o /tmp/sharekat Sources/AviMusic/AviMusic/AviShare.swift Sources/AviMusic/AviMusic/AviAPI.swift ci/sharekat/main.swift
// Exits non-zero (fatalError) on any mismatch, failing the build.

let code = "AVI1.q1bKU7JSur7y-szrK67PVAAyJl5fBaLmKFyfAGTPVNJRKlGyiq5WygSqS0xKNjQyTklNMzGFiCtdnwzUN0vh-hSQlutTr88FiieCxJcAta9QuD7j-kKwGSlKVkaGJrU6EHMqKqssLcxLy8rN4OYAlUGsngJlTr2-CmbWTJD7FEAOBIlDTTMzqo2tBQA"
let expectedName = "שירי שבת של אבי"
let expected = [
    AviTrack(id: "abc123def45", title: "דרך השלום", artist: "פאר טסי", dur: 214),
    AviTrack(id: "xyz987uvw65", title: "סיבת הסיבות", artist: "ישי ריבו", dur: 262),
]

guard let (name, tracks) = AviShare.decodePlaylist(code) else {
    fatalError("KAT FAIL: decodePlaylist returned nil")
}
guard name == expectedName else {
    fatalError("KAT FAIL: name \(name) != \(expectedName)")
}
guard tracks == expected else {
    fatalError("KAT FAIL: tracks \(tracks) != \(expected)")
}

guard let re = AviShare.encodePlaylist(name: name, tracks: tracks) else {
    fatalError("KAT FAIL: encodePlaylist returned nil")
}
guard let (name2, tracks2) = AviShare.decodePlaylist(re), name2 == expectedName, tracks2 == expected else {
    fatalError("KAT FAIL: round-trip mismatch")
}

print("KAT PASS: decode and encode round-trip match the expected payload")
