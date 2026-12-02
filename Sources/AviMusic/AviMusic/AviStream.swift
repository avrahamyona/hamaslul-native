import Foundation
import AVFoundation

// On-device YouTube extraction. The Cloudflare worker and the Piped hosts are currently blocked by YouTube
// ("Sign in to confirm you're not a bot") because they run from datacenter IPs. The phone has a normal home IP,
// so the app asks YouTube itself (same Innertube calls the worker makes) and streams the bytes straight to AVPlayer.

final class YTFormat {
    let url: URL; let mime: String; var length: Int; let ua: String
    init(url: URL, mime: String, length: Int, ua: String) { self.url = url; self.mime = mime; self.length = length; self.ua = ua }
}

enum YTExtract {
    struct Client {
        let name: String; let version: String; let id: String; let ua: String; let extra: [String: Any]
        var embedUrl: String? = nil   // embedded clients: context.thirdParty.embedUrl (base; the video id is appended)
    }
    static let key = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
    static let clients: [Client] = [
        Client(name: "ANDROID_VR", version: "1.60.19", id: "28",
               ua: "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
               extra: ["deviceMake": "Oculus", "deviceModel": "Quest 3", "androidSdkVersion": 32, "osName": "Android", "osVersion": "12L"]),
        Client(name: "IOS", version: "20.10.4", id: "5",
               ua: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
               extra: ["deviceMake": "Apple", "deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "18.3.2.22D82"]),
        Client(name: "ANDROID", version: "20.10.38", id: "3",
               ua: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
               extra: ["androidSdkVersion": 34, "osName": "Android", "osVersion": "14"]),
        // G71a (user 08:03, "songs that never play"): embedded clients. YouTube often serves official/label
        // videos to API clients ONLY with ciphered formats - the url != nil filter below then finds nothing
        // and the song can never play when the workers are bot-walled. Embedded players usually still get
        // direct urls, and TVHTML5_SIMPLY also plays most age/login-restricted videos (LOGIN_REQUIRED).
        // Standard yt-dlp fallback strategy, from the phone's own home IP.
        Client(name: "WEB_EMBEDDED_PLAYER", version: "1.20261126.01.00", id: "56",
               ua: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
               extra: ["clientScreen": "EMBED"],
               embedUrl: "https://www.youtube.com/embed/"),
        Client(name: "TVHTML5_SIMPLY_EMBEDDED_PLAYER", version: "2.0", id: "85",
               ua: "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/25.lts.30.1034943-gold (unlike Gecko), Unknown_TV_Unknown_0/Unknown (Unknown, Unknown)",
               extra: ["clientScreen": "EMBED"],
               embedUrl: "https://www.youtube.com/embed/"),
    ]

    static func resolve(_ vid: String) async -> YTFormat? {
        for c in clients {
            guard let u = URL(string: "https://www.youtube.com/youtubei/v1/player?key=\(key)&prettyPrint=false") else { continue }
            var req = URLRequest(url: u); req.httpMethod = "POST"; req.timeoutInterval = 10
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(c.ua, forHTTPHeaderField: "User-Agent")
            req.setValue(c.id, forHTTPHeaderField: "X-YouTube-Client-Name")
            req.setValue(c.version, forHTTPHeaderField: "X-YouTube-Client-Version")
            var client: [String: Any] = ["clientName": c.name, "clientVersion": c.version, "hl": "en"]
            for (k, v) in c.extra { client[k] = v }
            var context: [String: Any] = ["client": client]
            if let e = c.embedUrl { context["thirdParty"] = ["embedUrl": e + vid] }   // G71a
            let body: [String: Any] = ["context": context, "videoId": vid, "contentCheckOk": true, "racyCheckOk": true]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (d, r) = try? await URLSession.shared.data(for: req),
                  (r as? HTTPURLResponse)?.statusCode == 200,
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  ((j["playabilityStatus"] as? [String: Any])?["status"] as? String) == "OK",
                  let sd = j["streamingData"] as? [String: Any] else { continue }
            // Prefer the muxed progressive mp4 (itag 18): AVPlayer plays it as-is. Else audio/mp4.
            let muxed = ((sd["formats"] as? [[String: Any]]) ?? []).filter {
                $0["url"] != nil && (($0["mimeType"] as? String) ?? "").contains("video/mp4") }
            let aud = ((sd["adaptiveFormats"] as? [[String: Any]]) ?? []).filter {
                $0["url"] != nil && (($0["mimeType"] as? String) ?? "").contains("audio/mp4") }
            func br(_ f: [String: Any]) -> Int { (f["bitrate"] as? Int) ?? 0 }
            guard let best = muxed.max(by: { br($0) < br($1) }) ?? aud.max(by: { br($0) < br($1) }),
                  let urlStr = best["url"] as? String, let url = URL(string: urlStr) else { continue }
            let mime = (((best["mimeType"] as? String) ?? "video/mp4").split(separator: ";").first).map(String.init) ?? "video/mp4"
            var len = Int((best["contentLength"] as? String) ?? "") ?? 0
            if len == 0 { len = await probeLength(url, ua: c.ua) }
            guard len > 0 else { continue }
            return YTFormat(url: url, mime: mime, length: len, ua: c.ua)
        }
        return nil
    }

    static func probeLength(_ url: URL, ua: String) async -> Int {
        var r = URLRequest(url: url); r.setValue("bytes=0-0", forHTTPHeaderField: "Range"); r.setValue(ua, forHTTPHeaderField: "User-Agent")
        guard let (_, resp) = try? await URLSession.shared.data(for: r),
              let cr = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Range"),
              let n = cr.split(separator: "/").last, let v = Int(n) else { return 0 }
        return v
    }
}

// Serves AVPlayer's range requests from googlevideo in bounded chunks (googlevideo rejects open-ended ranges).
final class YTLoader: NSObject, AVAssetResourceLoaderDelegate {
    let fmt: YTFormat
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    private let lock = NSLock()
    init(_ f: YTFormat) { fmt = f }

    func resourceLoader(_ rl: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource lr: AVAssetResourceLoadingRequest) -> Bool {
        let t = Task { await self.serve(lr) }
        lock.lock(); tasks[ObjectIdentifier(lr)] = t; lock.unlock()
        return true
    }
    func resourceLoader(_ rl: AVAssetResourceLoader, didCancel lr: AVAssetResourceLoadingRequest) {
        lock.lock(); tasks[ObjectIdentifier(lr)]?.cancel(); tasks[ObjectIdentifier(lr)] = nil; lock.unlock()
    }

    private func serve(_ lr: AVAssetResourceLoadingRequest) async {
        if let info = lr.contentInformationRequest {
            info.contentType = fmt.mime.contains("audio") ? "com.apple.m4a-audio" : "public.mpeg-4"
            info.contentLength = Int64(fmt.length)
            info.isByteRangeAccessSupported = true
        }
        if let dr = lr.dataRequest {
            var offset = dr.requestedOffset
            let end = min(dr.requestedOffset + Int64(dr.requestedLength), Int64(fmt.length))
            while offset < end {
                if Task.isCancelled { return }
                let last = min(end, offset + 1_048_576) - 1
                guard let data = await chunk(offset, last), !data.isEmpty else {
                    lr.finishLoading(with: URLError(.badServerResponse)); return
                }
                dr.respond(with: data)
                offset += Int64(data.count)
            }
        }
        lr.finishLoading()
    }

    private func chunk(_ a: Int64, _ b: Int64) async -> Data? {
        var r = URLRequest(url: fmt.url); r.timeoutInterval = 20
        r.setValue("bytes=\(a)-\(b)", forHTTPHeaderField: "Range")
        r.setValue(fmt.ua, forHTTPHeaderField: "User-Agent")
        guard let (d, resp) = try? await URLSession.shared.data(for: r), let h = resp as? HTTPURLResponse else { return nil }
        if h.statusCode == 206 { return d }
        if h.statusCode == 200, d.count > Int(a) { return d.subdata(in: Int(a)..<min(d.count, Int(b) + 1)) }
        return nil
    }
}
