// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "V4V Clipboard",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "V4VClipboard", targets: ["V4VClipboard"])
    ],
    targets: [
        .target(
            name: "ClipboardCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "V4VClipboard",
            dependencies: ["ClipboardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "V4VClipboardTests",
            dependencies: ["ClipboardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
