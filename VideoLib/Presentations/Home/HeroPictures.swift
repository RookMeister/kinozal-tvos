import Kingfisher
import SwiftUI

/// The banner's pictures, made ready before they move: faded and blurred once, away from the screen. Done on the fly, with every
/// frame of a slide passing, that's more than an Apple TV keeps up with.
enum HeroPictures {
    /// The blurred poster that fills a slide, darker towards its foot, where the words and the first shelf are.
    static let colors: any ImageProcessor = DownsamplingImageProcessor(size: CGSize(width: 216, height: 324))
        |> BlurImageProcessor(blurRadius: 14)
        |> Drawing(identifier: "hero-colors-1", size: CGSize(width: 192, height: 114)) { image, context, area in
            UIColor.black.setFill()
            context.fill(area)
            image.draw(in: fill(area, with: image.size, top: false), blendMode: .normal, alpha: 0.55)
            shade(context, [(0, 0), (0.35, 0), (0.65, 0.35), (1, 0.7)], .normal, from: .zero, to: CGPoint(x: 0, y: area.maxY))
        }

    /// The sharp picture at the right, melting into the colours towards the words.
    static func art(scale: CGFloat) -> any ImageProcessor {
        let size = CGSize(width: ArtPicture.size.width * scale, height: ArtPicture.size.height * scale)
        return DownsamplingImageProcessor(size: size)
            |> Drawing(identifier: "hero-art-1-\(Int(size.width))", size: size) { image, context, area in
                image.draw(in: fill(area, with: image.size, top: true))
                shade(context, [(0, 0), (0.25, 0.5), (0.5, 1), (1, 1)], .destinationIn, from: .zero, to: CGPoint(x: area.maxX, y: 0))
            }
    }

    /// The whole area covered, whatever is cut off.
    private static func fill(_ area: CGRect, with size: CGSize, top: Bool) -> CGRect {
        guard size.width > 0, size.height > 0 else { return area }
        let scale = max(area.width / size.width, area.height / size.height)
        let (width, height) = (size.width * scale, size.height * scale)
        return CGRect(x: (area.width - width) / 2, y: top ? 0 : (area.height - height) / 2, width: width, height: height)
    }

    private static func shade(_ context: CGContext, _ stops: [(place: CGFloat, black: CGFloat)], _ mode: CGBlendMode, from start: CGPoint, to end: CGPoint) {
        let colors = stops.map { UIColor(white: 0, alpha: $0.black).cgColor }
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: stops.map(\.place)) else { return }
        context.setBlendMode(mode)
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private struct Drawing: ImageProcessor {
        let identifier: String
        /// In pixels.
        let size: CGSize
        let draw: @Sendable (UIImage, CGContext, CGRect) -> Void

        func process(item: ImageProcessItem, options _: KingfisherParsedOptionsInfo) -> KFCrossPlatformImage? {
            guard case let .image(image) = item else { return nil }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = false
            return UIGraphicsImageRenderer(size: size, format: format).image { draw(image, $0.cgContext, CGRect(origin: .zero, size: size)) }
        }
    }
}

/// One of them on the screen. Kept as PNG: a JPEG would lose the fades.
struct HeroPicture: View {
    let url: String?
    let processor: any ImageProcessor

    var body: some View {
        KFImage(url.flatMap { URL(string: $0) })
            .setProcessor(processor)
            .cacheOriginalImage()
            .serialize(by: FormatIndicatedCacheSerializer.png)
            .placeholder { Color.clear }
            .fade(duration: 0.3)
            .resizable()
    }
}
