import AVFoundation
import AppKit
import SwiftUI
import Testing
@testable import LyricsVisualizer

@MainActor
struct BackgroundMediaTests {
    /// Writes a short silent video of flat colour frames, like a phone clip would be.
    private func makeVideo() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "bg-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 90])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 90])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<60 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), Int32(frame * 4), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }

    @Test func aVideoGivesATileStill() async throws {
        let url = try await makeVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let poster = await BackgroundStore.poster(of: url)
        #expect(poster != nil)
        #expect(BackgroundMedia.video(url, poster: poster).poster != nil)
        #expect(BackgroundMedia.video(url, poster: nil).isVideo)
    }

    /// The stage view plays it without trouble, and can be torn down while playing.
    @Test func aVideoPlaysOnTheStage() async throws {
        let url = try await makeVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let host = NSHostingView(rootView: BackgroundMediaView(media: .video(url, poster: nil), darken: 0.5))
        host.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        host.rootView = BackgroundMediaView(media: .video(url, poster: nil), darken: 0.5, isPlaying: false)
        host.layoutSubtreeIfNeeded()
        host.removeFromSuperview()
    }
}
