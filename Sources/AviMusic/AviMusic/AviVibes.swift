import SwiftUI

// Home vibes: short repertoire-led playlists, from the site's home-vibes.js (v226). Each vibe is a list of (artist, title) seeds.
// Tapping a vibe resolves every seed by search and plays only seeds that verify (title found in the result and the artist
// named in the result's artist or title). Seeds that do not verify are skipped, never replaced by a different song.
struct AviVibe: Identifiable {
    var id: String { name }
    let name: String
    let desc: String
    let songs: [(String, String)]
}

enum AviVibes {
    static let all: [AviVibe] = [
        AviVibe(name: "מזרחי דיכאון", desc: "שירי נשמה ומזרחית כבדה", songs: [("אבי ביטר", "חבר ואח"), ("זהבה בן", "טיפת מזל"), ("שריף", "ממשיכה לבד"), ("עופר לוי", "יום הרווקים"), ("זוהר ארגוב", "בדד"), ("אייל גולן", "צליל מיתר")]),
        AviVibe(name: "מזרחי שמח", desc: "קצב לריקודים ולשמחה", songs: [("משה פרץ", "קרמלה"), ("פאר טסי", "מה נשאר לך"), ("עומר אדם", "שני משוגעים"), ("סטטיק ובן אל", "סלסולים"), ("פאר טסי", "דרך השלום"), ("משה פרץ", "זיקוקים")]),
        AviVibe(name: "מזרחי טורקי", desc: "ערבסק והשפעה טורקית", songs: [("זהבה בן", "טיפת מזל"), ("עופר לוי", "יום הרווקים"), ("זוהר ארגוב", "בדד"), ("אבי ביטר", "חבר ואח"), ("שריף", "ממשיכה לבד"), ("עופר לוי", "לא יכול בלעדיה")]),
        AviVibe(name: "פופ שמח", desc: "קצב ישראלי וצבע", songs: [("סטטיק ובן אל", "סלסולים"), ("נועה קירל", "פאוץ"), ("עומר אדם", "שני משוגעים"), ("סטטיק ובן אל", "כביש החוף"), ("עדן חסון", "שמישהו יעצור אותי"), ("משה פרץ", "קרמלה")]),
        AviVibe(name: "אהבה", desc: "שירים לשניים", songs: [("אייל גולן", "צליל מיתר"), ("עידן רייכל", "ממעמקים"), ("ישי לוי", "ריקוד רומנטי"), ("חיים משה", "אהבת חיי"), ("בועז שרעבי", "לתת"), ("שלמה ארצי", "האהבה הישנה")]),
        AviVibe(name: "שקט של ערב", desc: "שירים לנשום איתם", songs: [("שלמה ארצי", "ירח"), ("אריק איינשטיין", "סע לאט"), ("אריק איינשטיין", "עטור מצחך"), ("עידן רייכל", "ממעמקים"), ("בועז שרעבי", "לתת"), ("שלמה ארצי", "האהבה הישנה")]),
        AviVibe(name: "געגוע", desc: "זיכרונות ושירים מהלב", songs: [("אריק איינשטיין", "עוף גוזל"), ("שלמה ארצי", "האהבה הישנה"), ("אריק איינשטיין", "עטור מצחך"), ("אייל גולן", "צליל מיתר"), ("חיים משה", "אהבת חיי"), ("עידן רייכל", "ממעמקים")]),
        AviVibe(name: "מסיבה", desc: "לעלות את הקצב", songs: [("סטטיק ובן אל", "סלסולים"), ("משה פרץ", "קרמלה"), ("פאר טסי", "דרך השלום"), ("סטטיק ובן אל", "כביש החוף"), ("עומר אדם", "שני משוגעים"), ("נועה קירל", "פאוץ")]),
        AviVibe(name: "נסיעה", desc: "שירים לדרך", songs: [("אריק איינשטיין", "סע לאט"), ("פאר טסי", "דרך השלום"), ("סטטיק ובן אל", "כביש החוף"), ("אריק איינשטיין", "אני ואתה"), ("משה פרץ", "קרמלה"), ("עומר אדם", "שני משוגעים")]),
        AviVibe(name: "שבת", desc: "שירים של נשמה ומנוחה", songs: [("ישי ריבו", "סיבת הסיבות"), ("יובל טייב", "מחרוזת הבדלה"), ("משה חבושה", "אל בעניי"), ("ציון יחזקאל", "אל גליל"), ("יחיאל נהרי", "אל בעניי הבט"), ("עופר לוי", "פיוטי סליחות")]),
        AviVibe(name: "נוסטלגיה מזרחית", desc: "קלאסיקות של נשמה", songs: [("זוהר ארגוב", "הפרח בגני"), ("חיים משה", "אהבת חיי"), ("זוהר ארגוב", "בדד"), ("זהבה בן", "טיפת מזל"), ("בועז שרעבי", "לתת"), ("עופר לוי", "יום הרווקים")]),
        AviVibe(name: "ארץ ישראל", desc: "קלאסיקות של הזמר העברי", songs: [("אריק איינשטיין", "אני ואתה"), ("אריק איינשטיין", "עטור מצחך"), ("אריק איינשטיין", "עוף גוזל"), ("אריק איינשטיין", "סע לאט"), ("שלמה ארצי", "ירח"), ("שלמה ארצי", "האהבה הישנה")]),    ]

    static func resolve(_ v: AviVibe) async -> [AviTrack] {
        await withTaskGroup(of: (Int, AviTrack?).self) { g in
            for (i, s) in v.songs.enumerated() {
                g.addTask {
                    let wantT = AviAPI.norm(s.1), wantA = AviAPI.norm(s.0)
                    let r = await AviAPI.search("\(s.0) \(s.1)")
                    let hit = r.first { t in
                        let nt = AviAPI.norm(t.title), na = AviAPI.norm(t.artist)
                        return !wantT.isEmpty && nt.contains(wantT) && (na.contains(wantA) || nt.contains(wantA))
                    }
                    return (i, hit)
                }
            }
            var out: [(Int, AviTrack)] = []
            for await (i, t) in g { if let t { out.append((i, t)) } }
            var seen = Set<String>()
            return out.sorted { $0.0 < $1.0 }.map { $0.1 }.filter { seen.insert($0.id).inserted }
        }
    }
}

struct AviVibesSection: View {
    @EnvironmentObject var m: AviModel
    @State private var busy: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("אווירות").font(.title3.bold()).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(AviVibes.all) { v in
                        Button {
                            guard busy == nil else { return }
                            busy = v.name
                            Task {
                                let list = await AviVibes.resolve(v)
                                busy = nil
                                if let first = list.first { m.play(first, in: list.count > 1 ? list : nil) }
                                else { m.flash("לא נמצאו שירים מאומתים לאווירה") }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(v.name).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                Text(v.desc).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                                if busy == v.name { ProgressView().tint(.white) }
                            }
                            .padding(12).frame(width: 150, height: 96, alignment: .topLeading)
                            .background(LinearGradient(colors: [aviRed, Color(hex: 0xFF7A59)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 16)
            }
        }
    }
}
