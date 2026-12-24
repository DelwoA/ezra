import Testing

@testable import EzraLlama

@Suite struct LlamaBuildTests {
    /// Catches a framework that is missing or does not load, which would turn the test page off without an error.
    @Test func theFrameworkIsLinked() {
        #expect(LlamaBuild.isAvailable)
        #expect(LlamaBuild.processorFeatures.contains("NEON"))
    }

    /// Catches a new framework in Package.swift under the old name, which a report would then show.
    @Test func theNameBelongsToTheFramework() {
        #expect(LlamaBuild.name == "b13368")
        #expect(LlamaBuild.commit == "7b923e60a")
    }
}
