import Foundation
import NookBarCore
import NookBarPlatform
import Testing
import os

/// A key store in memory that can refuse, like a keychain the user said no to.
final class MemoryKeyStore: ApprovalKeyStoring {
    private let state: OSAllocatedUnfairLock<(key: Data?, refuses: Bool, adds: Int)>

    init(key: Data? = nil, refuses: Bool = false) {
        state = OSAllocatedUnfairLock(initialState: (key, refuses, 0))
    }

    var key: Data? { state.withLock { $0.key } }
    var adds: Int { state.withLock { $0.adds } }

    func readKey() -> Data? { state.withLock { $0.refuses ? nil : $0.key } }

    func addKey(_ key: Data) -> Bool {
        state.withLock { state in
            guard !state.refuses, state.key == nil else { return false }
            state.key = key
            state.adds += 1
            return true
        }
    }
}

@Suite("CommandApprovals")
struct CommandApprovalsTests {
    @Test("an approval holds for exactly the command it was made for")
    func exactCommand() async throws {
        let approvals = CommandApprovals(store: MemoryKeyStore())
        let approval = try #require(await approvals.approve("pgrep -x zoom.us"))

        let same = await approvals.isApproved("pgrep -x zoom.us", approval: approval)
        let upperHex = await approvals.isApproved("pgrep -x zoom.us", approval: approval.uppercased())
        let trailingSpace = await approvals.isApproved("pgrep -x zoom.us ", approval: approval)
        let otherCase = await approvals.isApproved("pgrep -x Zoom.us", approval: approval)
        let missing = await approvals.isApproved("pgrep -x zoom.us", approval: nil)
        let short = await approvals.isApproved("pgrep -x zoom.us", approval: String(approval.dropLast(2)))
        let notHex = await approvals.isApproved("pgrep -x zoom.us", approval: "zz" + approval.dropFirst(2))

        #expect(approval.count == 64)
        #expect(same && upperHex)
        #expect(!trailingSpace && !otherCase && !missing && !short && !notHex)
    }

    @Test("checking never makes a key, and an approval made with another key does not hold")
    func otherKey() async throws {
        let empty = MemoryKeyStore()
        let checked = await CommandApprovals(store: empty).isApproved(
            "true", approval: String(repeating: "0", count: 64))
        #expect(!checked)
        #expect(empty.key == nil)

        let approval = try #require(await CommandApprovals(store: MemoryKeyStore()).approve("true"))
        let elsewhere = CommandApprovals(store: MemoryKeyStore(key: Data(repeating: 7, count: 32)))
        let accepted = await elsewhere.isApproved("true", approval: approval)
        #expect(!accepted)
    }

    @Test("a keychain that refuses, or holds a key of the wrong size, gives no approval")
    func noKey() async {
        let refused = await CommandApprovals(store: MemoryKeyStore(refuses: true)).approve("true")
        let wrongSize = await CommandApprovals(store: MemoryKeyStore(key: Data(count: 16))).approve("true")
        #expect(refused == nil)
        #expect(wrongSize == nil)
    }

    @Test("approvals made at the same time share the one key that was saved")
    func oneKey() async throws {
        let store = MemoryKeyStore()
        let approvals = CommandApprovals(store: store)
        async let first = approvals.approve("first")
        async let second = approvals.approve("second")
        let (a, b) = await (first, second)
        let firstApproval = try #require(a)
        let secondApproval = try #require(b)

        let firstHolds = await approvals.isApproved("first", approval: firstApproval)
        let secondHolds = await CommandApprovals(store: store).isApproved("second", approval: secondApproval)
        #expect(store.adds == 1)
        #expect(firstHolds && secondHolds)
    }
}
