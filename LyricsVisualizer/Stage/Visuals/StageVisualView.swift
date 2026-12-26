import MetalKit
import SwiftUI

/// Draws a visual with Metal at half resolution: the pictures are soft anyway, and the app
/// does next to nothing per frame (no SwiftUI redraws).
///
/// Keeping time: with "Move to the music" on, the beat comes from the player's kick drum;
/// otherwise from the words, as they're sung. Each beat moves the picture one step.
struct StageVisualView: NSViewRepresentable {
    let visual: StageVisual
    let first: AlbumColor.RGB
    let second: AlbumColor.RGB
    let isRunning: Bool
    /// When each word starts, in song time.
    let wordStarts: [Double]
    let clock: PlaybackClock
    let offset: Double
    let pulse: MusicPulse

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> VisualView { VisualView() }

    func updateNSView(_ view: VisualView, context: Context) {
        view.settings = .init(visual: visual, first: first, second: second,
                              moving: isRunning && !reduceMotion, wordStarts: wordStarts,
                              clock: clock, offset: offset,
                              levels: pulse.status == .listening ? pulse.levels : nil)
    }

    final class VisualView: MTKView, MTKViewDelegate {
        struct Settings {
            var visual: StageVisual
            var first: AlbumColor.RGB
            var second: AlbumColor.RGB
            var moving: Bool
            var wordStarts: [Double]
            var clock: PlaybackClock
            var offset: Double
            var levels: PulseLevels?
        }

        var settings: Settings? {
            didSet {
                isPaused = !(settings?.moving ?? false)
                // Hits need to land on time: 60 frames a second when following the music.
                preferredFramesPerSecond = settings?.levels == nil ? 30 : 60
                if isPaused { needsDisplay = true }  // one still frame with the new colours
            }
        }

        private let queue: MTLCommandQueue?
        private var pipeline: MTLRenderPipelineState?
        /// Animation time; it stops while paused, so the picture holds still.
        private var elapsed = 0.0
        private var lastFrame: CFTimeInterval?
        /// Beats so far, kept across a switch from words to music so nothing jumps back.
        private var beatBase = 0.0
        /// What the picture was last drawn with, and how far the beat count has been moved to
        /// meet it: a jump in the count (the singing starting after the intro's drift, a seek,
        /// the drums taking over from the words) carries on from there instead of snapping.
        private var shownStep: Double?
        private var stepShift = 0.0
        /// Size of the last picture drawn, in pixels.
        private(set) var drawnSize = CGSize.zero

        init() {
            let device = MTLCreateSystemDefaultDevice()
            queue = device?.makeCommandQueue()
            super.init(frame: .zero, device: device)
            colorPixelFormat = .bgra8Unorm
            framebufferOnly = true
            preferredFramesPerSecond = 30
            autoResizeDrawable = false
            // Should a frame ever come late, it's cropped rather than stretched.
            layerContentsPlacement = .scaleProportionallyToFill
            enableSetNeedsDisplay = true
            isPaused = true
            delegate = self
            // Compiled here from source, once: Xcode's Metal compiler is a separate download.
            if let device, let library = Self.library(device) {
                let description = MTLRenderPipelineDescriptor()
                description.vertexFunction = library.makeFunction(name: "stageVisualVertex")
                description.fragmentFunction = library.makeFunction(name: "stageVisualFragment")
                description.colorAttachments[0].pixelFormat = colorPixelFormat
                pipeline = try? device.makeRenderPipelineState(descriptor: description)
            }
        }

        required init(coder: NSCoder) { fatalError("not used") }

        private static var compiled: MTLLibrary?
        private static func library(_ device: MTLDevice) -> MTLLibrary? {
            if let compiled { return compiled }
            do {
                compiled = try device.makeLibrary(source: stageVisualShader, options: nil)
            } catch {
                appLog.error("visual shader didn't compile: \(error.localizedDescription, privacy: .public)")
            }
            return compiled
        }

        override func layout() {
            super.layout()
            let size = CGSize(width: bounds.width, height: bounds.height)  // half of Retina
            guard size != drawableSize, size.width >= 1, size.height >= 1 else { return }
            drawableSize = size
            // Drawn now and shown together with the new size: waiting for the next frame would
            // leave the old picture stretched over the window (for good, while paused).
            // Asked of the layer itself: MetalKit hands out no extra frame outside its own turn.
            guard let layer = layer as? CAMetalLayer else { needsDisplay = true; return }
            releaseDrawables()  // one made for the old size may be waiting
            layer.drawableSize = size
            presentsWithTransaction = true
            if let drawable = layer.nextDrawable() { render(to: drawable, withWindow: true) }
            presentsWithTransaction = false
            if isPaused { needsDisplay = true }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            if let drawable = currentDrawable { render(to: drawable, withWindow: false) }
        }

        /// `withWindow`: shown in the same step as the window's new size.
        private func render(to drawable: CAMetalDrawable, withWindow: Bool) {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            guard let settings, let pipeline, let queue, let buffer = queue.makeCommandBuffer(),
                  let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            let now = CACurrentMediaTime()
            if settings.moving, let lastFrame { elapsed += min(now - lastFrame, 0.1) }
            lastFrame = settings.moving ? now : nil

            var time = beat(settings, now: now)
            if let shownStep, abs(time.step + stepShift - shownStep) > 1.5 { stepShift = shownStep - time.step }
            time.step += stepShift
            shownStep = time.step
            var uniforms = Uniforms(
                size: SIMD2(Float(drawable.texture.width), Float(drawable.texture.height)),
                time: Float(elapsed.truncatingRemainder(dividingBy: 10_000)),
                kick: settings.moving ? time.kick : 0,
                step: Float(time.step.truncatingRemainder(dividingBy: 10_000)),
                first: settings.first.simd, second: settings.second.simd,
                style: settings.visual.index, maxLuminance: Float(StageVisual.maxLuminance))
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            if withWindow {
                buffer.commit()
                buffer.waitUntilScheduled()
                drawable.present()
            } else {
                buffer.present(drawable)
                buffer.commit()
            }
            drawnSize = CGSize(width: drawable.texture.width, height: drawable.texture.height)
        }

        /// `step` goes up by one on every beat, easing over a quarter second; `kick` is how
        /// hard the beat hit, fading out.
        private func beat(_ settings: Settings, now: Double) -> (step: Double, kick: Float) {
            if let levels = settings.levels {
                let snapshot = levels.snapshot()
                if snapshot.isFresh(at: now) {
                    let since = max(now - snapshot.lastBeat, 0)
                    return (beatBase + Double(snapshot.beats) + ease(since / 0.25), snapshot.kick)
                }
            }
            // The words: the last one that has started is the beat.
            let position = settings.clock.position() + settings.offset
            let starts = settings.wordStarts
            var low = 0, high = starts.count
            while low < high {
                let mid = (low + high) / 2
                if starts[mid] <= position { low = mid + 1 } else { high = mid }
            }
            guard low > 0 else { return (elapsed * 0.25, 0) }  // before the singing: drift
            let since = max(position - starts[low - 1], 0)
            return (Double(low) + ease(since / 0.25), Float(exp(-since * 5)))
        }

        private func ease(_ x: Double) -> Double {
            let t = min(max(x, 0), 1)
            return 1 - pow(1 - t, 3)
        }
    }
}

/// Still pictures of the lights, for the tiles in the Full Screen settings: drawn once per
/// album colour, the way System Settings shows wallpapers.
enum StageVisualSnapshot {
    private static let device = MTLCreateSystemDefaultDevice()
    private static var pipeline: MTLRenderPipelineState?
    private static var cache: [String: NSImage] = [:]

    static func image(_ visual: StageVisual, first: AlbumColor.RGB, second: AlbumColor.RGB) -> NSImage? {
        let key = "\(visual.rawValue) \(first) \(second)"
        if let cached = cache[key] { return cached }
        guard let device, let queue = device.makeCommandQueue(), let pipeline = makePipeline(device) else { return nil }
        let width = 240, height = 150
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height,
                                                                  mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .managed
        guard let texture = device.makeTexture(descriptor: descriptor), let buffer = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(pipeline)
        // A moment with things going on: a few seconds in, just after a beat. A little brighter
        // than on stage, where it sits behind the words; here it's the subject.
        var uniforms = Uniforms(size: SIMD2(Float(width), Float(height)), time: 8.3, kick: 0.5, step: 16.6,
                                first: first.simd, second: second.simd, style: visual.index, maxLuminance: 0.2)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let blit = buffer.makeBlitCommandEncoder() { blit.synchronize(resource: texture); blit.endEncoding() }
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let cgImage = bytes.withUnsafeMutableBytes({ raw in
            CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)?.makeImage()
        }) else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: width / 2, height: height / 2))
        if cache.count > 60 { cache.removeAll() }
        cache[key] = image
        return image
    }

    private static func makePipeline(_ device: MTLDevice) -> MTLRenderPipelineState? {
        if let pipeline { return pipeline }
        guard let library = try? device.makeLibrary(source: stageVisualShader, options: nil) else { return nil }
        let description = MTLRenderPipelineDescriptor()
        description.vertexFunction = library.makeFunction(name: "stageVisualVertex")
        description.fragmentFunction = library.makeFunction(name: "stageVisualFragment")
        description.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try? device.makeRenderPipelineState(descriptor: description)
        return pipeline
    }
}

/// Same layout as `Uniforms` in the shader.
private struct Uniforms {
    var size: SIMD2<Float>
    var time: Float
    var kick: Float
    var step: Float
    var first: SIMD3<Float>
    var second: SIMD3<Float>
    var style: Int32
    var maxLuminance: Float
}

private extension AlbumColor.RGB {
    var simd: SIMD3<Float> { SIMD3(Float(r), Float(g), Float(b)) }
}
