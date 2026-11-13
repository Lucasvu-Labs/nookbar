import CryptoKit
import Foundation
import NookBarCore
import NookBarPlatform
import Synchronization
import Testing

/// A key store in memory that counts its reads and creates; nothing here reaches the keychain (AGENTS.md: agents never
/// run the real keychain adapter).
final class FakeKeyStore: ApprovalKeyStoring {
    struct State {
        var key: Data?
        var reads = 0
        var creates = 0
        var readFailure: Int32?
        var createFailure: Int32?
        /// Another copy of NookBar makes this key between our read and our create.
        var raceKey: Data?
    }

    let state: Mutex<State>

    init(key: Data? = nil) {
        state = Mutex(State(key: key))
    }

    func read() throws -> Data? {
        try state.withLock { state in
            state.reads += 1
            if let failure = state.readFailure {
                throw ApprovalError.keychain(failure)
            }
            return state.key
        }
    }

    func create(_ key: Data) throws -> Bool {
        try state.withLock { state in
            state.creates += 1
            if let failure = state.createFailure {
                throw ApprovalError.keychain(failure)
            }
            if let race = state.raceKey {
                state.key = race
                return false
            }
            guard state.key == nil else { return false }
            state.key = key
            return true
        }
    }

    var reads: Int { state.withLock(\.reads) }
    var creates: Int { state.withLock(\.creates) }
}

/// Approvals of shell commands (R4 of slice 9, RULE-11, ADR-FURL-2026-10-22-005).
@Suite("Command approvals")
struct CommandApprovalsTests {
    static let keyA = Data(repeating: 0xA1, count: 32)
    static let keyB = Data(repeating: 0xB2, count: 32)

    @Test("an approval verifies for its exact command only, as HMAC-SHA256 of the signed message (R4)")
    func exactCommand() async throws {
        let store = FakeKeyStore()
        let approvals = CommandApprovals(keys: store, newKey: { Self.keyA })
        let approval = try await approvals.approve("pgrep -x Slack")
        let expected = Data(
            HMAC<SHA256>.authenticationCode(
                for: CommandText.signedMessage("pgrep -x Slack"), using: SymmetricKey(data: Self.keyA)))
        #expect(approval == expected)
        #expect(await approvals.verify("pgrep -x Slack", approval: approval))
        #expect(await !approvals.verify("pgrep -x Slack ", approval: approval))
        #expect(await !approvals.verify("pgrep -x Mail", approval: approval))
        #expect(store.creates == 1)
    }

    @Test(
        "an AppleScript approval verifies for its script and target only, never as a shell command (R1.d of SPEC-FURL-2026-11-10-006)",
        .tags(.negative))
    func appleScriptApprovals() async throws {
        let approvals = CommandApprovals(keys: FakeKeyStore(key: Self.keyA))
        let approval = try await approvals.approve(.appleScript("return true", target: "com.apple.Music"))
        #expect(await approvals.verify(.appleScript("return true", target: "com.apple.Music"), approval: approval))
        #expect(await !approvals.verify(.appleScript("return true", target: "com.apple.TV"), approval: approval))
        #expect(await !approvals.verify(.appleScript("return false", target: "com.apple.Music"), approval: approval))
        #expect(await !approvals.verify(.shell("return true"), approval: approval))
        let shell = try await approvals.approve("return true")
        #expect(await !approvals.verify(.appleScript("return true", target: "com.apple.Music"), approval: shell))
    }

    @Test("a shell approval made before AppleScript rules still verifies: the signed bytes did not change (R1.d)")
    func oldShellApprovals() async {
        let old = Data(
            HMAC<SHA256>.authenticationCode(
                for: Data("com.lucasvu-labs.nookbar.script-rule.v1\npgrep -x Slack".utf8),
                using: SymmetricKey(data: Self.keyA)))
        let approvals = CommandApprovals(keys: FakeKeyStore(key: Self.keyA))
        #expect(await approvals.verify("pgrep -x Slack", approval: old))
        #expect(await approvals.verify(.shell("pgrep -x Slack"), approval: old))
    }

    @Test("an approval made under another key does not verify", .tags(.negative))
    func otherKey() async throws {
        let approval = try await CommandApprovals(keys: FakeKeyStore(key: Self.keyB), newKey: { Self.keyB })
            .approve("true")
        let approvals = CommandApprovals(keys: FakeKeyStore(key: Self.keyA), newKey: { Self.keyA })
        #expect(await !approvals.verify("true", approval: approval))
    }

    @Test("a rule without an approval is not approved and no key is read (R4.d)", .tags(.negative))
    func noApprovalReadsNothing() async {
        let store = FakeKeyStore(key: Self.keyA)
        let approvals = CommandApprovals(keys: store, newKey: { Self.keyA })
        #expect(await !approvals.verify("true", approval: nil))
        #expect(store.reads == 0)
        #expect(store.creates == 0)
    }

    @Test("checking an approval with no key makes none (R4.f)", .tags(.negative))
    func checkingMakesNoKey() async {
        let store = FakeKeyStore()
        let approvals = CommandApprovals(keys: store, newKey: { Self.keyA })
        #expect(await !approvals.verify("true", approval: Data(repeating: 1, count: 32)))
        #expect(store.creates == 0)
        #expect(store.state.withLock(\.key) == nil)
    }

    @Test("two approvals at once with no key make one key, and both verify (R4.g)")
    func oneKeyUnderConcurrency() async throws {
        let store = FakeKeyStore()
        let counter = Mutex(0)
        let approvals = CommandApprovals(
            keys: store,
            newKey: {
                let made = counter.withLock { count in
                    count += 1
                    return count
                }
                return Data(repeating: UInt8(made), count: 32)
            })
        async let first = approvals.approve("true")
        async let second = approvals.approve("false")
        let (one, two) = try await (first, second)
        #expect(store.creates == 1)
        #expect(await approvals.verify("true", approval: one))
        #expect(await approvals.verify("false", approval: two))
    }

    @Test("a key another copy made between the read and the create is the one used")
    func duplicateKey() async throws {
        let store = FakeKeyStore()
        store.state.withLock { $0.raceKey = Self.keyB }
        let approvals = CommandApprovals(keys: store, newKey: { Self.keyA })
        let approval = try await approvals.approve("true")
        #expect(
            await CommandApprovals(keys: FakeKeyStore(key: Self.keyB), newKey: { Self.keyA }).verify(
                "true", approval: approval))
    }

    @Test("a keychain that refuses makes the approval fail with its status, and nothing verifies", .tags(.negative))
    func keychainFailure() async {
        let store = FakeKeyStore()
        store.state.withLock { $0.createFailure = -25293 }
        let approvals = CommandApprovals(keys: store, newKey: { Self.keyA })
        await #expect(throws: ApprovalError.keychain(-25293)) {
            try await approvals.approve("true")
        }
        store.state.withLock { $0.readFailure = -25308 }
        #expect(await !approvals.verify("true", approval: Data(repeating: 1, count: 32)))
    }
}
