import Foundation
import os

/// Furl's logs, under one subsystem so `make logs` can stream them. User data stays private by default.
public enum FurlLog {
    public static let subsystem = "com.lucasvu-labs.nookbar"
    public static let menuBar = Logger(subsystem: subsystem, category: "menuBar")
    public static let scan = Logger(subsystem: subsystem, category: "scan")
    public static let move = Logger(subsystem: subsystem, category: "move")
    public static let click = Logger(subsystem: subsystem, category: "click")
    public static let rules = Logger(subsystem: subsystem, category: "rules")
    public static let hotKeys = Logger(subsystem: subsystem, category: "hotKeys")
    public static let capture = Logger(subsystem: subsystem, category: "capture")
    public static let launch = Logger(subsystem: subsystem, category: "launch")
}
