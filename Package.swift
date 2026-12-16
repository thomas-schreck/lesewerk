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
        .library(name: "LesewerkCore", targets: ["LesewerkCore"]),
    ],
    dependencies: [
        // Typesets TeX formulas natively (no WebView, no JavaScript). Pinned:
        // Dependabot proposes updates.
        .package(url: "https://github.com/mgriebling/SwiftMath", exact: "1.8.0")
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
        .executableTarget(
            name: "LesewerkApp",
            dependencies: ["LesewerkCore", .product(name: "SwiftMath", package: "SwiftMath")]
        ),
        .testTarget(
            name: "LesewerkCoreTests",
            dependencies: ["LesewerkCore"],
            swiftSettings: testSettings
        ),
    ]
)
