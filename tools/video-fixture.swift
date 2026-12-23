// Produce local colour bars for the inline player test without bundling media.
import AVFoundation

let output = URL(filePath: CommandLine.arguments[1])
let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180
])
let buffers = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
writer.add(input)
guard writer.startWriting() else { exit(1) }
writer.startSession(atSourceTime: .zero)
var pixel: CVPixelBuffer?
CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &pixel)
guard let frame = pixel else { exit(2) }
CVPixelBufferLockBaseAddress(frame, [])
let colors: [UInt32] = [0xff34316b, 0xff7570ee, 0xffdba8ff, 0xffee8e75, 0xfff9d488]
for y in 0..<180 {
    let line = CVPixelBufferGetBaseAddress(frame)!.advanced(by: y * CVPixelBufferGetBytesPerRow(frame))
        .assumingMemoryBound(to: UInt32.self)
    for x in 0..<320 { line[x] = colors[x / 64] }
}
CVPixelBufferUnlockBaseAddress(frame, [])
for i in 0...8 {
    for _ in 0..<200 {
        if input.isReadyForMoreMediaData { break }
        try await Task.sleep(for: .milliseconds(5))
    }
    guard input.isReadyForMoreMediaData, buffers.append(frame, withPresentationTime: CMTime(value: Int64(i), timescale: 1)) else { exit(3) }
}
input.markAsFinished()
await writer.finishWriting()
guard writer.status == .completed else { exit(4) }
