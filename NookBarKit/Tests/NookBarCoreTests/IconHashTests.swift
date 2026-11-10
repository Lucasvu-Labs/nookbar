import Foundation
import NookBarCore
import Testing

@Suite("Icon hash")
struct IconHashTests {
    /// A glyph: a dark square on a light ground, 8 × 8.
    static let glyph: [UInt8] = (0..<64).map { index in
        let (row, column) = (index / 8, index % 8)
        return (2...5).contains(row) && (2...5).contains(column) ? 20 : 230
    }

    @Test("a picture's 64 grey levels give one bit for each level above their mean")
    func bits() throws {
        let hash = try #require(IconHash(grays: Self.glyph))
        #expect(hash.bits.nonzeroBitCount == 48)
        #expect(IconHash(grays: Array(repeating: 9, count: 63)) == nil)
    }

    @Test("R2.a: a badge over the top right of the glyph, 16 bits away, is a change")
    func badge() throws {
        let old = try #require(IconHash(grays: Self.glyph))
        var badged = Self.glyph
        for index in 0..<64 where index / 8 < 5 && index % 8 >= 3 {
            badged[index] = 60
        }
        let new = try #require(IconHash(grays: badged))
        #expect(new.distance(to: old) > IconHash.threshold)
        #expect(IconHash.changed(from: old, to: new))
    }

    @Test("R2.b: the same glyph on a bar of the other tint is no change", .tags(.negative))
    func tint() throws {
        let old = try #require(IconHash(grays: Self.glyph))
        let inverted = try #require(IconHash(grays: Self.glyph.map { 255 - $0 }))
        #expect(inverted.distance(to: old.complement) <= 3)
        #expect(!IconHash.changed(from: old, to: inverted))
        #expect(!IconHash.changed(from: old, to: old))
    }
}
