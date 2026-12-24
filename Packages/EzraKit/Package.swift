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
        .library(name: "EzraInference", targets: ["EzraInference"]),
        .library(name: "EzraSetup", targets: ["EzraSetup"]),
    ],
    targets: [
        .target(name: "EzraIPC"),
        .target(name: "EzraFormatting"),
        .target(name: "EzraAudio"),
        .target(
            name: "EzraInference", dependencies: ["EzraAudio", "EzraFormatting"],
            resources: [.process("Resources")]),
        .target(name: "EzraSetup"),
        .testTarget(name: "EzraIPCTests", dependencies: ["EzraIPC"]),
        .testTarget(name: "EzraFormattingTests", dependencies: ["EzraFormatting"]),
        .testTarget(name: "EzraAudioTests", dependencies: ["EzraAudio"]),
        .testTarget(
            name: "EzraInferenceTests", dependencies: ["EzraInference", "EzraAudio", "EzraFormatting"]),
        .testTarget(name: "EzraSetupTests", dependencies: ["EzraSetup"]),
    ],
    swiftLanguageModes: [.v6]
)
