import AppKit
import Metal
import Testing
@testable import LyricsVisualizer

struct StageVisualShaderTests {
    /// The shader is compiled when the app runs (no Metal toolchain at build time): this is
    /// where a typo in any light shows up.
    @Test func everyLightCompiles() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let library = try device.makeLibrary(source: stageVisualShader, options: nil)
        #expect(library.makeFunction(name: "stageVisualFragment") != nil)
        #expect(library.makeFunction(name: "stageVisualVertex") != nil)
    }
}

struct StageVisualFamilyTests {
    /// Every light is in exactly one folder, so none goes missing from the settings.
    @Test func everyLightIsInOneFolder() {
        let all = StageVisual.Family.allCases.flatMap(\.members)
        #expect(all.count == StageVisual.allCases.count)
        #expect(Set(all) == Set(StageVisual.allCases))
    }
}

@Suite("Lights in a window that changes size")
@MainActor
struct StageVisualResizeTests {
    /// The picture has to match the new size at once, playing or paused: the old one would be
    /// stretched over the window until the next frame.
    @Test(arguments: [true, false])
    func redrawsWithTheWindow(moving: Bool) throws {
        try #require(MTLCreateSystemDefaultDevice() != nil)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = StageVisualView.VisualView()
        let colour = AlbumColor.demo
        view.settings = .init(visual: .drops, first: colour, second: colour, moving: moving, wordStarts: [],
                              clock: PlaybackClock(), offset: 0, levels: nil)
        window.contentView = view
        window.orderBack(nil)
        for size in [CGSize(width: 400, height: 200), CGSize(width: 900, height: 300), CGSize(width: 500, height: 640)] {
            window.setContentSize(size)
            window.layoutIfNeeded()
            #expect(view.drawnSize == size, "drawn \(view.drawnSize), drawable \(view.drawableSize), bounds \(view.bounds.size)")
        }
    }
}
