import Foundation
import VideoToolbox
import CoreImage

// Serial input preserves HEVC reference frames. Only convert the sample we need to JPEG.
// CPU rendering avoids submitting Metal work after the phone locks.
final class VisionFrames: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Aura.HEVC", qos: .userInitiated)
    private let slots = DispatchSemaphore(value: 6)
    private let context = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var decoder: VTDecompressionSession?
    private var next = ContinuousClock.now
    private let deliver: @Sendable (Result<Data, DecodeError>) -> Void

    struct DecodeError: Error {
        let status: OSStatus
    }

    init(deliver: @escaping @Sendable (Result<Data, DecodeError>) -> Void) { self.deliver = deliver }

    deinit { if let decoder { VTDecompressionSessionInvalidate(decoder) } }

    func accept(_ sample: CMSampleBuffer) {
        guard slots.wait(timeout: .now()) == .success else { return }
        let arrival = ContinuousClock.now
        queue.async { [weak self, slots] in
            defer { slots.signal() }
            guard let self, arrival.duration(to: .now) < .seconds(1) else { return }
            autoreleasepool { self.decode(sample) }
        }
    }

    private func decode(_ sample: CMSampleBuffer) {
        if let pixels = CMSampleBufferGetImageBuffer(sample) { encode(pixels); return }
        guard let format = CMSampleBufferGetFormatDescription(sample) else { return }
        if let decoder, !VTDecompressionSessionCanAcceptFormatDescription(decoder, formatDescription: format) {
            VTDecompressionSessionInvalidate(decoder)
            self.decoder = nil
        }
        if decoder == nil {
            let attrs = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] as CFDictionary
            let status = VTDecompressionSessionCreate(allocator: nil, formatDescription: format,
                decoderSpecification: nil, imageBufferAttributes: attrs, outputCallback: nil, decompressionSessionOut: &decoder)
            if status != noErr { deliver(.failure(DecodeError(status: status))); return }
        }
        guard let decoder else { return }
        // With neither asynchronous nor temporal processing requested, output is synchronous.
        let status = VTDecompressionSessionDecodeFrame(decoder, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
            [weak self] result, _, pixels, _, _ in
            if result == noErr, let pixels { self?.encode(pixels) }
        }
        if status == kVTInvalidSessionErr || status == kVTVideoDecoderNotAvailableNowErr {
            VTDecompressionSessionInvalidate(decoder)
            self.decoder = nil
            deliver(.failure(DecodeError(status: status)))
        }
    }

    private func encode(_ pixels: CVPixelBuffer) {
        guard ContinuousClock.now >= next else { return }
        next = ContinuousClock.now.advanced(by: .milliseconds(1050))
        let image = CIImage(cvPixelBuffer: pixels)
        let factor = min(1, 640 / max(image.extent.width, image.extent.height))
        let scaled = image.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
        let options = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.77]
        if let data = context.jpegRepresentation(of: scaled, colorSpace: colorSpace, options: options) {
            deliver(.success(data))
        } else { deliver(.failure(DecodeError(status: -1))) }
    }
}
