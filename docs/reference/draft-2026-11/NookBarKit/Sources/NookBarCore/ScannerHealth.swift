/// What the FurlScanner XPC service answered when asked whether it is alive.
public enum ScannerHealth: Sendable, Equatable {
    case running(version: String)
    /// No answer before the timeout, or the connection failed.
    case unreachable
}

/// Checks the FurlScanner service without ever blocking the caller for longer than its timeout.
public protocol ScannerHealthChecking: Sendable {
    func health() async -> ScannerHealth
}
