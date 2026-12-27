import ComposableArchitecture
import Kingfisher
import SwiftUI

struct HomeView: View {
    @State private var store = Store(initialState: HomeFeature.State()) { HomeFeature() }

    var body: some View {
        Group {
            if let categories = store.categories.data {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 50) {
                        ForEach(categories) { PosterRow(category: $0) }
                    }
                }
                .scrollClipDisabled()
            } else if let error = store.categories.error {
                ContentUnavailableView {
                    Label("Не удалось загрузить", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error.kpMessage)
                } actions: {
                    Button("Повторить") { store.send(.reload) }
                }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { store.send(.onAppear) }
    }
}

private struct PosterRow: View {
    let category: Category

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(category.title)
                .font(.headline)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(category.movies) { PosterCard(movie: $0) }
                }
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }
}

private struct PosterCard: View {
    let movie: MovieSimple

    private static let size = CGSize(width: 240, height: 360)

    var body: some View {
        // The title's page comes with the next step; until then a poster only takes the focus.
        Button {} label: {
            KFImage(movie.poster.flatMap { URL(string: $0) })
                .resizable()
                .placeholder { Color.gray.opacity(0.3) }
                .scaledToFill()
                .frame(width: Self.size.width, height: Self.size.height)
                .clipped()
            Text(movie.name ?? "")
                .font(.caption)
                .lineLimit(2)
                .frame(width: Self.size.width)
        }
        .buttonStyle(.borderless)
    }
}
