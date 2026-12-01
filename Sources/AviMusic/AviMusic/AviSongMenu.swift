import SwiftUI

// G45: one "..." menu for every song (player and song rows), in Apple Music's order (OBSERVED in the 19:39/19:42 videos):
// icon row (library star, share), add to playlist, create station, go to album, go to artist, play next, add to end of queue,
// then ours: lyrics (player only), sleep timer (player only). No credits / "less suggestions": no data source. Uncompiled.

struct AviSongMenu<MenuLabel: View>: View {
    @EnvironmentObject var m: AviModel
    let t: AviTrack
    var showExtras = false                 // lyrics + sleep timer (player menu)
    var onLyrics: (() -> Void)? = nil
    @ViewBuilder var label: () -> MenuLabel
    @State private var dest: AviDest?
    @State private var addSheet = false
    @State private var credits = false

    var body: some View {
        Menu {
            ControlGroup {
                Button { m.toggleLike(t) } label: { Label(m.isLiked(t) ? "הסר מהספריה" : "הוסף לספריה", systemImage: m.isLiked(t) ? "star.slash" : "star") }
                ShareLink(item: URL(string: "https://music.youtube.com/watch?v=\(t.id)")!, subject: Text(t.title), message: Text("\(t.title) · \(t.artist)")) { Label("שיתוף", systemImage: "square.and.arrow.up") }
            }
            Button { addSheet = true } label: { Label("הוספה לפלייליסט", systemImage: "music.note.list") }
            Button { m.station(from: t); m.flash("מתחילה תחנה מהשיר") } label: { Label("יצירת תחנה", systemImage: "dot.radiowaves.left.and.right") }
            Button { Task { if let a = await AviNav.album(for: t) { dest = .album(a) } else { m.flash("לא נמצא אלבום מדויק לשיר") } } } label: { Label("מעבר לאלבום", systemImage: "square.stack") }
            Button { Task { if let a = await AviNav.artist(for: t) { dest = .artist(a) } else { m.flash("לא נמצא אומן מדויק") } } } label: { Text("מעבר לאומן"); Text(t.artist); Image(systemName: "music.mic") }   // G57: artist name as subtitle (ESTIMATE: two Texts render as title + subtitle in a Menu). The album name is not known without a lookup.
            Button { credits = true } label: { Label("הצגת קרדיטים", systemImage: "info.circle") }   // v4 order: credits right after artist
            Button { m.playNext(t) } label: { Label("נגן הבא", systemImage: "text.insert") }
            Button { m.addToEnd(t) } label: { Label("הוסף לסוף התור", systemImage: "text.badge.plus") }
            if showExtras {
                if let onLyrics { Button { onLyrics() } label: { Label("מילים", systemImage: "quote.bubble") } }
                Menu {
                    ForEach([15, 30, 60], id: \.self) { mins in Button("\(mins) דקות") { m.setSleep(minutes: mins) } }
                    if m.sleepAt != nil { Button("בטל טיימר", role: .destructive) { m.setSleep(minutes: nil) } }
                } label: { Label("טיימר שינה", systemImage: m.sleepAt == nil ? "moon" : "moon.fill") }
            }
            if m.isLiked(t) {
                Button(role: .destructive) { m.toggleLike(t) } label: { Label("הסרה מהספרייה", systemImage: "trash") }
            }
            Button { AviTaste.mute(t.artist); m.flash("נציע פחות מ\(t.artist)") } label: { Label("פחות הצעות", systemImage: "hand.thumbsdown") }   // v4: last
        } label: { label() }
        .alert("קרדיטים", isPresented: $credits) { Button("סגור", role: .cancel) {} } message: { Text("\(t.title)\n\(t.artist)") }   // we only have title + artist (no label/writers source)
        .sheet(item: $dest) { AviDestSheet(d: $0) }
        .sheet(isPresented: $addSheet) { AviAddToPlaylistSheet(t: t).presentationDetents([.medium, .large]) }
    }
}

/// "הוספה לפלייליסט" sheet: search field, "new playlist", the user's playlists (OBSERVED in the 19:42 video).
struct AviAddToPlaylistSheet: View {
    @EnvironmentObject var m: AviModel
    @Environment(\.dismiss) private var dismiss
    let t: AviTrack
    @State private var q = ""
    @State private var newPL = false
    @State private var plName = ""
    var body: some View {
        NavigationStack {
            List {
                Button { newPL = true } label: { Label("פלייליסט חדש", systemImage: "plus").foregroundStyle(aviRed) }
                ForEach(m.lib.playlists.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }) { p in
                    Button { m.add(t, toPlaylist: p.id); dismiss() } label: { Text(p.name).foregroundStyle(.primary) }
                }
            }
            .listStyle(.plain)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "חיפוש פלייליסטים")
            .navigationTitle("הוספה לפלייליסט").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("ביטול") { dismiss() }.tint(aviRed) } }
            .alert("פלייליסט חדש", isPresented: $newPL) {
                TextField("שם", text: $plName)
                Button("צור והוסף") {
                    let n = plName.trimmingCharacters(in: .whitespaces)
                    if !n.isEmpty { m.add(t, toPlaylist: m.createPlaylist(n)); dismiss() }
                    plName = ""
                }
                Button("ביטול", role: .cancel) { plName = "" }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
