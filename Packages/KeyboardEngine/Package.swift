// swift-tools-version: 6.0
// Engine modules shared by the container app and the keyboard extension.
// Everything here is Foundation-only (UIKit-free) so it can be unit tested
// on the macOS host with `swift test`.

import PackageDescription

let package = Package(
    name: "KeyboardEngine",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [
        .library(name: "KeyboardCore", targets: ["KeyboardCore"]),
        .library(name: "TextEngine", targets: ["TextEngine"]),
        .library(name: "Theming", targets: ["Theming"]),
        .library(name: "EmojiKit", targets: ["EmojiKit"]),
        .library(name: "GifKit", targets: ["GifKit"]),
    ],
    targets: [
        .target(
            name: "TextEngine",
            resources: [
                .copy("Resources/en_US.klx"),
                .copy("Resources/en_US.blocklist.txt"),
            ]
        ),
        .target(name: "KeyboardCore", dependencies: ["TextEngine"]),
        // Mac build tool: compiles dictionary TSVs into the bundled .klx (Tools/dictgen).
        .executableTarget(name: "klx-compile", dependencies: ["TextEngine"]),
        .target(name: "Theming"),
        .target(name: "EmojiKit", resources: [.copy("Resources/emoji_en.tsv")]),
        .target(name: "GifKit"),
        .testTarget(name: "TextEngineTests", dependencies: ["TextEngine"]),
        .testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore", "TextEngine"]),
        .testTarget(name: "ThemingTests", dependencies: ["Theming"]),
        .testTarget(name: "EmojiKitTests", dependencies: ["EmojiKit"]),
        .testTarget(name: "GifKitTests", dependencies: ["GifKit"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v5]
)
