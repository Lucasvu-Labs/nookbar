import Foundation

/// A 64-bit fingerprint of an icon: the icon scaled to 8×8 grey pixels, one bit per pixel set when it is at least
/// as bright as the mean. Icons that look alike differ in few bits, so a sync spinner or an error badge shows up
/// as a jump in the Hamming distance.
public struct VisualHash: Hashable, Sendable, Codable {
    public let bits: UInt64

    public init(bits: UInt64) {
        self.bits = bits
    }

    /// `luminance` holds 64 grey values, row by row.
    public init?(luminance: [UInt8]) {
        guard luminance.count == 64 else { return nil }
        let mean = luminance.reduce(0) { $0 + Int($1) } / 64
        var bits: UInt64 = 0
        for (index, value) in luminance.enumerated() where Int(value) >= mean {
            bits |= 1 << UInt64(index)
        }
        self.bits = bits
    }

    public func distance(to other: VisualHash) -> Int {
        (bits ^ other.bits).nonzeroBitCount
    }

    /// The spec's threshold: more than 12 differing bits is a real change (RULE-08).
    public static let changeThreshold = 12

    public func hasChanged(from previous: VisualHash) -> Bool {
        distance(to: previous) > Self.changeThreshold
    }
}
