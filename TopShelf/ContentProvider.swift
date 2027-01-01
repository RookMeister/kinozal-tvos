import TVServices

/// «Продолжить просмотр» on the Apple TV's Home Screen, while КиноЗал in its top row is in focus. It shows what the app
/// left (see `TopShelfList`) and asks the site for nothing but the posters.
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping ((any TVTopShelfContent)?) -> Void) {
        let items = TopShelfList.read().map { item in
            let shown = TVTopShelfSectionedItem(identifier: item.id)
            shown.title = item.title
            shown.imageShape = .poster
            if let progress = item.progress { shown.playbackProgress = progress }
            if let poster = item.poster.flatMap({ URL(string: $0) }) {
                shown.setImageURL(poster, for: .screenScale1x)
                shown.setImageURL(poster, for: .screenScale2x)
            }
            shown.displayAction = item.link(plays: false).map { TVTopShelfAction(url: $0) }
            shown.playAction = item.link(plays: true).map { TVTopShelfAction(url: $0) }
            return shown
        }
        guard !items.isEmpty else { return completionHandler(nil) }
        let row = TVTopShelfItemCollection(items: items)
        row.title = "Продолжить просмотр"
        completionHandler(TVTopShelfSectionedContent(sections: [row]))
    }
}
