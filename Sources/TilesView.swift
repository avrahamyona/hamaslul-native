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
                        Text("\(store.openCount(dayKey: Store.todayKey, areas: areas))")
                            .font(.system(size: 24, weight: .bold)).foregroundStyle(T.ink)
                        Text("פתוחות היום").font(.caption2).foregroundStyle(T.mut)
                        Text(areas.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(T.mut)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14).padding(.horizontal, 8)
                    .background(T.tileColors[i % T.tileColors.count])
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
        }
        .scrollIndicators(.hidden)
        .background(T.bg)
    }
}
