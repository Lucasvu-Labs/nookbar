import AppKit
import NookBarCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Profiles (PROF-01 to PROF-07, PROF-09, PROF-11, HIDE-14, HIDE-15; R1 to R7 of SPEC-FURL-2026-11-09-010):
/// the profiles with Switch and their menu, New Profile, Focus Mode with its list, Clean Setup, Import… and Export….
struct ProfilesPane: View {
    @Bindable var profiles: ProfilesController
    @Bindable var layout: LayoutController
    @Bindable var permissions: PermissionsModel
    var menuBar: MenuBarModel?
    var style: StyleController?
    var appIcon: (String) -> NSImage? = { _ in nil }
    var openSection: (SettingsSection) -> Void = { _ in }
    @State private var newName = ""
    @State private var newSymbol = ProfileSymbol.standard
    @State private var deleting: Profile?

    private var busy: Bool {
        if case .running = layout.activity { true } else { false }
    }

    var body: some View {
        Form {
            Section {
                Text(
                    "A profile is a saved arrangement of your menu bar. Switch profiles here, from NookBar's menu, with a shortcut, or with a Focus filter in System Settings › Focus.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                ArrangementNotices(layout: layout, permissions: permissions, showsLock: false)
                if let message = profiles.message {
                    Label(message.text, systemImage: message.symbol)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Section(String(localized: "Profiles", bundle: .module)) {
                if let none = profiles.noProfileInUse {
                    Text(none.text)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if none == .everydayNext, let decision = menuBar?.decision, case .hold = decision {
                        LayoutDecisionView(decision: decision)
                    }
                }
                ForEach(profiles.profiles) { profile in
                    ProfileRow(
                        profile: profile, active: profile.id == profiles.active?.id,
                        requested: profile.id == layout.requestedProfile, busy: busy, profiles: profiles,
                        style: style, delete: { deleting = profile })
                }
            }
            Section(String(localized: "New Profile", bundle: .module)) {
                HStack {
                    TextField(String(localized: "Name", bundle: .module), text: $newName)
                    SymbolPicker(selection: $newSymbol)
                        .frame(width: 70)
                }
                HStack {
                    Text("Saves the menu bar as it is now and makes it the profile in use.", bundle: .module)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(String(localized: "Save Current Layout", bundle: .module)) {
                        if profiles.create(name: newName, symbol: newSymbol) == nil {
                            newName = ""
                            newSymbol = ProfileSymbol.standard
                        }
                    }
                    .disabled(busy)
                }
            }
            Section(String(localized: "Focus Mode", bundle: .module)) {
                Toggle(
                    String(localized: "Focus Mode", bundle: .module),
                    isOn: Binding(get: { layout.comingMode == .focusMode }, set: { profiles.setFocusMode($0) })
                )
                .toggleStyle(.switch)
                .disabled(profiles.active == nil || busy)
                Text(
                    "Focus Mode keeps only the items you pick visible and moves the others to Hidden, until you turn it off.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                if let active = profiles.active {
                    let rows = profiles.focusRows
                    Text("Keep visible in Focus Mode", bundle: .module).font(.headline)
                    if rows.isEmpty {
                        Text("The profile in use has no visible item NookBar can name.", bundle: .module)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(rows) { row in
                        Toggle(
                            isOn: Binding(
                                get: { active.focusAllowlist.contains(row.key) },
                                set: { profiles.setKept(row.key, $0) })
                        ) {
                            HStack(spacing: 6) {
                                if let icon = appIcon(row.key.bundleIdentifier) {
                                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                                }
                                Text(verbatim: row.itemName ?? row.appName)
                                if row.itemName != nil {
                                    Text(verbatim: row.appName).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            Section(String(localized: "Clean Setup", bundle: .module)) {
                HStack {
                    Text(
                        "Clean Setup moves every item NookBar can move into Always Hidden, for a screen recording or a fresh start. Done brings back the profile in use.",
                        bundle: .module
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if layout.mode == .cleanSetup {
                        Button(String(localized: "Done", bundle: .module)) { profiles.endCleanSetup() }
                    } else {
                        Button(String(localized: "Start Clean Setup", bundle: .module)) { profiles.startCleanSetup() }
                            .disabled(profiles.active == nil || busy)
                    }
                }
            }
            Section {
                HStack {
                    Button(String(localized: "Import…", bundle: .module)) { importProfiles() }
                    Button(String(localized: "Export…", bundle: .module)) { exportProfiles() }
                        .disabled(profiles.profiles.isEmpty)
                    Spacer()
                }
                Text(
                    "A file of profiles holds their names, symbols, locks, Focus Mode lists, appearances and arrangements, never your settings or rules.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .alert(
            String(localized: "Delete the profile “\(deleting?.name ?? "")”?", bundle: .module),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button(String(localized: "Delete", bundle: .module), role: .destructive) {
                if let deleting {
                    profiles.delete(deleting.id)
                }
                deleting = nil
            }
            Button(String(localized: "Cancel", bundle: .module), role: .cancel) { deleting = nil }
        } message: {
            Text("Its shortcut goes too. This cannot be undone.", bundle: .module)
        }
    }

    /// The panels are the one part of Import… and Export… that stays in the view; the model reads and writes nothing
    /// without a file the user picked.
    private func importProfiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            profiles.importProfiles(from: url)
        }
    }

    private func exportProfiles() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ProfileTransfer.fileName
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            profiles.exportProfiles(to: url)
        }
    }
}

/// One profile: its symbol, name, Active or Switching, its lock, its counts, Switch, and its menu.
struct ProfileRow: View {
    let profile: Profile
    let active: Bool
    let requested: Bool
    let busy: Bool
    let profiles: ProfilesController
    var style: StyleController?
    let delete: () -> Void
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: profile.symbol)
                    .frame(width: 20)
                if renaming {
                    TextField(String(localized: "Name", bundle: .module), text: $name)
                        .onSubmit { save() }
                    Button(String(localized: "Save", bundle: .module)) { save() }
                    Button(String(localized: "Cancel", bundle: .module)) { renaming = false }
                } else {
                    Text(verbatim: profile.name)
                    if active {
                        badge(String(localized: "Active", bundle: .module))
                    } else if requested {
                        badge(String(localized: "Switching…", bundle: .module))
                    }
                    if profile.locked {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(String(localized: "Locked", bundle: .module))
                    }
                    if profile.appearance != nil {
                        Image(systemName: "paintbrush.pointed")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(String(localized: "Appearance saved", bundle: .module))
                    }
                    Spacer()
                    if !active {
                        Button(String(localized: "Switch", bundle: .module)) {
                            profiles.request(profile.id, source: .settings)
                        }
                        .disabled(busy)
                    }
                    Menu {
                        Button(String(localized: "Rename…", bundle: .module)) {
                            name = profile.name
                            renaming = true
                        }
                        Button(String(localized: "Duplicate", bundle: .module)) {
                            profiles.duplicate(profile.id)
                        }
                        .disabled(profiles.profiles.count >= ProfileRules.mostProfiles)
                        Picker(
                            String(localized: "Symbol", bundle: .module),
                            selection: Binding(get: { profile.symbol }, set: { profiles.setSymbol(profile.id, $0) })
                        ) {
                            ForEach(ProfileSymbol.allowed, id: \.self) { symbol in
                                Image(systemName: symbol).tag(symbol)
                            }
                        }
                        Button(
                            profile.locked
                                ? String(localized: "Unlock", bundle: .module)
                                : String(localized: "Lock", bundle: .module)
                        ) { profiles.setLocked(profile.id, !profile.locked) }
                        if let style {
                            Divider()
                            Button(String(localized: "Save Current Appearance", bundle: .module)) {
                                profiles.saveAppearance(
                                    ProfileAppearance(
                                        style: style.editedStyle, layoutMode: style.settings.layoutMode),
                                    to: profile.id)
                            }
                            if profile.appearance != nil {
                                Button(String(localized: "Clear Saved Appearance", bundle: .module)) {
                                    profiles.clearProfileAppearance(profile.id)
                                }
                            }
                        }
                        Divider()
                        Button(String(localized: "Delete…", bundle: .module), role: .destructive) { delete() }
                            .disabled(!profiles.canDelete(profile.id))
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            let counts = LayoutCounts(profile)
            Text(
                "\(counts.visible) visible, \(counts.hidden) hidden, \(counts.alwaysHidden) always hidden",
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    private func badge(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor.opacity(0.3)))
    }

    private func save() {
        if profiles.rename(profile.id, to: name) == nil {
            renaming = false
        }
    }
}

/// The symbols a profile may show, as a menu of icons (Q4).
struct SymbolPicker: View {
    @Binding var selection: String

    var body: some View {
        Picker(String(localized: "Symbol", bundle: .module), selection: $selection) {
            ForEach(ProfileSymbol.allowed, id: \.self) { symbol in
                Image(systemName: symbol).tag(symbol)
            }
        }
        .labelsHidden()
    }
}

extension NoProfileInUse {
    /// Why no row is Active, in the user's words.
    var text: String {
        switch self {
        case .everydayNext:
            String(
                localized:
                    "NookBar saves the menu bar as Everyday the first time it reads it with every zone shown and every item named.",
                bundle: .module)
        case .limitReached:
            String(
                localized:
                    "No profile is in use, and NookBar keeps at most 50 profiles, so it saves no Everyday: switch to a profile or delete one.",
                bundle: .module)
        }
    }
}

extension ProfileMessage {
    /// The message in the user's words.
    var text: String {
        switch self {
        case .name(.empty):
            String(localized: "Give the profile a name.", bundle: .module)
        case .name(.tooLong):
            String(localized: "A profile's name has at most 64 characters.", bundle: .module)
        case .name(.invalidCharacters):
            String(localized: "A profile's name cannot hold tabs or line breaks.", bundle: .module)
        case .limitReached:
            String(localized: "NookBar keeps at most 50 profiles. Delete one first.", bundle: .module)
        case .activeProfile:
            String(
                localized: "The profile in use cannot be deleted. Switch to another profile first.", bundle: .module)
        case .refused(let reason):
            reason.explanation
        case .importFailed(.tooLarge):
            String(localized: "The file is larger than 1 MB, so NookBar did not read it.", bundle: .module)
        case .importFailed(.unreadable):
            String(localized: "The file is not a file of NookBar profiles.", bundle: .module)
        case .importFailed(.unsupportedVersion(let version)):
            String(
                localized: "The file comes from a newer NookBar (version \(version)). Update NookBar to import it.",
                bundle: .module)
        case .importFailed(.empty):
            String(localized: "The file holds no profile.", bundle: .module)
        case .importFailed(.tooMany(let count)):
            String(localized: "Importing would make \(count) profiles; NookBar keeps at most 50.", bundle: .module)
        case .importFailed(.invalidName(let index)):
            String(localized: "Profile \(index) in the file has a name NookBar cannot use.", bundle: .module)
        case .importFailed(.invalidKey(let index)):
            String(localized: "Profile \(index) in the file names an item NookBar cannot read.", bundle: .module)
        case .importFailed(.keyInTwoZones(let index)):
            String(localized: "Profile \(index) in the file lists an item twice.", bundle: .module)
        case .importFailed(.tooManyKeys(let index)):
            String(localized: "Profile \(index) in the file lists more than 500 items.", bundle: .module)
        case .importFailed(.invalidSymbol(let index)):
            String(localized: "Profile \(index) in the file has a symbol NookBar does not offer.", bundle: .module)
        case .fileFailed:
            String(localized: "NookBar could not read or write that file.", bundle: .module)
        case .imported(let count):
            String(localized: "Profiles imported: \(count).", bundle: .module)
        case .exported(let count):
            String(localized: "Profiles exported: \(count).", bundle: .module)
        case .returnedToFirst(let name):
            String(
                localized:
                    "The profile to return to after the Focus was deleted, so NookBar switched to “\(name)”, the first profile.",
                bundle: .module)
        case .focusFilterMissing:
            String(localized: "A Focus asked for a profile that no longer exists, so nothing changed.", bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .imported, .exported, .returnedToFirst: "info.circle"
        default: "exclamationmark.triangle"
        }
    }
}
