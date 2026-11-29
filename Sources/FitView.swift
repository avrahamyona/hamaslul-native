import SwiftUI

struct FitView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ScrollView {
            Card {
                SectionTitle(text: "הדרך לגיבוש")
                HStack {
                    Text("ריצת 3 ק״מ, שיא נוכחי").foregroundStyle(T.ink)
                    Spacer()
                    TextField("14:10", text: bind(store, \.gibush.best))
                        .multilineTextAlignment(.center)
                        .frame(width: 84).fieldStyle()
                }
                HStack {
                    Text("יעד").foregroundStyle(T.ink)
                    Spacer()
                    TextField("12:30", text: bind(store, \.gibush.goal))
                        .multilineTextAlignment(.center)
                        .frame(width: 84).fieldStyle()
                }
                HStack {
                    Text("אימונים השבוע: \(store.state.gibush.week) מתוך \(store.state.gibush.goalWeek)")
                        .foregroundStyle(T.ink)
                    Spacer()
                    StepperButton(label: "-") {
                        store.state.gibush.week = max(0, store.state.gibush.week - 1)
                    }
                    StepperButton(label: "+") {
                        store.state.gibush.week += 1
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(T.line).frame(height: 10)
                        Capsule().fill(T.blue)
                            .frame(width: geo.size.width * min(1, Double(store.state.gibush.week) / Double(max(1, store.state.gibush.goalWeek))), height: 10)
                            .animation(.easeInOut(duration: 0.5), value: store.state.gibush.week)
                    }
                }
                .frame(height: 10)
            }
            .padding(.top, 14)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg)
        .dismissKeyboardOnTap()
    }
}
