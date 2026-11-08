import Foundation

/// A damped spring that settles a value from 0 towards 1 (HIDE-27): the dividers' lengths follow it.
public struct SpringCurve: Equatable, Sendable {
    public var stiffness: Double
    public var damping: Double
    public var mass: Double

    /// The dividers' spring and how long a change takes; the value is set to its target once this time has passed.
    public static let dividers = SpringCurve(stiffness: 320, damping: 28, mass: 1)
    public static let dividerDuration = 0.22

    public init(stiffness: Double, damping: Double, mass: Double) {
        self.stiffness = stiffness
        self.damping = damping
        self.mass = mass
    }

    /// How far the value has gone `seconds` after the change began, from 0.
    public func progress(at seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        let omega = (stiffness / mass).squareRoot()
        let zeta = damping / (2 * (stiffness * mass).squareRoot())
        guard zeta < 1 else {
            // Critically damped or slower: no overshoot.
            return 1 - exp(-omega * seconds) * (1 + omega * seconds)
        }
        let damped = omega * (1 - zeta * zeta).squareRoot()
        return 1 - exp(-zeta * omega * seconds)
            * (cos(damped * seconds) + zeta * omega / damped * sin(damped * seconds))
    }
}
