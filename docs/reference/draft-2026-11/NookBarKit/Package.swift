// swift-tools-version: 6.2
import PackageDescription

// Same concurrency defaults as the app target (Xcode's "Approachable Concurrency").
let concurrency: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "NookBarKit",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NookBarCore", targets: ["NookBarCore"]),
        .library(name: "NookBarStorage", targets: ["NookBarStorage"]),
        .library(name: "NookBarPlatform", targets: ["NookBarPlatform"]),
        .library(name: "NookBarUI", targets: ["NookBarUI"]),
        .library(name: "NookBarScannerInterface", targets: ["NookBarScannerInterface"]),
    ],
    targets: [
        // Domain types and the ports the other modules implement. Foundation only, no AppKit.
        .target(name: "NookBarCore", swiftSettings: concurrency),
        // Settings, profiles, rules, NookBar's own items, the rule log and the crash marker as JSON files.
        .target(name: "NookBarStorage", dependencies: ["NookBarCore"], swiftSettings: concurrency),
        // macOS adapters behind the NookBarCore ports: Accessibility, window server, events, XPC clients.
        .target(
            name: "NookBarPlatform",
            dependencies: ["NookBarCore", "NookBarScannerInterface"],
            swiftSettings: concurrency
        ),
        // Status item, settings and other screens. Depends on NookBarCore ports only, never on NookBarPlatform.
        .target(
            name: "NookBarUI",
            dependencies: ["NookBarCore"],
            resources: [.process("Resources")],
            swiftSettings: concurrency + [.defaultIsolation(MainActor.self)]
        ),
        // The XPC contract shared by the app and the NookBarScanner service.
        .target(name: "NookBarScannerInterface", swiftSettings: concurrency),
        .testTarget(name: "NookBarCoreTests", dependencies: ["NookBarCore"], swiftSettings: concurrency),
        .testTarget(
            name: "NookBarStorageTests",
            dependencies: ["NookBarStorage", "NookBarCore"],
            swiftSettings: concurrency
        ),
        .testTarget(
            name: "NookBarPlatformTests",
            dependencies: ["NookBarPlatform", "NookBarScannerInterface", "NookBarCore"],
            swiftSettings: concurrency
        ),
        .testTarget(name: "NookBarUITests", dependencies: ["NookBarUI", "NookBarCore"], swiftSettings: concurrency),
    ]
)
