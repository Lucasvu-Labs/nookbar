// swift-tools-version: 6.2
import PackageDescription

// Same concurrency defaults as the app target (Xcode's "Approachable Concurrency"), and warnings fail the build as
// they do in the app target (ADR-FURL-2026-11-03-003).
let common: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .treatAllWarnings(as: .error),
]
let mainActorByDefault = common + [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "NookBarKit",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "NookBarCore", targets: ["NookBarCore"]),
        .library(name: "NookBarPlatform", targets: ["NookBarPlatform"]),
        .library(name: "NookBarUI", targets: ["NookBarUI"]),
        .library(name: "NookBarScannerInterface", targets: ["NookBarScannerInterface"]),
        .library(name: "NookBarStorage", targets: ["NookBarStorage"]),
        .library(name: "NookBarScanning", targets: ["NookBarScanning"]),
    ],
    targets: [
        // Domain values, pure rules and the ports the other modules implement. Foundation only.
        .target(name: "NookBarCore", swiftSettings: common),
        // macOS adapters behind the NookBarCore ports: processes, defaults, XPC, logging.
        .target(
            name: "NookBarPlatform",
            dependencies: ["NookBarCore", "NookBarScannerInterface"],
            swiftSettings: common
        ),
        // The status item, menus and Settings. Depends on NookBarCore only, never on NookBarPlatform.
        .target(
            name: "NookBarUI",
            dependencies: ["NookBarCore"],
            resources: [.process("Resources")],
            swiftSettings: mainActorByDefault
        ),
        // The XPC contract shared by the app and the NookBarScanner service.
        .target(name: "NookBarScannerInterface", swiftSettings: common),
        // NookBar's data files in the folder it is given: versions, atomic writes, set-aside copies, session.lock.
        .target(name: "NookBarStorage", dependencies: ["NookBarCore"], swiftSettings: common),
        // The Accessibility reads of the NookBarScanner service, which alone links it: no other target calls
        // Accessibility on another app (SCAN-01, ADR-FURL-2026-11-08-001).
        .target(name: "NookBarScanning", dependencies: ["NookBarScannerInterface"], swiftSettings: common),
        .testTarget(name: "NookBarCoreTests", dependencies: ["NookBarCore"], swiftSettings: common),
        .testTarget(
            name: "NookBarPlatformTests",
            dependencies: ["NookBarPlatform", "NookBarCore", "NookBarScannerInterface"],
            swiftSettings: common
        ),
        .testTarget(
            name: "NookBarUITests", dependencies: ["NookBarUI", "NookBarCore"], swiftSettings: mainActorByDefault),
        .testTarget(
            name: "NookBarStorageTests", dependencies: ["NookBarStorage", "NookBarCore"], swiftSettings: common),
        .testTarget(
            name: "NookBarScanningTests", dependencies: ["NookBarScanning", "NookBarScannerInterface"],
            swiftSettings: common),
    ]
)
