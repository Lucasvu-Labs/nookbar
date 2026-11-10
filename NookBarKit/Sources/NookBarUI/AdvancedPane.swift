import NookBarCore
import Observation
import SwiftUI

/// What the pane says after Apply Spacing or Restore Apple's Spacing.
public enum SpacingMessage: Equatable, Sendable {
    case applied
    case restored
    case failed(SystemSpacingError)

    var text: String {
        switch self {
        case .applied:
            String(
                localized: "Applied. Other apps take the new spacing when they restart, or after you log out and in.",
                bundle: .module)
        case .restored:
            String(
                localized: "Restored. Other apps take Apple's spacing when they restart, or after you log out and in.",
                bundle: .module)
        case .failed(let error):
            String(
                format: String(localized: "NookBar could not change the spacing (%@).", bundle: .module),
                error.reference)
        }
    }
}

/// Settings › Advanced's model (BAR-08, BAR-09; D3 of slice 13): two steppers that start at what macOS uses, and the
/// two buttons, the only paths that write the global spacing keys (INV1).
@Observable
public final class SpacingModel {
    public var spacing: Int
    public var padding: Int
    public private(set) var current: SpacingReading
    public private(set) var message: SpacingMessage?

    /// Each change's line for the `app` log: numbers and error codes only.
    @ObservationIgnored public var onEvent: ((SpacingEvent) -> Void)?
    @ObservationIgnored private let store: any SystemSpacingStoring

    public init(store: any SystemSpacingStoring) {
        self.store = store
        let current = store.current()
        self.current = current
        spacing = current.startingValues.spacing
        padding = current.startingValues.padding
    }

    /// The pane is shown: the keys are read again, since they may have changed outside NookBar (Q2).
    public func reload() {
        current = store.current()
        spacing = current.startingValues.spacing
        padding = current.startingValues.padding
    }

    /// Apply Spacing (R1).
    public func apply() {
        let value = SystemSpacing(spacing: spacing, padding: padding)
        do {
            try store.apply(value)
            message = .applied
            onEvent?(.applied(value))
        } catch {
            let failure = error as? SystemSpacingError ?? .notSynchronized
            message = .failed(failure)
            onEvent?(.notApplied(failure))
        }
        current = store.current()
    }

    /// Restore Apple's Spacing (R2).
    public func restore() {
        do {
            try store.restore()
            message = .restored
            onEvent?(.restored)
        } catch {
            let failure = error as? SystemSpacingError ?? .notSynchronized
            message = .failed(failure)
            onEvent?(.notRestored(failure))
        }
        current = store.current()
        spacing = current.startingValues.spacing
        padding = current.startingValues.padding
    }
}

/// Settings › Advanced (R4 of slice 13).
struct AdvancedPane: View {
    @Bindable var spacing: SpacingModel

    var body: some View {
        Form {
            Section(String(localized: "Menu Bar Item Spacing", bundle: .module)) {
                Stepper(value: $spacing.spacing, in: SystemSpacing.spacingRange) {
                    LabeledContent(
                        String(localized: "Item Spacing", bundle: .module),
                        value: String(format: String(localized: "%@ pt", bundle: .module), "\(spacing.spacing)"))
                }
                Stepper(value: $spacing.padding, in: SystemSpacing.paddingRange) {
                    LabeledContent(
                        String(localized: "Selection Padding", bundle: .module),
                        value: String(format: String(localized: "%@ pt", bundle: .module), "\(spacing.padding)"))
                }
                LabeledContent(String(localized: "macOS Uses", bundle: .module), value: Self.uses(spacing.current))
                HStack {
                    Button(String(localized: "Apply Spacing", bundle: .module)) { spacing.apply() }
                    Button(String(localized: "Restore Apple's Spacing", bundle: .module)) { spacing.restore() }
                }
                if let message = spacing.message {
                    Text(message.text)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Text(
                    "Every app's menu bar items use these settings. Other apps take a change when they restart, or after you log out and in.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
                Text(
                    "macOS may ignore these settings in a later version. Restore Apple's Spacing undoes them.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { spacing.reload() }
    }

    /// What macOS uses now: each key's value, or its own default.
    static func uses(_ reading: SpacingReading) -> String {
        let fallback = String(localized: "macOS default", bundle: .module)
        let spacing =
            reading.shownSpacing.map {
                String(format: String(localized: "%@ pt", bundle: .module), "\($0)")
            } ?? fallback
        let padding =
            reading.shownPadding.map {
                String(format: String(localized: "%@ pt", bundle: .module), "\($0)")
            } ?? fallback
        return String(
            format: String(localized: "Spacing %@, padding %@", bundle: .module), spacing, padding)
    }
}
