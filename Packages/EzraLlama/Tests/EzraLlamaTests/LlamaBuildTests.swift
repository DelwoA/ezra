import EzraLlama
import Testing

@Suite struct LlamaBuildTests {
    /// Catches a framework that is missing or does not load, which would turn the test page off without an error.
    @Test func theFrameworkIsLinked() {
        #expect(LlamaBuild.isAvailable)
        #expect(LlamaBuild.processorFeatures.contains("NEON"))
    }
}
