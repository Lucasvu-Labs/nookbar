import Foundation
import Testing

/// NookBarUI reaches the system only through NookBarCore ports; the adapters live in NookBarPlatform. The package
/// graph already stops `import NookBarPlatform` from building; this also catches direct system calls.
@Suite("NookBarUI boundary")
nonisolated struct UIBoundaryTests {
    static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // NookBarUITests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // NookBarKit
        .appending(path: "Sources/NookBarUI")

    static let forbidden = [
        "import NookBarPlatform", "import NookBarStorage", "import ApplicationServices", "import IOKit",
        "import ScreenCaptureKit",
        "AXUIElement", "AXIsProcessTrusted", "CGEvent", "CGWindowList", "SCShareableContent",
        "Process(", "NSAppleScript", "dlopen", "dlsym", "sysctl",
        "NSXPCConnection", "DistributedNotificationCenter", "UserDefaults.standard",
        // Global shortcuts are Carbon's, in NookBarPlatform's adapter alone (slice 7, INV1).
        "import Carbon", "RegisterEventHotKey", "InstallEventHandler", "SendEventToEventTarget",
        // The files of Export… and Import… go through `ProfileFileAccessing` (slice 8, D4).
        "FileManager", "Data(contentsOf:",
        // The rules' sources, runner and approvals are NookBarPlatform's adapters (slice 9, D4 to D7).
        "import CoreWLAN", "import CoreLocation", "import CoreBluetooth", "import IOBluetooth", "import Security",
        "import CryptoKit", "posix_spawn", "SecItem", "IOPS", "NSWorkspace.didWakeNotification",
        // Status item margin trimming lives behind ControlMarginTrimming in NookBarPlatform (SPEC-FURL-2026-11-24-005 R5).
        "_setInternalItemPadding", "_internalItemPadding",
    ]

    @Test("NookBarUI calls no system service directly")
    func noDirectSystemCalls() throws {
        let enumerator = try #require(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
        let files = enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.count >= 5, "found only \(files.count) Swift files in \(Self.sources.path)")

        var hits: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            hits += Self.forbidden.filter(text.contains).map { "\(file.lastPathComponent): \($0)" }
        }
        #expect(
            hits.isEmpty, "Move these into NookBarPlatform behind a NookBarCore port:\n\(hits.joined(separator: "\n"))")
    }
}
