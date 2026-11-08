import NookBarCore
import Testing

/// The dividers' spring (HIDE-27, R11).
@Suite("Spring curve")
struct SpringCurveTests {
    @Test("the curve starts at 0, rises without falling back to 0.22 s, and ends within 0.002 of 1")
    func dividers() {
        let curve = SpringCurve.dividers
        #expect(curve.progress(at: 0) == 0)
        var previous = 0.0
        for millisecond in 1...220 {
            let value = curve.progress(at: Double(millisecond) / 1000)
            #expect(value >= previous, "at \(millisecond) ms")
            previous = value
        }
        let end = curve.progress(at: SpringCurve.dividerDuration)
        #expect(abs(end - 1) <= 0.002)
        #expect(end > 0.998 && end < 0.999)
    }

    @Test("the spring is the one the spec names")
    func parameters() {
        #expect(SpringCurve.dividers == SpringCurve(stiffness: 320, damping: 28, mass: 1))
        #expect(SpringCurve.dividerDuration == 0.22)
    }
}
