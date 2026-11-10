import Foundation

/// What NookBarScanner's press answered (BAR-15; R1 of slice 14), as one number on the wire, so that the reply needs no
/// class of its own: 0 pressed, 1 not found, 2 not trusted, 3 timed out, and any other value the AXError of the press,
/// which is negative.
public enum PressCode: Equatable, Sendable {
    case pressed
    case notFound
    case notTrusted
    case timedOut
    case failed(Int32)

    public var wire: Int32 {
        switch self {
        case .pressed: 0
        case .notFound: 1
        case .notTrusted: 2
        case .timedOut: 3
        case .failed(let error): error
        }
    }

    public init(wire: Int32) {
        switch wire {
        case 0: self = .pressed
        case 1: self = .notFound
        case 2: self = .notTrusted
        case 3: self = .timedOut
        default: self = .failed(wire)
        }
    }
}
