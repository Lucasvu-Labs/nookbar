import os

/// NookBar's loggers, under the subsystem that `make logs` follows.
public enum NookBarLog {
    public static let subsystem = "com.lucasvu-labs.nookbar"
    public static let app = Logger(subsystem: subsystem, category: "app")
    public static let scanner = Logger(subsystem: subsystem, category: "scanner")
}
