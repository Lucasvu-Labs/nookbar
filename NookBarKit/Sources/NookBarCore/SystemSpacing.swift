import Foundation

/// The item spacing and selection padding NookBar may set for every app (BAR-08, BAR-09; ADR-FURL-2026-11-03-005): the
/// two status item spacing keys in the global domain, for the current host, written only when the user presses Apply
/// Spacing, and only by `SystemSpacingDefaults` in NookBarPlatform.
public struct SystemSpacing: Equatable, Sendable {
    public static let spacingRange = 2...16
    public static let paddingRange = 2...12
    /// Where the steppers start when a key is not set: a suggestion, never written by itself (Q1 of slice 13).
    public static let suggested = SystemSpacing(spacing: 8, padding: 6)

    public private(set) var spacing: Int
    public private(set) var padding: Int

    /// Each value clamped to its range (R1.b).
    public init(spacing: Int, padding: Int) {
        self.spacing = Self.clamp(spacing, Self.spacingRange)
        self.padding = Self.clamp(padding, Self.paddingRange)
    }

    static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

/// The value each key has for macOS now: the current host's, else any host's, as stored; nil while it is not set
/// (R4 of slice 13).
public struct SpacingReading: Equatable, Sendable {
    public var spacing: Int?
    public var padding: Int?

    public init(spacing: Int? = nil, padding: Int? = nil) {
        self.spacing = spacing
        self.padding = padding
    }

    /// The steppers' starting values: each key's value clamped into its range, or the suggestion while it is not set.
    public var startingValues: SystemSpacing {
        SystemSpacing(
            spacing: spacing ?? SystemSpacing.suggested.spacing, padding: padding ?? SystemSpacing.suggested.padding)
    }

    /// Each key's value as the pane and Copy Diagnostics show it, clamped, or nil for macOS's own default.
    public var shownSpacing: Int? {
        spacing.map { SystemSpacing.clamp($0, SystemSpacing.spacingRange) }
    }

    public var shownPadding: Int? {
        padding.map { SystemSpacing.clamp($0, SystemSpacing.paddingRange) }
    }

    /// Copy Diagnostics' line (R4): numbers or "macOS default".
    public var diagnosticsLine: String {
        "System spacing: \(shownSpacing.map(String.init) ?? "macOS default") and "
            + "\(shownPadding.map(String.init) ?? "macOS default")"
    }
}

/// Why Apply or Restore did not take (R1.c of slice 13): domain `NookBar.SystemSpacing`.
public enum SystemSpacingError: Error, Equatable, Sendable, CustomNSError {
    /// `CFPreferencesSynchronize` returned false.
    case notSynchronized
    /// What was read back differs from what was written, or a deleted key is still there.
    case readBackDiffers

    public static var errorDomain: String { "NookBar.SystemSpacing" }

    public var errorCode: Int {
        switch self {
        case .notSynchronized: 1
        case .readBackDiffers: 2
        }
    }

    /// The error as the pane and the log name it.
    public var reference: String {
        "\(Self.errorDomain) \(errorCode)"
    }
}

/// What the `app` log says about the spacing (slice 13): numbers and error codes only.
public enum SpacingEvent: Equatable, Sendable {
    case applied(SystemSpacing)
    case restored
    case notApplied(SystemSpacingError)
    case notRestored(SystemSpacingError)

    public var logLine: String {
        switch self {
        case .applied(let spacing): "System spacing applied: \(spacing.spacing) and \(spacing.padding)"
        case .restored: "System spacing restored"
        case .notApplied(let error): "System spacing not applied: \(error.reference)"
        case .notRestored(let error): "System spacing not restored: \(error.reference)"
        }
    }
}
