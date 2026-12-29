import Foundation
import VideoToolbox
import ImageIO

// Exercise the real HEVC path with synthetic pixels. No camera, network or API key.
let done = DispatchSemaphore(value: 0)
let frames = VisionFrames { result in
    let jpeg = try! result.get()
    let source = CGImageSourceCreateWithData(jpeg as CFData, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    precondition(image.width == 360 && image.height == 640)
    done.signal()
}
var encoder: VTCompressionSession?
let width: Int32 = 504
let height: Int32 = 896
let status = VTCompressionSessionCreate(allocator: nil, width: width, height: height,
    codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil, imageBufferAttributes: nil,
    compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &encoder)
precondition(status == noErr)
let session = encoder!
VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
var pixel: CVPixelBuffer?
precondition(CVPixelBufferCreate(nil, Int(width), Int(height), kCVPixelFormatType_32BGRA,
    [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pixel) == noErr)
let buffer = pixel!
CVPixelBufferLockBaseAddress(buffer, [])
memset(CVPixelBufferGetBaseAddress(buffer), 0x88, CVPixelBufferGetDataSize(buffer))
CVPixelBufferUnlockBaseAddress(buffer, [])
for index in 0..<3 {
    precondition(VTCompressionSessionEncodeFrame(session, imageBuffer: buffer,
        presentationTimeStamp: CMTime(value: Int64(index), timescale: 15), duration: CMTime(value: 1, timescale: 15),
        frameProperties: nil, infoFlagsOut: nil) { result, _, sample in
        precondition(result == noErr && sample != nil)
        frames.accept(sample!)
    } == noErr)
}
VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
precondition(done.wait(timeout: .now() + 5) == .success)
precondition(done.wait(timeout: .now() + 0.35) == .timedOut)
VTCompressionSessionInvalidate(session)
print("HEVC → 360 × 640 JPEG and frame throttling passed")
