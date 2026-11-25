import AppKit
import NookBarCore
import NookBarPlatform
import Testing

/// R1, R5, INV3 of `SPEC-FURL-2026-11-24-005`: the one shipped adapter for `-[NSStatusItem _setInternalItemPadding:]`,
/// its runtime availability and signature check, and the source boundary check.
@Suite("Status item margin trimmer")
@MainActor
struct StatusItemMarginTrimmerTests {
    static let adapter = "NookBarKit/Sources/NookBarPlatform/StatusItemMarginTrimmer.swift"
    static let privateTokens = ["_setInternalItemPadding", "_internalItemPadding"]

    private final class ValidTarget: NSObject {
        var paddings: [CGFloat] = []

        @objc(_setInternalItemPadding:)
        func setInternalPadding(_ padding: CGFloat) {
            paddings.append(padding)
        }
    }

    private final class WrongSignatureTarget: NSObject {
        var called = false

        @objc(_setInternalItemPadding:)
        func setInternalPadding(_ object: AnyObject?) {
            called = true
        }
    }

    private final class MissingSelectorTarget: NSObject {}

    @Test("R1.a: probes NSStatusItem on macOS 27.2 and applies 64 pt when trimmed and 0 pt when untrimmed")
    func trimsValidTargetAndProbesAppKit() {
        #expect(StatusItemMarginTrimmer().isAvailable)
        let trimmer = StatusItemMarginTrimmer(targetClass: ValidTarget.self)
        #expect(trimmer.isAvailable)
        let target = ValidTarget()
        #expect(trimmer.setTrimmed(true, on: target))
        #expect(trimmer.setTrimmed(false, on: target))
        #expect(target.paddings == [64.0, 0.0])
    }

    @Test(
        "R1.b: missing selector, wrong encoding or wrong instance reports unavailable and calls nothing",
        .tags(.negative))
    func refusesInvalidTargets() {
        let missing = StatusItemMarginTrimmer(targetClass: MissingSelectorTarget.self)
        #expect(!missing.isAvailable)
        #expect(!missing.setTrimmed(true, on: MissingSelectorTarget()))

        let wrongSig = StatusItemMarginTrimmer(targetClass: WrongSignatureTarget.self)
        #expect(!wrongSig.isAvailable)
        let badTarget = WrongSignatureTarget()
        #expect(!wrongSig.setTrimmed(true, on: badTarget))
        #expect(!badTarget.called)

        let valid = StatusItemMarginTrimmer(targetClass: ValidTarget.self)
        #expect(!valid.setTrimmed(true, on: MissingSelectorTarget()))
        #expect(!UntrimmedControlMargins().isAvailable)
        #expect(!UntrimmedControlMargins().setTrimmed(true, on: ValidTarget()))
    }

    @Test(
        "R5.a, INV3: only StatusItemMarginTrimmer.swift in shipped code names the private padding selector",
        .tags(.negative))
    func onlyTheAdapterNamesPrivateSelector() throws {
        let files = try SourceScan.shippedFiles()
        var outside: [String] = []
        for file in files where file.path != Self.adapter {
            for token in Self.privateTokens where file.text.contains(token) {
                outside.append("\(file.path): \(token)")
            }
        }
        #expect(outside.isEmpty, "\(outside.joined(separator: "\n"))")
        let adapterFile = try #require(files.first { $0.path == Self.adapter })
        #expect(adapterFile.text.contains("_setInternalItemPadding:"))
    }
}
