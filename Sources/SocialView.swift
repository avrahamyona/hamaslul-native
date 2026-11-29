import SwiftUI

struct SocialView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ScrollView {
            Card {
                SectionTitle(text: "סושיאל עלה הדס")
                Text("שיעור ← קטעים קצרים ← פרסום").foregroundStyle(T.mut).font(.callout)
                HStack {
                    Text("מוכנים לאישור").foregroundStyle(T.ink)
                    Spacer()
                    StepperButton(label: "-") {
                        store.state.social.ready = max(0, store.state.social.ready - 1)
                    }
                    Text("\(store.state.social.ready)")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(T.ink)
                        .frame(minWidth: 28)
                    StepperButton(label: "+") { store.state.social.ready += 1 }
                }
                HStack {
                    Text("בעריכה").foregroundStyle(T.ink)
                    Spacer()
                    StepperButton(label: "-") {
                        store.state.social.edit = max(0, store.state.social.edit - 1)
                    }
                    Text("\(store.state.social.edit)")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(T.ink)
                        .frame(minWidth: 28)
                    StepperButton(label: "+") { store.state.social.edit += 1 }
                }
            }
            .padding(.top, 14)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg)
        .dismissKeyboardOnTap()
    }
}
