import ComposableArchitecture
import SwiftUI

/// The site's collections.
struct CollectionsView: View {
    let store: StoreOf<CollectionsFeature>

    @Environment(\.openRoute) private var openRoute

    private static let picture = CGSize(width: 410, height: 231)

    var body: some View {
        LoadedView(state: store.collections) {
            store.send(.reload)
        } content: { collections in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.picture.width), spacing: Metrics.gap, alignment: .top)], spacing: Metrics.gridGap) {
                    ForEach(collections) { collection in
                        Button {
                            openRoute(.collection(collection))
                        } label: {
                            SiteImage(url: collection.poster, size: Self.picture)
                                .clipShape(.rect(cornerRadius: Metrics.corner))
                                .hoverEffect(.highlight)
                            Text(verbatim: collection.count.map { "\(collection.name) · \($0)" } ?? collection.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(width: Self.picture.width)
                        }
                        .buttonStyle(.borderless)
                        .onAppear {
                            if store.paginationState == .idle, collections.suffix(8).contains(where: { $0.id == collection.id }) { store.send(.loadMore) }
                        }
                    }
                }
                // Clear of the section's name at the top left.
                .padding(.top, 50)
                NextPageFooter(pagination: store.paginationState) { store.send(.loadMore) }
                    .padding(.top, Metrics.rowGap)
            }
            .scrollClipDisabled()
        }
        .onAppear { store.send(.onAppear) }
    }
}
