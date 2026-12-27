import SwiftUI

/// A line of a list: the poster, the name with a note under it, and what's at the right.
struct MediaRow<Trailing: View>: View {
    let title: String
    let detail: String
    /// nil: a list without posters.
    var poster: String?
    let action: () -> Void
    @ViewBuilder let trailing: Trailing

    var body: some View {
        Button(action: action) {
            HStack(spacing: 28) {
                if let poster {
                    SiteImage(url: poster, size: CGSize(width: 80, height: 120))
                        .clipShape(.rect(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: title)
                        .font(.callout.weight(.semibold))
                    if !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 40)
                HStack(spacing: 20) { trailing }
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
        .buttonStyle(.card)
    }
}

/// A list of lines under their headings, narrower than the screen: a line across a whole television is hard to follow.
struct MediaList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) { content }
                .frame(maxWidth: 1300)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 60)
        }
        .scrollClipDisabled()
    }
}

struct MediaListHeading: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.headline)
            .padding(.top, 30)
    }
}
