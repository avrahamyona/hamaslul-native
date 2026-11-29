import SwiftUI

struct TilesView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(Store.groups.enumerated()), id: \.offset) { i, group in
                    let (name, areas) = group
                    VStack(spacing: 4) {
                        Text(name).font(.system(size: 14, weight: .bold)).foregroundStyle(T.ink)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Text("\(store.openCount(dayKey: Store.todayKey, areas: areas))")
                            .font(.system(size: 24, weight: .bold)).foregroundStyle(T.ink)
                        Text("פתוחות היום").font(.caption2).foregroundStyle(T.mut)
                        Text(areas.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(T.mut)
                            .multilineTextAlignment(.center)
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 128, maxHeight: 128)
                    .padding(.horizontal, 8)
                    .background(T.tileColors[i % T.tileColors.count])
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg)
        .dismissKeyboardOnTap()
    }
}
