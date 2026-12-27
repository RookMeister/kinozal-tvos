import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// Small pictures as the film tvOS' own player scrubs through: each one a key frame in a fragment of its own (HLS' I-frame
/// playlist), with one header for all. Free of the rest of the app, so `scripts/tests` can check it.
final class PreviewMovie {
    /// Milliseconds.
    static let timescale: Int32 = 1000

    struct Header: Equatable {
        let data: Data
        /// For the playlist: «avc1.4d401e».
        let codec: String
    }

    let width: Int
    let height: Int
    private(set) var header: Header?

    private let session: VTCompressionSession
    private var count: Int64 = 0

    init?(width: Int, height: Int) {
        // The encoder takes even sizes only.
        self.width = width / 2 * 2
        self.height = height / 2 * 2
        guard self.width > 0, self.height > 0 else { return nil }
        var session: VTCompressionSession?
        VTCompressionSessionCreate(
            allocator: nil, width: Int32(self.width), height: Int32(self.height), codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session
        )
        guard let session else { return nil }
        self.session = session
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Main_AutoLevel)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: 1 as CFNumber)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_Quality, value: 0.75 as CFNumber)
        guard encode(nil) != nil, header != nil else { return nil }
    }

    deinit { VTCompressionSessionInvalidate(session) }

    /// The picture (black without one) as the fragment that's on from `start` for `duration` milliseconds.
    func fragment(_ picture: CGImage?, number: Int, start: Int, duration: Int) -> Data? {
        guard let frame = encode(picture) else { return nil }
        return Self.fragment(frame, number: number, start: start, duration: duration)
    }

    // MARK: Pictures

    private func encode(_ picture: CGImage?) -> Data? {
        guard let buffer = draw(picture) else { return nil }
        let output = Output()
        count += 1
        let options = [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: buffer, presentationTimeStamp: CMTime(value: count, timescale: 1), duration: .invalid, frameProperties: options, infoFlagsOut: nil
        ) { _, _, sample in
            output.take(sample)
        }
        // The handler has been called once this returns.
        guard status == noErr, VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) == noErr else { return nil }
        if header == nil, output.parameters.count == 2 {
            header = Self.header(sps: output.parameters[0], pps: output.parameters[1], width: width, height: height)
        }
        return output.frame
    }

    private func draw(_ picture: CGImage?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &buffer)
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(bounds)
        context.interpolationQuality = .high
        if let picture { context.draw(picture, in: bounds) }
        return buffer
    }

    /// What the encoder hands over, on a thread of its own.
    private final class Output: @unchecked Sendable {
        private let lock = NSLock()
        private var _frame: Data?
        private var _parameters: [Data] = []

        var frame: Data? { lock.withLock { _frame } }
        /// The stream's own description: SPS, then PPS.
        var parameters: [Data] { lock.withLock { _parameters } }

        func take(_ sample: CMSampleBuffer?) {
            guard let sample, let block = CMSampleBufferGetDataBuffer(sample), let format = CMSampleBufferGetFormatDescription(sample) else { return }
            var data = Data(count: CMBlockBufferGetDataLength(block))
            let status = data.withUnsafeMutableBytes { bytes in
                bytes.baseAddress.map { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: $0) } ?? -1
            }
            guard status == noErr else { return }
            let parameters = (0 ..< 2).compactMap { index -> Data? in
                var pointer: UnsafePointer<UInt8>?
                var size = 0
                CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: index, parameterSetPointerOut: &pointer, parameterSetSizeOut: &size, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
                return pointer.map { Data(bytes: $0, count: size) }
            }
            lock.withLock { (_frame, _parameters) = (data, parameters) }
        }
    }

    // MARK: Boxes

    private static func box(_ type: String, _ parts: Data...) -> Data {
        let content = parts.reduce(Data(), +)
        return be32(content.count + 8) + Data(type.utf8) + content
    }

    /// With a version and flags.
    private static func full(_ type: String, version: Int = 0, flags: Int = 0, _ parts: Data...) -> Data {
        box(type, be32(version << 24 | flags), parts.reduce(Data(), +))
    }

    private static func be16(_ values: Int...) -> Data { Data(values.flatMap { [UInt8($0 >> 8 & 0xFF), UInt8($0 & 0xFF)] }) }
    private static func be32(_ values: Int...) -> Data { Data(values.flatMap { value in [24, 16, 8, 0].map { UInt8(value >> $0 & 0xFF) } }) }

    private static let matrix = be32(0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x4000_0000)

    static func header(sps: Data, pps: Data, width: Int, height: Int) -> Header? {
        let profile = [UInt8](sps.dropFirst().prefix(3))
        guard profile.count == 3 else { return nil }

        let avcC = box("avcC", Data([1] + profile + [0xFF, 0xE1]), be16(sps.count), sps, Data([1]), be16(pps.count), pps)
        let avc1 = box(
            "avc1", Data(count: 6), be16(1), Data(count: 16), be16(width, height), be32(0x48_0000, 0x48_0000, 0), be16(1), Data(count: 32), be16(0x18, 0xFFFF), avcC
        )
        let table = box(
            "stbl", full("stsd", be32(1), avc1), full("stts", be32(0)), full("stsc", be32(0)), full("stsz", be32(0, 0)), full("stco", be32(0))
        )
        let media = box(
            "mdia",
            full("mdhd", be32(0, 0, Int(timescale), 0), be16(0x55C4, 0)),
            full("hdlr", be32(0), Data("vide".utf8), Data(count: 12), Data("Video\0".utf8)),
            box("minf", full("vmhd", flags: 1, Data(count: 8)), box("dinf", full("dref", be32(1), full("url ", flags: 1))), table)
        )
        let track = box(
            "trak",
            full("tkhd", flags: 7, be32(0, 0, 1, 0, 0), Data(count: 8), be16(0, 0, 0, 0), matrix, be32(width << 16, height << 16)),
            media
        )
        let movie = box(
            "moov",
            full("mvhd", be32(0, 0, Int(timescale), 0, 0x10000), be16(0x100, 0), Data(count: 8), matrix, Data(count: 24), be32(2)),
            track,
            box("mvex", full("trex", be32(1, 1, 0, 0, 0)))
        )
        let type = box("ftyp", Data("iso6".utf8), be32(0), Data("iso6mp41".utf8))
        return Header(data: type + movie, codec: "avc1." + profile.map { String(format: "%02x", $0) }.joined())
    }

    static func fragment(_ frame: Data, number: Int, start: Int, duration: Int) -> Data {
        func moof(offset: Int) -> Data {
            box(
                "moof",
                full("mfhd", be32(number + 1)),
                box(
                    "traf",
                    // The data's place is counted from this box.
                    full("tfhd", flags: 0x20000, be32(1)),
                    full("tfdt", version: 1, be32(start >> 32, start)),
                    // One frame, a key one: its place, how long it's on, its size.
                    full("trun", flags: 0x701, be32(1, offset, duration, frame.count, 0x200_0000))
                )
            )
        }
        return moof(offset: moof(offset: 0).count + 8) + box("mdat", frame)
    }
}
