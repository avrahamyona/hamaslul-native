import SwiftUI

// G41: starred artists and albums (library = ONLY what he stars; user 17:24). Songs use the existing m.lib.liked.
// Separate UserDefaults store so AviLibrary's Codable/sync is untouched. NOT synced to the website, only on this device. Uncompiled.
struct AviStarArtist: Codable, Hashable, Identifiable { var id: String; var name: String; var avatar: String? }
struct AviStarAlbum: Codable, Hashable, Identifiable { var id: String; var title: String; var thumb: String?; var artistName: String; var year: String; var kind: String }

@MainActor final class AviStarStore: ObservableObject {
    static let shared = AviStarStore()
    @Published private(set) var artists: [AviStarArtist] = []
    @Published private(set) var albums: [AviStarAlbum] = []
    private init() {
        if let d = UserDefaults.standard.data(forKey: "aviStarArtists"), let v = try? JSONDecoder().decode([AviStarArtist].self, from: d) { artists = v }
        if let d = UserDefaults.standard.data(forKey: "aviStarAlbums"), let v = try? JSONDecoder().decode([AviStarAlbum].self, from: d) { albums = v }
    }
    func isStarred(_ a: AviArtist) -> Bool { artists.contains { $0.id == a.id } }
    func isStarred(_ a: AviAlbumRef) -> Bool { albums.contains { $0.id == a.id } }
    func toggle(_ a: AviArtist) {
        if let i = artists.firstIndex(where: { $0.id == a.id }) { artists.remove(at: i) }
        else { artists.insert(AviStarArtist(id: a.id, name: a.name, avatar: a.avatar?.absoluteString), at: 0) }
        save()
    }
    func toggle(_ a: AviAlbumRef) {
        if let i = albums.firstIndex(where: { $0.id == a.id }) { albums.remove(at: i) }
        else { albums.insert(AviStarAlbum(id: a.id, title: a.title, thumb: a.thumb?.absoluteString, artistName: a.artistName, year: a.year, kind: a.kind), at: 0) }
        save()
    }
    var artistValues: [AviArtist] { artists.map { AviArtist(id: $0.id, name: $0.name, avatar: $0.avatar.flatMap(URL.init(string:))) } }
    var albumValues: [AviAlbumRef] { albums.map { AviAlbumRef(id: $0.id, title: $0.title, thumb: $0.thumb.flatMap(URL.init(string:)), artistName: $0.artistName, year: $0.year, kind: $0.kind) } }
    private func save() {
        if let d = try? JSONEncoder().encode(artists) { UserDefaults.standard.set(d, forKey: "aviStarArtists") }
        if let d = try? JSONEncoder().encode(albums) { UserDefaults.standard.set(d, forKey: "aviStarAlbums") }
    }
}

struct AviStarButton: View {
    let on: Bool; var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: on ? "star.fill" : "star").font(.system(size: 20, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(.plain)
    }
}
