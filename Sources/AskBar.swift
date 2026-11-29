import SwiftUI

struct AskBar: View {
    @EnvironmentObject var store: Store
    @State private var query = ""
    @State private var answer: [String] = []
    @State private var showAnswer = false
    @State private var hideWork: DispatchWorkItem?

    // Free, no-backend route to Instinct: WhatsApp click-to-chat, question prefilled.
    private static let instinctWaURL = "https://wa.me/16508702892?text="

    private func flash(_ lines: [String]) {
        answer = lines
        showAnswer = true
        hideWork?.cancel()
        let w = DispatchWorkItem { showAnswer = false }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: w)
    }

    private func ask() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        query = ""
        if q.hasPrefix("הוסף ") {
            let title = String(q.dropFirst(5))
            store.addTask(title: title, area: "לימודים", time: "")
            flash(["נוסף להיום: " + title])
            return
        }
        // Everything else goes to Instinct on WhatsApp, prefilled.
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        if let url = URL(string: AskBar.instinctWaURL + encoded) {
            hideKeyboard()
            UIApplication.shared.open(url)
        } else {
            flash(["לא הצלחתי לפתוח את וואטסאפ."])
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            if showAnswer {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(answer, id: \.self) { line in
                        Text(line).font(.callout).foregroundStyle(T.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(14)
                .background(T.card)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: T.ink.opacity(0.25), radius: 15, y: 8)
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { showAnswer = false }
            }
            HStack(spacing: 8) {
                TextField("שאל את חיים שלי", text: $query)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.white)
                    .tint(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .submitLabel(.send)
                    .onSubmit(ask)
                Button("שאל", action: ask)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .background(T.blue)
                    .clipShape(Capsule())
            }
            .padding(6)
            .background(T.ink)
            .clipShape(Capsule())
            .shadow(color: T.ink.opacity(0.3), radius: 12, y: 8)
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 6)
        .animation(.easeInOut(duration: 0.25), value: showAnswer)
    }
}
