// swift-tools-version: 6.2
import Foundation
import PackageDescription

// Command Line Tools without Xcode ship the swift-testing macro plugin in a
// folder the compiler does not search, so @Test fails with "plugin for module
// 'TestingMacros' not found". Only add it when the CLT are the
// active developer directory; with Xcode it is found automatically.
let developerDir =
    ProcessInfo.processInfo.environment["DEVELOPER_DIR"]
    ?? (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")) ?? ""
let cltTestingPlugins = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testSettings: [SwiftSetting] =
    developerDir.contains("CommandLineTools") && FileManager.default.fileExists(atPath: cltTestingPlugins)
    ? [.unsafeFlags(["-plugin-path", cltTestingPlugins])] : []

let package = Package(
    name: "lesewerk",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "LesewerkApp", targets: ["LesewerkApp"]),
        .executable(name: "LesewerkImageDecoder", targets: ["LesewerkImageDecoder"]),
        .executable(name: "LesewerkImageFetcher", targets: ["LesewerkImageFetcher"]),
        .executable(name: "LesewerkQuickLook", targets: ["LesewerkQuickLook"]),
        .library(name: "LesewerkCore", targets: ["LesewerkCore"]),
    ],
    dependencies: [
        // Typesets TeX formulas natively (no WebView, no JavaScript). Pinned:
        // Dependabot proposes updates.
        .package(url: "https://github.com/mgriebling/SwiftMath", exact: "1.8.1"),
        // Draws Mermaid diagrams natively (no WebView, no JavaScript); its
        // layout comes from elk-swift, pinned through Package.resolved.
        .package(url: "https://github.com/lukilabs/beautiful-mermaid-swift", exact: "1.0.4"),
        // Updates: checks the appcast, downloads, verifies and installs
        // through its own XPC services. Pinned like the others.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
    ],
    targets: [
        // The parser of objecthub/swift-markdownkit, vendored without its
        // renderers (see Sources/MarkdownKit/VENDORED.md).
        .target(name: "MarkdownKit", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Parsing with input limits, search, key bindings, link policy.
        .target(
            name: "LesewerkCore",
            dependencies: ["MarkdownKit"]
        ),
        // The macOS app. Built as a plain executable; `make app` wraps it into
        // lesewerk.app (no Xcode project).
        // Draws the document model (SwiftUI), for the app and the Quick Look
        // preview.
        .target(
            name: "LesewerkRender",
            dependencies: [
                "LesewerkCore",
                .product(name: "SwiftMath", package: "SwiftMath"),
                .product(name: "BeautifulMermaid", package: "beautiful-mermaid-swift"),
            ]
        ),
        .executableTarget(
            name: "LesewerkApp",
            dependencies: [
                "LesewerkCore",
                "LesewerkRender",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            // `make app` puts Sparkle.framework into Contents/Frameworks.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // The image decoder service: ImageIO runs only here, in a sandbox
        // without file or network access. `make app` puts it into
        // lesewerk.app/Contents/XPCServices.
        .executableTarget(name: "LesewerkImageDecoder", dependencies: ["LesewerkCore"]),
        // The image fetcher service: downloads images from the web the user
        // asked for, the only process with network access; no files.
        .executableTarget(name: "LesewerkImageFetcher", dependencies: ["LesewerkCore"]),
        // The Quick Look preview extension: an app extension, so its entry
        // point is _NSExtensionMain. `make app` puts it into
        // lesewerk.app/Contents/PlugIns.
        .executableTarget(
            name: "LesewerkQuickLook",
            dependencies: ["LesewerkCore", "LesewerkRender"],
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"]),
                .linkedFramework("QuickLookUI"),
            ]
        ),
        .testTarget(
            name: "LesewerkCoreTests",
            dependencies: ["LesewerkCore"],
            swiftSettings: testSettings
        ),
    ]
)
