import SwiftUI

// G9 FINAL (user-approved mock 1.12): the share and join sheets from preview-share-3.
// Codec lives in AviShare.swift (avi19, byte-compatible with the site; KAT in share-code-kat.txt).
// Same texts as the approved mock. Join never overwrites an existing playlist - numbered name.

struct AviShareSheet: View {
    let name: String
    let tracks: [AviTrack]
    @State private var copied = false
    private var code: String { AviShare.encodePlaylist(name: name, tracks: tracks) ?? "" }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("שיתוף פלייליסט").font(.title2.bold())
                    Text("כל מי שיש לו את הקוד יכול להוסיף את הפלייליסט אליו.").font(.callout).foregroundStyle(.secondary)
                    ScrollView(.vertical) {
                        Text(code.isEmpty ? "לא ניתן לייצר קוד לפלייליסט הזה" : code)
                            .font(.caption.monospaced())
                            .foregroundStyle(code.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(maxHeight: 180)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Button {
                        UIPasteboard.general.string = code
                        copied = true
                        Task { try? await Task.sleep(nanoseconds: 1_800_000_000); copied = false }
                    } label: {
                        Text(copied ? "הקוד הועתק" : "העתקת הקוד").font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(aviRed).clipShape(Capsule())
                    }.disabled(code.isEmpty)
                    Text("אחרי ההעתקה אפשר לשלוח את הקוד בכל אפליקציה.").font(.callout).foregroundStyle(.secondary)
                }.padding(20)
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct AviJoinSheet: View {
    @EnvironmentObject var m: AviModel
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var error = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("הצטרפות לפלייליסט עם קוד").font(.title2.bold())
                    Text("הדבק קוד AVI1 שקיבלת. הפלייליסט יתווסף לספרייה שלך.").font(.callout).foregroundStyle(.secondary)
                    TextField("הדבק את הקוד כאן", text: $code, axis: .vertical)
                        .lineLimit(3...6)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(12)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Button("הצטרף") { join() }
                        .font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(aviRed).clipShape(Capsule())
                        .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if !error.isEmpty { Text(error).font(.callout).foregroundStyle(aviRed) }
                    Text("רשימה קיימת באותו שם לא נדרסת; מתווסף מספור אוטומטי.").font(.callout).foregroundStyle(.secondary)
                }.padding(20)
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
    private func join() {
        guard let (name, tracks) = AviShare.decodePlaylist(code) else {
            error = "הקוד לא תקין. ודא שהועתק קוד AVI1 מלא."
            return
        }
        let final = AviShare.uniqueName(name, existing: m.lib.playlists.map { $0.name })
        let pid = m.createPlaylist(final)
        if let i = m.lib.playlists.firstIndex(where: { $0.id == pid }) { m.lib.playlists[i].tracks = tracks }
        m.flash("נוסף הפלייליסט: \(final)")
        dismiss()
    }
}
