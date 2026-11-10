import ApplicationServices
import Foundation
import NookBarScannerInterface
import Testing

@testable import NookBarScanning

/// An app's extras menu bar in memory, and the presses it got.
final class FakePressReader: AccessibilityPressing {
    var trusted = true
    var items: [ElementAttributes] = []
    var answer: AXError = .success
    private(set) var presses: [Int] = []

    func isTrusted() -> Bool { trusted }
    func extrasBar(of processIdentifier: Int32) -> AccessibilityAnswer<Int> {
        processIdentifier == 42 ? .value(-1) : .error(.cannotComplete)
    }
    func children(of bar: Int) -> AccessibilityAnswer<[Int]> { .value(Array(items.indices)) }
    func attributes(of element: Int) -> AccessibilityAnswer<ElementAttributes> { .value(items[element]) }
    func press(_ element: Int, seconds: Float) -> AXError {
        presses.append(element)
        return answer
    }
}

@Suite("Item press")
struct ItemPressTests {
    @Test("R1.a: the element with the identifier is pressed once")
    func pressByIdentifier() {
        let reader = FakePressReader()
        reader.items = [ElementAttributes(identifier: "a"), ElementAttributes(identifier: "b", title: "B")]
        let code = ItemPress(reader: reader).press(processIdentifier: 42, identifier: "b", title: nil, description: nil)
        #expect(code == .pressed)
        #expect(reader.presses == [1])
    }

    @Test("an item without an identifier is found by its title and description")
    func pressByTitle() {
        let reader = FakePressReader()
        reader.items = [ElementAttributes(title: "Wi-Fi", description: "Wi-Fi"), ElementAttributes(title: "Clock")]
        let code = ItemPress(reader: reader).press(
            processIdentifier: 42, identifier: nil, title: "Wi-Fi", description: "Wi-Fi")
        #expect(code == .pressed)
        #expect(reader.presses == [0])
    }

    @Test(
        "R1.b: kAXErrorCannotComplete is timed out, any other error is failed, and nothing is retried", .tags(.negative)
    )
    func errors() {
        let reader = FakePressReader()
        reader.items = [ElementAttributes(identifier: "a")]
        reader.answer = .cannotComplete
        let press = ItemPress(reader: reader)
        #expect(press.press(processIdentifier: 42, identifier: "a", title: nil, description: nil) == .timedOut)
        reader.answer = .actionUnsupported
        #expect(
            press.press(processIdentifier: 42, identifier: "a", title: nil, description: nil)
                == .failed(AXError.actionUnsupported.rawValue))
        #expect(reader.presses == [0, 0])
    }

    @Test("R1.c, R1.e: no match, two matches, another process or no trust press nothing", .tags(.negative))
    func nothingPressed() {
        let reader = FakePressReader()
        reader.items = [ElementAttributes(title: "Twin"), ElementAttributes(title: "Twin")]
        let press = ItemPress(reader: reader)
        #expect(press.press(processIdentifier: 42, identifier: "gone", title: nil, description: nil) == .notFound)
        #expect(press.press(processIdentifier: 42, identifier: nil, title: "Twin", description: nil) == .notFound)
        #expect(press.press(processIdentifier: 7, identifier: nil, title: "Twin", description: nil) == .notFound)
        reader.trusted = false
        #expect(press.press(processIdentifier: 42, identifier: nil, title: "Twin", description: nil) == .notTrusted)
        #expect(reader.presses.isEmpty)
    }

    @Test(
        "a press that would start more than 400 ms after the app asked is not sent: the app has given up",
        .tags(.negative))
    func tooLate() {
        let reader = FakePressReader()
        reader.items = [ElementAttributes(identifier: "a")]
        let press = ItemPress(reader: reader)
        let late = ContinuousClock.now - .seconds(1)
        #expect(
            press.press(processIdentifier: 42, identifier: "a", title: nil, description: nil, requestedAt: late)
                == .timedOut)
        #expect(reader.presses.isEmpty)
        #expect(
            press.press(processIdentifier: 42, identifier: "a", title: nil, description: nil, requestedAt: .now)
                == .pressed)
        #expect(reader.presses == [0])
    }

    @Test("the press code crosses XPC as one number and back")
    func wire() {
        for code in [PressCode.pressed, .notFound, .notTrusted, .timedOut, .failed(-25205)] {
            #expect(PressCode(wire: code.wire) == code)
        }
    }
}
