import AppKit
import Darwin

/// What diagnostics read from the system: versions and counts only (DIAG-01).
public enum SystemFacts {
    /// The macOS version and build, such as `27.2 (26B123)`.
    public static func macOSVersion() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let number =
            "\(version.majorVersion).\(version.minorVersion)"
            + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
        return systemValue("kern.osversion").map { "\(number) (\($0))" } ?? number
    }

    /// The machine's architecture, such as `arm64`.
    public static func architecture() -> String {
        systemValue("hw.machine") ?? "unknown"
    }

    /// How many displays are attached, and whether one has a notch.
    @MainActor
    public static func displays() -> (count: Int, notch: Bool) {
        let screens = NSScreen.screens
        return (screens.count, screens.contains { $0.safeAreaInsets.top > 0 })
    }

    private static func systemValue(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }
}
