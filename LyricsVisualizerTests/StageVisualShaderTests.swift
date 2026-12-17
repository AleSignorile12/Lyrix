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
