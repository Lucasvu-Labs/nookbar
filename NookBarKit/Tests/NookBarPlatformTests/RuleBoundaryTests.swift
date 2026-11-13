import Foundation
import Testing

/// Where the rules may reach macOS (slice 9, INV1, INV2, INV6): each framework or call sits in the one adapter that owns
/// it, so a review finds every process, key and prompt in one file.
@Suite("Rule boundaries")
struct RuleBoundaryTests {
    /// Each token and the files of the shipped code that may hold it.
    static let owners: [(token: String, files: Set<String>)] = [
        ("posix_spawn", ["NookBarKit/Sources/NookBarPlatform/ShellCommandRunner.swift"]),
        ("killpg", ["NookBarKit/Sources/NookBarPlatform/ShellCommandRunner.swift"]),
        ("waitpid", ["NookBarKit/Sources/NookBarPlatform/ShellCommandRunner.swift"]),
        ("Process()", ["NookBarKit/Sources/NookBarPlatform/AppRestarter.swift"]),
        ("/bin/zsh", ["NookBarKit/Sources/NookBarCore/ShellLaunch.swift"]),
        // RULE-14 (SPEC-FURL-2026-11-10-006): an AppleScript runs only as osascript through the shell runner, never in
        // NookBar's own process.
        ("/usr/bin/osascript", ["NookBarKit/Sources/NookBarCore/ShellLaunch.swift"]),
        ("NSAppleScript", []),
        ("OSAScript", []),
        ("NSUserAppleScriptTask", []),
        ("SecItem", ["NookBarKit/Sources/NookBarPlatform/CommandApprovals.swift"]),
        ("import CryptoKit", ["NookBarKit/Sources/NookBarPlatform/CommandApprovals.swift"]),
        ("import CoreWLAN", ["NookBarKit/Sources/NookBarPlatform/WiFiNetwork.swift"]),
        ("import IOBluetooth", ["NookBarKit/Sources/NookBarPlatform/BluetoothDevices.swift"]),
        ("IOPSNotificationCreateRunLoopSource", ["NookBarKit/Sources/NookBarPlatform/PowerSources.swift"]),
        ("import CoreLocation", ["NookBarKit/Sources/NookBarPlatform/SystemPermissions.swift"]),
        ("import CoreBluetooth", ["NookBarKit/Sources/NookBarPlatform/SystemPermissions.swift"]),
    ]

    @Test("processes, the approval key and the rules' frameworks stay in their adapters", .tags(.negative))
    func ownedCalls() throws {
        let files = try SourceScan.shippedFiles()
        var problems: [String] = []
        for (token, owners) in Self.owners {
            for file in files where file.text.contains(token) && !owners.contains(file.path) {
                problems.append("\(file.path): \(token)")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("each owner holds its token, so the check above has something to guard")
    func ownersHoldTheirTokens() throws {
        let files = Dictionary(
            try SourceScan.shippedFiles().map { ($0.path, $0.text) }, uniquingKeysWith: { a, _ in a })
        for (token, owners) in Self.owners {
            for owner in owners {
                #expect(files[owner]?.contains(token) == true, "\(owner) lacks \(token)")
            }
        }
    }
}
