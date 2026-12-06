// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SimpleClipboard",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "SimpleClipboard", targets: ["SimpleClipboard"])
    ],
    targets: [
        .target(
            name: "ClipboardCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "SimpleClipboard",
            dependencies: ["ClipboardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SimpleClipboardTests",
            dependencies: ["ClipboardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
