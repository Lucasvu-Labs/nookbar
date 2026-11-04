import NookBarCore
import Testing

@Suite("Synthetic event tag")
struct SyntheticEventTagTests {
    @Test("every event NookBar posts carries 0x4E4F4F4B, ASCII NOOK")
    func tagSpellsNook() {
        #expect(SyntheticEvent.tag == 0x4E4F_4F4B)
        let bytes = withUnsafeBytes(of: UInt32(truncatingIfNeeded: SyntheticEvent.tag).bigEndian, Array.init)
        #expect(String(decoding: bytes, as: UTF8.self) == "NOOK")
    }
}
