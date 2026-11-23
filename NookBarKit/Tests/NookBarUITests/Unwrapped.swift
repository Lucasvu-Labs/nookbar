/// A fixture's value, so a test needs no force unwrap outside an `@Test` function, which Xcode 26's swift-format flags
/// even in a Swift Testing file; a nil stops the run at the line that gave it, as `!` would. Nonisolated, so that the
/// nonisolated fakes can call it too.
nonisolated func unwrapped<Value>(_ value: Value?, file: StaticString = #file, line: UInt = #line) -> Value {
    guard let value else { preconditionFailure("A test fixture was nil", file: file, line: line) }
    return value
}
