import AppKit
import NookBarCore
import SwiftUI

/// What a key press means to the shortcut recorder (SEARCH-05, R5 of slice 7): Escape without a modifier cancels,
/// Delete or Forward Delete without one clears, anything else is the shortcut to check.
enum RecorderKey: Equatable {
    case cancel
    case clear
    case combo(KeyCombo)

    /// The key press with the virtual key code `keyCode` and the modifier keys `flags`.
    static func from(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> RecorderKey {
        var modifiers: KeyModifiers = []
        if flags.contains(.command) {
            modifiers.insert(.command)
        }
        if flags.contains(.control) {
            modifiers.insert(.control)
        }
        if flags.contains(.option) {
            modifiers.insert(.option)
        }
        if flags.contains(.shift) {
            modifiers.insert(.shift)
        }
        let code = UInt32(keyCode)
        if modifiers.isEmpty, code == KeyCode.escape {
            return .cancel
        }
        if modifiers.isEmpty, code == KeyCode.delete || code == KeyCode.forwardDelete {
            return .clear
        }
        return .combo(KeyCombo(keyCode: code, modifiers: modifiers))
    }
}

extension ShortcutAction {
    /// An item's name when no reading names it: its key's name, else its app's bundle.
    nonisolated static func keyName(_ key: ItemKey) -> String {
        key.name ?? key.bundleIdentifier
    }

    /// A profile's name when no profile names it any more.
    nonisolated static func unknownProfile(_ id: UUID) -> String {
        String(localized: "Profile", bundle: .module)
    }

    /// The action's name in Settings, an item's from `itemName` (R5.e) and a profile's from `profileName`, so that a
    /// renamed profile shows its new name (R8.b of slice 8); never logged.
    func title(
        itemName: (ItemKey) -> String = ShortcutAction.keyName,
        profileName: (UUID) -> String = ShortcutAction.unknownProfile
    ) -> String {
        switch self {
        case .toggleHidden: String(localized: "Show or Hide Hidden Items", bundle: .module)
        case .toggleAlwaysHidden: String(localized: "Show or Hide Always Hidden Items", bundle: .module)
        case .secondaryBar: String(localized: "Secondary Bar", bundle: .module)
        case .quickSearch: String(localized: "Quick Search", bundle: .module)
        case .hideIcon: String(localized: "Show or Hide NookBar's Icon", bundle: .module)
        case .focusMode: String(localized: "Focus Mode", bundle: .module)
        case .navigate: String(localized: "Navigate the Menu Bar", bundle: .module)
        case .profile(let id): profileName(id)
        case .item(let key): itemName(key)
        }
    }

    var title: String { title() }
}

extension ShortcutRefusal {
    /// Why the recorder refused the keys (R5.d, R5.e), naming the action, the profile or the item that has them.
    func text(
        itemName: (ItemKey) -> String = ShortcutAction.keyName,
        profileName: (UUID) -> String = ShortcutAction.unknownProfile
    ) -> String {
        switch self {
        case .needsCommandOrControl:
            String(localized: "Use ⌘ or ⌃ in a shortcut.", bundle: .module)
        case .reserved:
            String(localized: "macOS or apps use these keys. Choose others.", bundle: .module)
        case .taken(let action):
            String(
                localized: "These keys are already \(action.title(itemName: itemName, profileName: profileName))'s.",
                bundle: .module)
        }
    }

    var text: String { text() }
}

extension ShortcutStatus {
    /// What the row says about a shortcut that does not work, or may not (R8), naming the action, the profile or the
    /// item that has the same keys; nil when it works.
    func note(
        itemName: (ItemKey) -> String = ShortcutAction.keyName,
        profileName: (UUID) -> String = ShortcutAction.unknownProfile
    ) -> String? {
        switch self {
        case .registered:
            nil
        case .sharedWithMacOS:
            String(
                localized: "A macOS shortcut that is on has the same keys and may take precedence.", bundle: .module)
        case .duplicate(let earlier):
            String(
                localized:
                    "Not working: \(earlier.title(itemName: itemName, profileName: profileName)) has the same keys.",
                bundle: .module)
        case .refused(let status):
            String(localized: "Not working: macOS refused it (\(String(status))).", bundle: .module)
        case .notAllowed(let reason):
            String(
                localized: "Not working: \(reason.text(itemName: itemName, profileName: profileName))", bundle: .module)
        }
    }

    var note: String? { note() }
}

/// The recorder's key monitor: local to NookBar, and only while a row records, so no key is watched globally
/// (PERM-06). It takes each key press and keeps it from the window.
@MainActor
final class RecorderMonitor {
    private var monitor: Any?
    private var isRecording: () -> Bool = { false }
    private var handle: (RecorderKey) -> Void = { _ in }

    var isRunning: Bool { monitor != nil }

    func start(while isRecording: @escaping () -> Bool, _ handle: @escaping (RecorderKey) -> Void) {
        stop()
        self.isRecording = isRecording
        self.handle = handle
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let flags = event.modifierFlags
            return MainActor.assumeIsolated { self?.take(keyCode: keyCode, flags: flags) == true } ? nil : event
        }
    }

    /// A key press while a row records is the recorder's; once the recording ended elsewhere, such as with the window,
    /// the monitor goes and the key reaches its window. Whether the recorder took it.
    func take(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        guard isRecording() else {
            stop()
            return false
        }
        handle(RecorderKey.from(keyCode: keyCode, flags: flags))
        return true
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }
}

/// Settings › Shortcuts (SEARCH-05, SEARCH-06, SEARCH-09, SEARCH-10, HIDE-11; R5, R6, R8, R11 of slice 7; R6, R8 of
/// slice 8): the six actions, Hide NookBar's icon, the profiles and the items NookBar names, each with a recorder and
/// what keeps its shortcut from working.
struct ShortcutsPane: View {
    @Bindable var shortcuts: ShortcutsController
    var secondaryBar: SecondaryBarController?
    var profiles: ProfilesController?
    var appIcon: (String) -> NSImage? = { _ in nil }
    @State private var monitor = RecorderMonitor()

    var body: some View {
        Form {
            Section {
                Text(
                    "Global shortcuts work whichever app is in front. Each needs ⌘ or ⌃; press Escape to stop recording and Delete to clear a shortcut.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Section(String(localized: "NookBar", bundle: .module)) {
                ForEach(ShortcutAction.actions, id: \.self) { action in
                    ShortcutRow(
                        title: action.title, action: action, itemName: name(of:), profileName: profileName(of:),
                        shortcuts: shortcuts, monitor: monitor)
                }
                Toggle(
                    String(localized: "Hide NookBar's icon", bundle: .module),
                    isOn: Binding(get: { shortcuts.iconHidden }, set: { shortcuts.setIconHidden($0) })
                )
                .toggleStyle(.switch)
                if shortcuts.iconRefusal == .noShortcut {
                    Label(
                        String(
                            localized:
                                "Record a shortcut for Show or Hide NookBar's Icon first: it is the way to bring the icon back.",
                            bundle: .module),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let profiles {
                Section(String(localized: "Profiles", bundle: .module)) {
                    if profiles.profiles.isEmpty {
                        Text("Profiles show here once NookBar has saved one.", bundle: .module)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(profiles.profiles) { profile in
                        ShortcutRow(
                            title: profile.name, symbol: profile.symbol, action: .profile(profile.id),
                            itemName: name(of:), profileName: profileName(of:), shortcuts: shortcuts, monitor: monitor)
                    }
                }
            }
            Section(String(localized: "Items", bundle: .module)) {
                let rows = itemRows
                if rows.isEmpty {
                    Text(
                        "The items NookBar can name show here once it has read the menu bar with every zone shown.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(rows, id: \.key) { row in
                    ShortcutRow(
                        title: row.name, subtitle: row.appName, icon: appIcon(row.key.bundleIdentifier),
                        action: .item(row.key), unavailable: row.unavailable,
                        itemName: name(of:), profileName: profileName(of:), shortcuts: shortcuts, monitor: monitor)
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear {
            shortcuts.cancelRecording()
            monitor.stop()
        }
    }

    /// A profile's name as `profiles.json` has it now, for a refusal or a note that names the profile with the same keys.
    private func profileName(of id: UUID) -> String {
        profiles?.profiles.first { $0.id == id }?.name ?? ShortcutAction.unknownProfile(id)
    }

    /// An item's name as the last reading gives it, for a refusal or a note that names the item with the same keys.
    private func name(of key: ItemKey) -> String {
        itemRows.first { $0.key == key }?.name ?? ShortcutAction.keyName(key)
    }

    /// The items of the last reading with every zone shown that have a stable key, then the items with a shortcut it
    /// lacks; an item whose app does not run is unavailable (R6.b).
    private var itemRows: [(key: ItemKey, name: String, appName: String, unavailable: Bool)] {
        let running = secondaryBar?.running ?? []
        let read = QuickSearchRows.rows(
            reading: secondaryBar?.lastFullReading, running: running, layoutUnsettled: false)
        var rows = read.map { (key: $0.key, name: $0.name, appName: $0.appName, unavailable: false) }
        for item in shortcuts.bindings.items where !rows.contains(where: { $0.key == item.key }) {
            rows.append(
                (
                    key: item.key, name: item.key.name ?? item.key.bundleIdentifier,
                    appName: item.key.bundleIdentifier, unavailable: !running.contains(item.key.bundleIdentifier)
                ))
        }
        return rows
    }
}

/// One action or item: its name, its shortcut's recorder, and what keeps the shortcut from working.
struct ShortcutRow: View {
    let title: String
    var subtitle: String?
    /// A profile's SF Symbol, shown before its name.
    var symbol: String?
    /// An item's application icon, shown before its name (`SPEC-003` R4).
    var icon: NSImage?
    let action: ShortcutAction
    var unavailable = false
    var itemName: (ItemKey) -> String = ShortcutAction.keyName
    var profileName: (UUID) -> String = ShortcutAction.unknownProfile
    @Bindable var shortcuts: ShortcutsController
    let monitor: RecorderMonitor

    private var recording: Bool {
        shortcuts.recording == action
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 16, height: 16)
                        .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.bottom] - 3 }
                } else if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                    if let subtitle {
                        Text(verbatim: subtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if unavailable {
                    Text("Unavailable", bundle: .module)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button(buttonTitle) { toggle() }
                    .help(String(localized: "Record a shortcut", bundle: .module))
            }
            if recording, let refusal = shortcuts.refusal, refusal.action == action {
                Label(
                    refusal.reason.text(itemName: itemName, profileName: profileName),
                    systemImage: "exclamationmark.triangle"
                )
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            } else if let note = shortcuts.statuses[action]?.note(itemName: itemName, profileName: profileName) {
                Label(note, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var buttonTitle: String {
        if recording {
            return String(localized: "Type a shortcut…", bundle: .module)
        }
        return shortcuts.bindings.combo(for: action)?.displayText
            ?? String(localized: "Record Shortcut", bundle: .module)
    }

    private func toggle() {
        if recording {
            shortcuts.cancelRecording()
            monitor.stop()
            return
        }
        shortcuts.beginRecording(action)
        monitor.start(while: { shortcuts.recording == action }) { key in
            switch key {
            case .cancel:
                shortcuts.cancelRecording()
            case .clear:
                shortcuts.clearRecording()
            case .combo(let combo):
                shortcuts.record(combo)
            }
            if shortcuts.recording == nil {
                monitor.stop()
            }
        }
    }
}
