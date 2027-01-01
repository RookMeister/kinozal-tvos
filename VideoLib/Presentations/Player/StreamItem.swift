import Alamofire
import AVFoundation
import Dependencies
import Foundation

/// The site's stream with its subtitles and the pictures over the timeline put into the playlist: tvOS' own player then
/// offers them itself.
@MainActor
struct StreamItem {
    let item: AVPlayerItem
    /// The asset holds it weakly.
    private let loader: PlaylistResourceLoader

    init?(urls: [URL], subtitles: [MovieSubtitles], thumbnails: String?, start: @escaping @Sendable () async -> Double) {
        guard let url = urls.first?.replaceURLScheme(with: PlaylistResourceLoader.mainScheme) else { return nil }
        loader = PlaylistResourceLoader(urls: urls, subtitles: subtitles, thumbnails: thumbnails, start: start)
        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(loader, queue: loader.queue)
        item = AVPlayerItem(asset: asset)
    }
}

private final class PlaylistResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    @Dependency(\.session) private var session

    static let mainScheme = "mainm3u8"
    private let fragmentsScheme = "fragmentsm3u8"
    private let subtitlesScheme = "subtitlesm3u8"
    private let extInfPrefix = "#EXTINF:"

    private let urls: [URL]
    private let subtitles: [MovieSubtitles]
    private let previews: Task<ScrubPreviews?, Never>
    private let start: @Sendable () async -> Double

    private var m3u8Data: Data?
    private var playlistDuration: Double = 0.0

    let queue = DispatchQueue(label: "resourceLoader")

    init(urls: [URL], subtitles: [MovieSubtitles], thumbnails: String?, start: @escaping @Sendable () async -> Double) {
        self.start = start
        self.urls = urls
        self.subtitles = subtitles
        previews = Task {
            guard let thumbnails, !thumbnails.isEmpty else { return nil }
            return await ScrubPreviews.open(path: thumbnails)
        }
    }

    deinit {
        previews.cancel()
        Task { [previews] in await previews.value?.stop() }
    }

    func resourceLoader(_: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard let scheme = loadingRequest.request.url?.scheme else {
            return false
        }

        switch scheme {
        case Self.mainScheme:
            return handleMainRequest(loadingRequest)
        case fragmentsScheme:
            return handleFragments(loadingRequest)
        case subtitlesScheme:
            return handleSubtitles(loadingRequest)
        default:
            return false
        }
    }

    private func handleMainRequest(_ request: AVAssetResourceLoadingRequest) -> Bool {
        _ = session.request(urls.first!, method: .get, headers: [.userAgent(Const.userAgent)])
            .validate(statusCode: 200 ..< 400)
            .interceptor(FallbackInterceptor(urls: urls))
            .responseString(queue: queue) { [weak self] response in
                guard let self,
                      let string = response.value,
                      let url = response.request?.url,
                      !string.isEmpty,
                      response.error == nil
                else {
                    request.finishLoading(with: response.error)
                    return
                }

                processPlaylist(string, url)
                let pending = Pending(request: request)
                Task { [previews, start] in
                    let line = await previews.value?.playlistLine
                    let place = await start()
                    // Else the player first loads the beginning, and only then where it goes on from.
                    let from = place > 0 ? String(format: "#EXT-X-START:TIME-OFFSET=%.1f,PRECISE=YES", locale: Locale(identifier: "en_US_POSIX"), place) : nil
                    self.queue.async { self.finishRequestWithMainPlaylist(pending.request, extra: [from, line]) }
                }
            }

        return true
    }

    private func handleFragments(_ request: AVAssetResourceLoadingRequest) -> Bool {
        guard let data = m3u8Data else {
            return false
        }

        request.dataRequest?.respond(with: data)
        request.finishLoading()

        return true
    }

    private func handleSubtitles(_ request: AVAssetResourceLoadingRequest) -> Bool {
        guard let url = request.request.url,
              let subtitles = subtitles.first(where: { $0.lang == url.host() }),
              let data = createSubtitlesm3u8(withDuration: playlistDuration, subtitles: subtitles).data(using: .utf8)
        else {
            return false
        }

        request.dataRequest?.respond(with: data)
        request.finishLoading()

        return true
    }

    private func processPlaylist(_ string: String, _ url: URL) {
        let lines = string.components(separatedBy: .newlines).filter { !$0.isEmpty }
        var newLines = [String]()
        var iterator = lines.makeIterator()
        let baseURL = url.pathExtension.isEmpty ? url : url.deletingLastPathComponent()

        playlistDuration = 0.0

        while let line = iterator.next() {
            newLines.append(line)

            if line.hasPrefix(extInfPrefix), let nextLine = iterator.next() {
                playlistDuration += getDuration(line)
                newLines.append(URL(string: nextLine, relativeTo: baseURL)?.absoluteString ?? nextLine)
            }
        }

        m3u8Data = newLines.joined(separator: "\n").data(using: .utf8)
    }

    private func getDuration(_ line: String) -> Double {
        let parts = line.components(separatedBy: ":").filter { !$0.isEmpty }

        guard parts.count > 1 else { return 0.0 }

        return Double(parts[1].dropLast()) ?? 0.0
    }

    /// Answered on `queue` alone.
    private struct Pending: @unchecked Sendable {
        let request: AVAssetResourceLoadingRequest
    }

    private func finishRequestWithMainPlaylist(_ request: AVAssetResourceLoadingRequest, extra: [String?]) {
        guard !request.isCancelled, let data = createMainm3u8(extra: extra.compactMap { $0 }).data(using: .utf8) else {
            return
        }

        request.dataRequest?.respond(with: data)
        request.finishLoading()
    }

    private func createMainm3u8(extra: [String]) -> String {
        """
        #EXTM3U
        \(subtitles
            .map { "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"subs\",NAME=\"\($0.name)\",DEFAULT=NO,AUTOSELECT=NO,FORCED=NO,URI=\"subtitlesm3u8://\($0.lang)\",LANGUAGE=\"\($0.lang.replacingOccurrences(of: "ua", with: "uk"))\""
            }
            .joined(separator: "\n"))
        \(subtitles.isEmpty ? "#EXT-X-STREAM-INF:BANDWIDTH=1280000,CLOSED-CAPTIONS=NONE\nfragmentsm3u8://foo" : "#EXT-X-STREAM-INF:BANDWIDTH=1280000,SUBTITLES=\"subs\",CLOSED-CAPTIONS=NONE\nfragmentsm3u8://foo")
        \(extra.joined(separator: "\n"))
        """
    }

    private func createSubtitlesm3u8(withDuration duration: Double, subtitles: MovieSubtitles) -> String {
        """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-MEDIA-SEQUENCE:1
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXT-X-ALLOW-CACHE:NO
        #EXT-X-TARGETDURATION:\(Int(duration))
        #EXTINF:\(String(format: "%.3f", duration)), no desc
        \(subtitles.link)
        #EXT-X-ENDLIST
        """
    }
}

private extension URL {
    func replaceURLScheme(with scheme: String) -> URL? {
        guard var urlComponents = URLComponents(url: self, resolvingAgainstBaseURL: true) else { return nil }

        urlComponents.scheme = scheme

        return urlComponents.url
    }
}

private final class FallbackInterceptor: RequestInterceptor, @unchecked Sendable {
    private let urls: [URL]
    private let lock = NSLock()
    private var currentIndex = 0

    init(urls: [URL]) {
        self.urls = urls
    }

    func adapt(_ urlRequest: URLRequest, for _: Session, completion: @escaping (Result<URLRequest, Error>) -> Void) {
        lock.lock()
        let url = urls[currentIndex]
        lock.unlock()

        var request = urlRequest
        request.url = url

        completion(.success(request))
    }

    func retry(_: Request, for _: Session, dueTo _: Error, completion: @escaping (RetryResult) -> Void) {
        lock.lock()
        defer { lock.unlock() }

        let nextIndex = currentIndex + 1

        guard nextIndex < urls.count else {
            completion(.doNotRetry)
            return
        }

        currentIndex = nextIndex
        completion(.retry)
    }
}
