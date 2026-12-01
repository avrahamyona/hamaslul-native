import SwiftUI

// Import a public or unlisted YouTube playlist by link. Same route and rules as the site's playlist-import.js (v147+):
// the worker's /playlist/<id> returns the whole list; nothing is saved unless the response is complete; an existing
// playlist is never overwritten (a numbered name is used instead).
enum AviImport {
    enum Failure: LocalizedError {
        case msg(String)
        var errorDescription: String? { if case .msg(let s) = self { return s }; return nil }
    }
    static func playlistId(_ value: String) throws -> String {
        guard let u = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme == "https",
              let host = u.host?.lowercased(),
              ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"].contains(host),
              let id = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "list" })?.value
        else { throw Failure.msg("הדבק קישור מלא לפלייליסט ביוטיוב") }
        let ok = id.count >= 10 && id.count <= 100 && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        if !ok || id.hasPrefix("RD") || id.hasPrefix("WL") || id.hasPrefix("LL") {
            throw Failure.msg("נדרש פלייליסט רגיל, לא מיקס אוטומטי או רשימה פרטית")
        }
        return id
    }
    static func fetch(_ id: String) async throws -> (title: String, tracks: [AviTrack], skipped: Int) {
        var last: Error = Failure.msg("לא ניתן לקרוא את הפלייליסט. בדוק שהוא ציבורי או לא רשום")
        for host in AviWorkers.hosts {
            guard let u = URL(string: host + "/playlist/" + id) else { continue }
            var r = URLRequest(url: u, timeoutInterval: 90)
            r.setValue("application/json", forHTTPHeaderField: "Accept")
            do {
                let (d, resp) = try await URLSession.shared.data(for: r)
                guard (resp as? HTTPURLResponse)?.statusCode == 200,
                      let j = try JSONSerialization.jsonObject(with: d) as? [String: Any],
                      (j["playlistId"] as? String) == id, (j["complete"] as? Bool) == true,
                      let rows = j["tracks"] as? [[String: Any]] else { last = Failure.msg("הייבוא לא הושלם. לא נשמרה רשימה חלקית."); continue }
                let tracks: [AviTrack] = rows.compactMap { t in
                    guard let vid = t["id"] as? String, vid.count == 11, let title = t["title"] as? String, !title.isEmpty else { return nil }
                    return AviTrack(id: vid, title: title, artist: (t["artist"] as? String) ?? "", dur: (t["dur"] as? Int) ?? 0)
                }
                if tracks.isEmpty { throw Failure.msg("אין שירים זמינים לייבוא ברשימה הזו.") }
                // skipped = items the server dropped (unplayable or untitled) + rows this app dropped (bad id or no title).
                let skipped = ((j["skipped"] as? Int) ?? 0) + (rows.count - tracks.count)
                return ((j["title"] as? String) ?? "פלייליסט מיוטיוב", tracks, skipped)
            } catch let f as Failure { throw f } catch { last = error }
        }
        throw last
    }
}

struct AviImportView: View {
    @EnvironmentObject var m: AviModel
    @State private var link = ""
    @State private var busy = false
    @State private var status = ""
    var body: some View {
        Form {
            Section {
                Text("הדבק קישור לפלייליסט יוטיוב ציבורי או לא רשום. השירים יישמרו בספרייה כפלייליסט חדש.")
                    .font(.footnote).foregroundStyle(.secondary)
                TextField("קישור לפלייליסט", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                Button(busy ? "קורא את כל השירים…" : "ייבוא") { run() }.disabled(busy || link.isEmpty).tint(aviRed)
            }
            if !status.isEmpty { Section { Text(status) } }
        }
        .navigationTitle("ייבוא פלייליסט")
    }
    private func run() {
        busy = true; status = ""
        Task {
            do {
                let id = try AviImport.playlistId(link)
                let r = try await AviImport.fetch(id)
                var name = String(r.title.trimmingCharacters(in: .whitespaces).prefix(160)); if name.isEmpty { name = "פלייליסט מיוטיוב" }
                let base = name; var n = 2
                while m.lib.playlists.contains(where: { $0.name == name }) { name = "\(base) (\(n))"; n += 1 }
                let pid = m.createPlaylist(name)
                if let i = m.lib.playlists.firstIndex(where: { $0.id == pid }) { m.lib.playlists[i].tracks = r.tracks }
                // Counts are what the server read. The source playlist's own total is never known
                // (the worker stops paginating without comparing to YouTube's declared count), so say so.
                status = "נוסף: \(name). נקראו \(r.tracks.count + r.skipped) פריטים, נשמרו \(r.tracks.count)"
                    + (r.skipped > 0 ? ", \(r.skipped) דולגו (לא ניתנים להשמעה או בלי שם)" : "")
                    + ". סך הפריטים במקור אינו ידוע, ייתכן שלא כולם נקראו."
                link = ""
            } catch { status = error.localizedDescription }
            busy = false
        }
    }
}
