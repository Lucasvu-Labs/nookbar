import AppKit
import Foundation
import NookBarCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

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

/// What Settings › Advanced says after Export Backup… or Import Backup… (`SPEC-FURL-2026-11-18-003` R5).
public enum BackupMessage: Equatable, Sendable {
    case exported
    case imported
    case importFailed(BackupImportError)
    case fileFailed

    var text: String {
        switch self {
        case .exported:
            String(
                localized:
                    "Backup exported. Shell and AppleScript rules require re-approval on the Mac that imports it.",
                bundle: .module)
        case .imported:
            String(
                localized:
                    "Backup imported. Approve any shell or AppleScript rules in Settings › Rules before they run.",
                bundle: .module)
        case .importFailed(.tooLarge):
            String(localized: "The backup file is larger than 2 MB, so NookBar did not read it.", bundle: .module)
        case .importFailed(.unreadable):
            String(localized: "The file is not a valid NookBar backup.", bundle: .module)
        case .importFailed(.unsupportedVersion(let version)):
            String(
                localized: "This backup comes from a newer NookBar (version \(version)). Update NookBar to import it.",
                bundle: .module)
        case .importFailed(.tooManyProfiles(let count)):
            String(localized: "This backup contains \(count) profiles; NookBar keeps at most 50.", bundle: .module)
        case .importFailed(.invalidProfile):
            String(
                localized: "One of the profiles in the backup has invalid names, symbols or duplicate items.",
                bundle: .module)
        case .importFailed(.tooManyRules(let count)):
            String(localized: "This backup contains \(count) rules; NookBar keeps at most 200.", bundle: .module)
        case .fileFailed:
            String(localized: "NookBar could not read or write that backup file.", bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .exported, .imported: "checkmark.circle"
        default: "exclamationmark.triangle"
        }
    }
}

/// Settings › Advanced's backup model (`SPEC-FURL-2026-11-18-003` R5): exports and imports `NookBarBackup` through
/// `ProfileFileAccessing`, preserving the target Mac's `welcome`, `permissions`, `layoutUnsettled` and `ProfileState`.
@Observable
public final class BackupModel {
    public private(set) var message: BackupMessage?

    @ObservationIgnored private let files: any ProfileFileAccessing
    @ObservationIgnored private let settingsStore: any SettingsStoring
    @ObservationIgnored private let ownItems: OwnItemsController
    @ObservationIgnored private let layout: LayoutController
    @ObservationIgnored private let rules: RulesController
    @ObservationIgnored private let reloadSettings: @MainActor () -> Void
    @ObservationIgnored private let onPruneShortcuts: @MainActor (Set<UUID>) -> Void

    public init(
        files: any ProfileFileAccessing, settingsStore: any SettingsStoring, ownItems: OwnItemsController,
        layout: LayoutController, rules: RulesController,
        reloadSettings: @escaping @MainActor () -> Void = {},
        onPruneShortcuts: @escaping @MainActor (Set<UUID>) -> Void = { _ in }
    ) {
        self.files = files
        self.settingsStore = settingsStore
        self.ownItems = ownItems
        self.layout = layout
        self.rules = rules
        self.reloadSettings = reloadSettings
        self.onPruneShortcuts = onPruneShortcuts
    }

    public func exportBackup(to url: URL) {
        // Typed apart: Xcode 26's compiler, which CI runs, is slow on the `??` inside the call.
        let profiles: ProfileSet = layout.profiles ?? ProfileSet(profiles: [])
        let ruleSet = RuleSet(rules: rules.rules)
        let snapshot = BackupSnapshot(
            settings: settingsStore.settings, profiles: profiles, ownItems: ownItems.items, rules: ruleSet)
        do {
            let data = try NookBarBackup.export(snapshot)
            try files.write(data, to: url)
            message = .exported
        } catch {
            message = .fileFailed
        }
    }

    public func importBackup(from url: URL) async {
        let data: Data
        do {
            data = try files.read(url, limit: NookBarBackup.largestFile)
        } catch ProfileImportError.tooLarge {
            message = .importFailed(.tooLarge)
            return
        } catch let error as BackupImportError {
            message = .importFailed(error)
            return
        } catch {
            message = .fileFailed
            return
        }

        switch NookBarBackup.read(data) {
        case .failure(let error):
            message = .importFailed(error)
        case .success(let snapshot):
            let current = settingsStore.settings
            var merged = snapshot.settings
            merged.welcome = current.welcome
            merged.permissions = current.permissions
            merged.profiles = current.profiles
            merged.layoutUnsettled = current.layoutUnsettled
            settingsStore.update(merged)

            ownItems.replaceAll(snapshot.ownItems)
            layout.replaceProfiles(snapshot.profiles)
            if settingsStore.settings.appearance != snapshot.settings.appearance {
                var pinned = settingsStore.settings
                pinned.appearance = snapshot.settings.appearance
                settingsStore.update(pinned)
            }
            onPruneShortcuts(Set(snapshot.profiles.profiles.map(\.id)))
            reloadSettings()
            await rules.replaceRuleSet(snapshot.rules)
            message = .imported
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

/// Settings › Advanced (R4 of slice 13, SPEC-FURL-2026-11-18-003 R5).
struct AdvancedPane: View {
    @Bindable var spacing: SpacingModel
    var backup: BackupModel?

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
            if let backup {
                BackupSection(backup: backup)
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

private struct BackupSection: View {
    @Bindable var backup: BackupModel

    var body: some View {
        Section(String(localized: "Configuration Backup", bundle: .module)) {
            Text(
                "Back up or restore all settings, profiles, spacers, groups, widgets and rules in one file. Shell and AppleScript approvals stay on this Mac only.",
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(String(localized: "Export Backup…", bundle: .module)) { exportBackup() }
                Button(String(localized: "Import Backup…", bundle: .module)) { importBackup() }
                Spacer()
            }
            if let message = backup.message {
                Label(message.text, systemImage: message.symbol)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = NookBarBackup.fileName
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            backup.exportBackup(to: url)
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { @MainActor in
                await backup.importBackup(from: url)
            }
        }
    }
}
