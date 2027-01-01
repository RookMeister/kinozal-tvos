import Dependencies
import Foundation
import Kingfisher
import Network
import UIKit

/// The pictures over the timeline while it's scrubbed: the site's (see `WebVTTParser`), as on the Mac. tvOS' own player
/// takes them only from an I-frame playlist, and that only by http: a little server inside the app makes it of them. It's
/// heard by this Apple TV alone, and makes a picture when the player asks for it.
actor ScrubPreviews {
    private struct Piece {
        let url: URL
        let frame: CGRect
        /// Milliseconds.
        let start: Int
        let duration: Int
    }

    /// The site's pictures are small: larger, the encoder spoils them less.
    private static let scale = 2.0

    private let pieces: [Piece]
    private let movie: PreviewMovie
    private let header: PreviewMovie.Header
    private let queue = DispatchQueue(label: "scrubPreviews")
    private var listener: NWListener?
    private var port: NWEndpoint.Port?
    private var isStopped = false
    private var sprites: [URL: Task<CGImage?, Never>] = [:]
    private var fragments: [Int: Data] = [:]

    /// Ready to be scrubbed through; nil without pictures. They're not waited for long: the film matters more.
    static func open(path: String) async -> ScrubPreviews? {
        @Dependency(\.movieDetailsRepository) var repository
        let found = await withTaskGroup(of: WebVTT?.self) { [repository] group in
            group.addTask { try? await repository.getMovieThumbnails(path: path) }
            group.addTask {
                try? await Task.sleep(for: .seconds(3))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard !Task.isCancelled, let found, let previews = ScrubPreviews(found) else { return nil }
        guard await previews.listen() else { return nil }
        return previews
    }

    private init?(_ vtt: WebVTT) {
        let cues = vtt.cues.filter { $0.frame != nil && $0.imageUrl != nil }.sorted { $0.timing.start < $1.timing.start }
        var pieces: [Piece] = []
        for (index, cue) in cues.enumerated() {
            guard let frame = cue.frame, let url = cue.imageUrl.flatMap({ URL(string: $0) }) else { continue }
            // One after another from the very start: the playlist knows only how long each is on.
            let start = pieces.last.map { $0.start + $0.duration } ?? 0
            let end = index + 1 < cues.count ? cues[index + 1].timing.start : cue.timing.end
            if end > start { pieces.append(Piece(url: url, frame: frame, start: start, duration: end - start)) }
        }
        guard let size = pieces.first?.frame.size, size.width > 0, size.height > 0, size.width <= 1000, size.height <= 1000,
              let movie = PreviewMovie(width: Int(size.width * Self.scale), height: Int(size.height * Self.scale)), let header = movie.header
        else { return nil }
        (self.pieces, self.movie, self.header) = (pieces, movie, header)
    }

    /// The line of the main playlist; nil when the server isn't there.
    var playlistLine: String? {
        port.map { "#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=200000,CODECS=\"\(header.codec)\",RESOLUTION=\(movie.width)x\(movie.height),URI=\"\(address($0, "previews.m3u8"))\"" }
    }

    func stop() {
        isStopped = true
        listener?.cancel()
        listener = nil
        for sprite in sprites.values { sprite.cancel() }
    }

    // MARK: Server

    private func address(_ port: NWEndpoint.Port, _ name: String) -> String { "http://127.0.0.1:\(port.rawValue)/\(name)" }

    private func listen() async -> Bool {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        // Again after the app was suspended: the player already knows the port.
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port ?? .any)
        guard !isStopped, let listener = try? NWListener(using: parameters) else { return false }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            Task { await self?.serve(connection) }
        }
        let states = AsyncStream<NWListener.State> { states in
            listener.stateUpdateHandler = { state in
                states.yield(state)
                if case .cancelled = state { states.finish() }
            }
        }
        listener.start(queue: queue)
        for await state in states {
            switch state {
            case .ready:
                port = listener.port
                Task { [weak self] in
                    for await state in states {
                        if case .failed = state { await self?.listenAgain() }
                    }
                }
                return port != nil
            case .failed, .cancelled:
                listener.cancel()
                return false
            default:
                break
            }
        }
        return false
    }

    private func listenAgain() async {
        listener?.cancel()
        listener = nil
        try? await Task.sleep(for: .seconds(1))
        _ = await listen()
    }

    private func serve(_ connection: NWConnection) async {
        connection.start(queue: queue)
        defer { connection.cancel() }
        var request = Data()
        while request.range(of: Data("\r\n\r\n".utf8)) == nil {
            guard request.count < 16384, let more = await Self.receive(connection) else { return }
            request += more
        }
        // «GET /12.mp4 HTTP/1.1».
        let line = String(decoding: request.prefix { $0 != 13 }, as: UTF8.self).split(separator: " ")
        guard line.count >= 2 else { return }
        let answer = await answer(String(line[1].drop { $0 == "/" }))
        let head = """
        HTTP/1.1 \(answer == nil ? "404 Not Found" : "200 OK")\r
        Content-Type: \(answer?.type ?? "text/plain")\r
        Content-Length: \(answer?.data.count ?? 0)\r
        Connection: close\r
        \r

        """
        let isHead = line[0] == "HEAD"
        await withCheckedContinuation { continuation in
            connection.send(content: Data(head.utf8) + (isHead ? Data() : answer?.data ?? Data()), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                continuation.resume()
            })
        }
    }

    private static func receive(_ connection: NWConnection) async -> Data? {
        await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in continuation.resume(returning: data) }
        }
    }

    private func answer(_ name: String) async -> (type: String, data: Data)? {
        switch name {
        case "previews.m3u8": return playlist.map { ("application/vnd.apple.mpegurl", Data($0.utf8)) }
        case "header.mp4": return ("video/mp4", header.data)
        default:
            guard name.hasSuffix(".mp4"), let number = Int(name.dropLast(4)), pieces.indices.contains(number) else { return nil }
            return await fragment(number).map { ("video/mp4", $0) }
        }
    }

    private var playlist: String? {
        guard let port else { return nil }
        let longest = pieces.map(\.duration).max() ?? 0
        let head = [
            "#EXTM3U", "#EXT-X-VERSION:6", "#EXT-X-TARGETDURATION:\((longest + 999) / 1000)", "#EXT-X-MEDIA-SEQUENCE:0", "#EXT-X-PLAYLIST-TYPE:VOD", "#EXT-X-I-FRAMES-ONLY",
            "#EXT-X-MAP:URI=\"\(address(port, "header.mp4"))\"",
        ]
        let list = pieces.enumerated().flatMap { number, piece in
            ["#EXTINF:\(piece.duration / 1000).\(String(format: "%03d", piece.duration % 1000)),", address(port, "\(number).mp4")]
        }
        return (head + list + ["#EXT-X-ENDLIST", ""]).joined(separator: "\n")
    }

    // MARK: Pictures

    private func fragment(_ number: Int) async -> Data? {
        if let ready = fragments[number] { return ready }
        let piece = pieces[number]
        let picture = await sprite(piece.url)?.cropping(to: piece.frame)
        let data = movie.fragment(picture, number: number, start: piece.start, duration: piece.duration)
        // A picture that didn't come is asked for again next time.
        if picture != nil { fragments[number] = data }
        return data
    }

    private func sprite(_ url: URL) async -> CGImage? {
        if let sprite = sprites[url] { return await sprite.value }
        // On disk they stay with the posters; in memory, only as the pieces made of them.
        let task = Task { try? await KingfisherManager.shared.retrieveImage(with: url, options: [.memoryCacheExpiration(.expired)]).image.cgImage }
        sprites[url] = task
        let image = await task.value
        sprites[url] = nil
        return image
    }
}
