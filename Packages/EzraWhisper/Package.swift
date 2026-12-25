// swift-tools-version: 6.0
import PackageDescription

// Whisper for the keyboard, which may use only a few dozen megabytes. No dependencies: what it links, the keyboard
// links.
let package = Package(
    name: "EzraWhisper",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "EzraWhisper", targets: ["EzraWhisper"])],
    targets: [
        .target(name: "EzraWhisper", resources: [.copy("Resources/english.words")]),
        .testTarget(name: "EzraWhisperTests", dependencies: ["EzraWhisper"]),
    ],
    swiftLanguageModes: [.v6]
)
