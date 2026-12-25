// swift-tools-version: 6.0
import PackageDescription

// The only package that may import WhisperKit. The version is exact because the generated Xcode project,
// and the Package.resolved inside it, are not committed.
let package = Package(
    name: "EzraWhisperKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "EzraWhisperKit", targets: ["EzraWhisperKit"])
    ],
    dependencies: [
        .package(path: "../EzraKit"),
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", exact: "1.2.0"),
    ],
    targets: [
        .target(
            name: "EzraWhisperKit",
            dependencies: [
                .product(name: "EzraAudio", package: "EzraKit"),
                .product(name: "EzraDictation", package: "EzraKit"),
                .product(name: "EzraInference", package: "EzraKit"),
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
            ]),
        .testTarget(name: "EzraWhisperKitTests", dependencies: ["EzraWhisperKit"]),
    ],
    swiftLanguageModes: [.v6]
)
