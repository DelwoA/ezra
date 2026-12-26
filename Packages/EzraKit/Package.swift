// swift-tools-version: 6.0
import PackageDescription

// This package must stay free of external dependencies. The keyboard links it, and that rule is what keeps
// WhisperKit and Core ML out of the keyboard. scripts/check-boundaries.sh enforces it.
let package = Package(
    name: "EzraKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "EzraIPC", targets: ["EzraIPC"]),
        .library(name: "EzraFormatting", targets: ["EzraFormatting"]),
        .library(name: "EzraAudio", targets: ["EzraAudio"]),
        .library(name: "EzraDictation", targets: ["EzraDictation"]),
        .library(name: "EzraInference", targets: ["EzraInference"]),
        .library(name: "EzraSetup", targets: ["EzraSetup"]),
        .library(name: "EzraMemory", targets: ["EzraMemory"]),
    ],
    targets: [
        .target(name: "EzraIPC"),
        // Its tests type thousands of words, and most of their time went into code that was not optimised. Only for
        // `swift test` on a Mac: a build for iOS never gets these flags. -assert-config keeps `assert` and the bounds
        // checks of unsafe buffers, which -O alone removes silently.
        .target(
            name: "EzraFormatting",
            swiftSettings: [
                .unsafeFlags(
                    ["-O", "-assert-config", "Debug"], .when(platforms: [.macOS], configuration: .debug))
            ]),
        .target(name: "EzraAudio"),
        // From sound to text, for the app and the keyboard. It has no model files, no downloads and no network.
        .target(name: "EzraDictation", dependencies: ["EzraAudio", "EzraFormatting", "EzraIPC"]),
        .target(
            name: "EzraInference", dependencies: ["EzraAudio", "EzraDictation", "EzraFormatting"],
            resources: [.process("Resources")]),
        .target(name: "EzraSetup"),
        // Only the app links it. It joins the two packages of the keyboard, which know nothing of each other.
        .target(name: "EzraMemory", dependencies: ["EzraFormatting", "EzraIPC"]),
        // Also tests EzraMemory where the app and the keyboard meet, with the same tools.
        .testTarget(name: "EzraIPCTests", dependencies: ["EzraFormatting", "EzraIPC", "EzraMemory"]),
        .testTarget(name: "EzraFormattingTests", dependencies: ["EzraFormatting"]),
        .testTarget(name: "EzraAudioTests", dependencies: ["EzraAudio"]),
        // EzraInference has the made-up engine.
        .testTarget(
            name: "EzraDictationTests",
            dependencies: ["EzraAudio", "EzraDictation", "EzraFormatting", "EzraInference", "EzraIPC"]),
        .testTarget(
            name: "EzraInferenceTests",
            dependencies: ["EzraAudio", "EzraDictation", "EzraFormatting", "EzraInference"]),
        .testTarget(name: "EzraSetupTests", dependencies: ["EzraSetup"]),
        .testTarget(name: "EzraMemoryTests", dependencies: ["EzraFormatting", "EzraIPC", "EzraMemory"]),
    ],
    swiftLanguageModes: [.v6]
)
