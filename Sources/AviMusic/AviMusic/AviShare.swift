import Foundation
import Compression

// v224 port of the site's playlist share/join codes (avi-extras.js): self-contained, no server, no account.
// Code format, byte-compatible with the site so codes can move between site and app:
//   "AVI1." + base64url(deflate-raw(JSON {n: name, t: [{i: id, t: title, a: artist, d: dur}]}))
// Decode caps mirror the site: name 80 chars, 500 tracks, entries without id/title dropped.
//
// Compression-framework caveat: COMPRESSION_ZLIB is treated here as raw deflate (RFC 1951), which is what
// CompressionStream('deflate-raw') produces on the site. Encode strips a zlib wrapper if the backend adds one;
// decode retries after stripping a 0x78 wrapper for pasted codes that carry one. The known-answer vector in
// share-code-kat.txt (made with Python zlib raw deflate) verifies this on-device on first CI run.
enum AviShare {
    static let prefix = "AVI1."
    static let maxTracks = 500
    static let maxName = 80

    // MARK: deflate/inflate (raw, RFC 1951)

    private static func deflateRaw(_ data: Data) -> Data? {
        data.withUnsafeBytes { srcPtr in
            guard let src = srcPtr.baseAddress else { return nil }
            let bound = data.count + (data.count >> 12) + (data.count >> 14) + (data.count >> 25) + 64
            let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: bound)
            defer { dst.deallocate() }
            let n = compression_encode_buffer(dst, bound, src.assumingMemoryBound(to: UInt8.self), data.count, nil, COMPRESSION_ZLIB)
            guard n > 0 else { return nil }
            var out = Data(bytes: dst, count: n)
            // If the backend emitted a zlib wrapper (0x78 header + adler32 trailer), strip it to raw deflate.
            if out.count > 6, out[0] == 0x78 { out = out.subdata(in: 2 ..< out.count - 4) }
            return out
        }
    }

    private static func tryInflate(_ data: Data, cap: Int) -> Data? {
        data.withUnsafeBytes { srcPtr in
            guard let src = srcPtr.baseAddress else { return nil }
            let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: cap)
            defer { dst.deallocate() }
            let n = compression_decode_buffer(dst, cap, src.assumingMemoryBound(to: UInt8.self), data.count, nil, COMPRESSION_ZLIB)
            guard n > 0, n < cap else { return nil }
            return Data(bytes: dst, count: n)
        }
    }

    private static func inflateRaw(_ data: Data) -> Data? {
        // 500 tracks of JSON is ~40 KB; 4 MB is generous headroom. A full buffer means the stream did not finish.
        for cap in [256 * 1024, 1024 * 1024, 4 * 1024 * 1024] {
            if let d = tryInflate(data, cap: cap) { return d }
        }
        // Tolerate pasted codes that carry a zlib wrapper.
        if data.count > 6, data[0] == 0x78 {
            let inner = data.subdata(in: 2 ..< data.count - 4)
            for cap in [256 * 1024, 1024 * 1024, 4 * 1024 * 1024] {
                if let d = tryInflate(inner, cap: cap) { return d }
            }
        }
        return nil
    }

    // MARK: base64url (no padding, like the site)

    private static func b64u(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func unb64u(_ s: String) -> Data? {
        var str = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while str.count % 4 != 0 { str.append("=") }
        return Data(base64Encoded: str)
    }

    // MARK: public codec

    static func encodePlaylist(name: String, tracks: [AviTrack]) -> String? {
        let trimmed = tracks.prefix(maxTracks).map { ["i": $0.id, "t": $0.title, "a": $0.artist, "d": $0.dur] as [String: Any] }
        let payload: [String: Any] = ["n": name, "t": trimmed]
        guard let json = try? JSONSerialization.data(withJSONObject: payload), let packed = deflateRaw(json) else { return nil }
        return prefix + b64u(packed)
    }

    static func decodePlaylist(_ code: String) -> (name: String, tracks: [AviTrack])? {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard c.hasPrefix(prefix), let packed = unb64u(String(c.dropFirst(prefix.count))),
              let json = inflateRaw(packed),
              let j = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let name = j["n"] as? String, let rows = j["t"] as? [[String: Any]] else { return nil }
        let tracks: [AviTrack] = rows.prefix(maxTracks).compactMap { r in
            guard let id = r["i"] as? String, !id.isEmpty, let title = r["t"] as? String, !title.isEmpty else { return nil }
            let dur = (r["d"] as? Int) ?? 0
            return AviTrack(id: id, title: title, artist: (r["a"] as? String) ?? "", dur: dur)
        }
        guard !tracks.isEmpty else { return nil }
        return (String(name.prefix(maxName)), tracks)
    }

    // Numbered-name collision rule, same as the site and AviImport: name, name (2), name (3), ...
    static func uniqueName(_ base: String, existing: [String]) -> String {
        var name = base.isEmpty ? "פלייליסט משותף" : base
        var n = 2
        while existing.contains(name) { name = "\(base) (\(n))"; n += 1 }
        return name
    }
}
