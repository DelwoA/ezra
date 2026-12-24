// swift-tools-version: 6.0
import PackageDescription

// The only package that may import llama.cpp. It uses the project's own framework, pinned by build and checksum.
//
// That framework has code for iPhones and Macs, but none for the Simulator, and Xcode refuses to build for a
// platform that is missing. The scripts that build for the Simulator set FOR_SIMULATOR, which leaves the framework
// out: LlamaBuild.isAvailable is then false. Without the variable it is always in, so that no release can lose it
// unnoticed.
let isForSimulator = Context.environment["FOR_SIMULATOR"] != nil

let framework = Target.binaryTarget(
    name: "llama",
    url: "https://github.com/ggml-org/llama.cpp/releases/download/b13368/llama-b13368-xcframework.zip",
    checksum: "00ecc2c07b9f3c8fbbc428015e11757b431eec126ef8761b5f67dc18fa40fef6")

let package = Package(
    name: "EzraLlama",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "EzraLlama", targets: ["EzraLlama"])
    ],
    dependencies: [
        .package(path: "../EzraKit")
    ],
    targets: [
        .target(
            name: "EzraLlama",
            dependencies: [.product(name: "EzraInference", package: "EzraKit")]
                + (isForSimulator ? [] : ["llama"])),
        .testTarget(
            name: "EzraLlamaTests",
            dependencies: [
                "EzraLlama",
                .product(name: "EzraFormatting", package: "EzraKit"),
                .product(name: "EzraInference", package: "EzraKit"),
            ]),
    ] + (isForSimulator ? [] : [framework]),
    swiftLanguageModes: [.v6]
)
