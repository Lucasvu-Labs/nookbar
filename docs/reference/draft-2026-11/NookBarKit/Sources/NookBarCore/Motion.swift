import CoreGraphics
import Foundation

/// The damped spring that slides the dividers: m·x'' + c·x' + k·x = 0 from 0 to 1. With k = 320, c = 28 and m = 1
/// the natural frequency is about 17.9 rad/s and the damping ratio about 0.78, so the drawer settles within 220 ms
/// with a slight overshoot.
public struct SpringCurve: Equatable, Sendable {
    public let stiffness: Double
    public let damping: Double
    public let mass: Double

    public init(stiffness: Double = 320, damping: Double = 28, mass: Double = 1) {
        self.stiffness = stiffness
        self.damping = damping
        self.mass = mass
    }

    public var naturalFrequency: Double { (stiffness / mass).squareRoot() }
    public var dampingRatio: Double { damping / (2 * (stiffness * mass).squareRoot()) }

    /// Progress at `time` seconds, 0 at the start; the caller lands exactly on the target when the animation ends.
    public func progress(at time: Double) -> Double {
        guard time > 0 else { return 0 }
        let omega = naturalFrequency
        let zeta = dampingRatio
        if zeta < 1 {
            let damped = omega * (1 - zeta * zeta).squareRoot()
            let decay = exp(-zeta * omega * time)
            return 1 - decay * (cos(damped * time) + zeta / (1 - zeta * zeta).squareRoot() * sin(damped * time))
        }
        return 1 - exp(-omega * time) * (1 + omega * time)
    }
}

/// The path of a simulated drag: `steps` points eased with (1 − cos(πt)) / 2, ending exactly on `end`.
public enum DragTrajectory {
    public static let steps = 20
    public static let stepInterval: Duration = .milliseconds(6)

    public static func points(from start: CGPoint, to end: CGPoint, steps: Int = DragTrajectory.steps) -> [CGPoint] {
        guard steps > 1 else { return [end] }
        return (1...steps).map { step in
            let t = Double(step) / Double(steps)
            let eased = (1 - cos(Double.pi * t)) / 2
            return CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased)
        }
    }
}

/// Synthetic events Furl posts carry this value ("FURL" in ASCII) in their user data, so Furl's own event
/// monitor ignores them.
public enum SyntheticEvent {
    public static let tag: Int64 = 0x4655_524C
}
