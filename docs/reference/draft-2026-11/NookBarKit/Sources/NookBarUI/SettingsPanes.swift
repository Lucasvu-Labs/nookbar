import AppKit
import NookBarCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Menu bar arrangement

/// Three lanes, one per zone, with the items in menu bar order (HIDE-01). Drag items between lanes, then apply:
/// Furl ⌘-drags them into place. Clock and Control Center show a lock (HIDE-12).
struct MenuBarPane: View {
    @Bindable var model: FurlModel
    @State private var draft = Arrangement()
    @State private var editingShortcut: MenuBarItem?

    var body: some View {
        Form {
            PaneHeaderCard(section: .menuBar)
            if !model.canMove {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "menubar.rectangle")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: Texts.name(of: .accessibility)).font(.headline)
                            Text(verbatim: Texts.purpose(of: .accessibility))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            model.services.permissions.request(.accessibility)
                        } label: {
                            Text("Allow…", bundle: .module)
                        }
                        .buttonStyle(.borderedProminent)
                        Button {
                            model.services.permissions.openSettings(for: .accessibility)
                        } label: {
                            Text("Open System Settings", bundle: .module)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            if !model.profiles.isEmpty {
                Section {
                    HStack {
                        Image(systemName: model.activeProfile?.symbol ?? "rectangle.stack")
                            .foregroundStyle(Color.accentColor)
                        Picker(
                            selection: Binding(
                                get: { model.activeProfile?.id ?? model.profiles.first?.id },
                                set: { id in
                                    if let id { Task { await model.activateProfileFromUI(id: id) } }
                                })
                        ) {
                            ForEach(model.profiles) { profile in
                                Text(verbatim: profile.name).tag(UUID?.some(profile.id))
                            }
                        } label: {
                            Text("Profile", bundle: .module)
                        }
                        Text("Active", bundle: .module)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.18), in: Capsule())
                        Spacer()
                        Button {
                            model.openSettings(section: .profiles)
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            Section {
                ForEach([MenuBarZone.visible, .hidden, .alwaysHidden], id: \.self) { zone in
                    ZoneLane(
                        zone: zone, isNewItemZone: model.settings.newItemZone == zone,
                        items: draft[zone].compactMap { id in model.items.first { $0.id == id } },
                        images: model.images, focusAllowed: Set(model.settings.focusAllowedItems),
                        drop: { id, index in drop(id, in: zone, at: index) },
                        menu: { item in itemMenu(item, currentZone: zone) })
                }
            } header: {
                Text("Drag items between zones, then apply", bundle: .module)
            } footer: {
                if model.zonesUnknown {
                    Text(
                        "Furl cannot see where its own items are yet, so every item shows as visible here. Read the menu bar again in a moment.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                } else if model.identitiesUnknown {
                    Text(
                        "Since macOS 26 Control Center shows every app's items, and Furl can tell them apart only with Accessibility access. Until then it does not save the layout.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                } else if model.recordingPaused {
                    Text(verbatim: Texts.layoutNotReached)
                        .foregroundStyle(.secondary)
                } else if !model.canMove {
                    Text(
                        "Applying needs Accessibility access. You can also ⌘-drag items in the menu bar yourself: left of the divider hides them.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                }
            }
            Section {
                HStack {
                    Button {
                        Task { await model.applyFromEditor(draft) }
                    } label: {
                        Text("Apply Layout", bundle: .module)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft == model.arrangement || model.isArranging)
                    Button {
                        draft = model.arrangement
                    } label: {
                        Text("Revert", bundle: .module)
                    }
                    .disabled(draft == model.arrangement)
                    Spacer()
                    if model.isArranging { ProgressView().controlSize(.small) }
                    Button {
                        Task { await model.rescan() }
                    } label: {
                        Label {
                            Text("Read Again", bundle: .module)
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
                if model.controlsOutOfOrder {
                    Label {
                        Text(
                            "Furl's dividers are out of order, so nothing is hidden. ⌘-drag them back: the always-hidden divider leftmost, then the hidden divider, then the Furl icon.",
                            bundle: .module)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }
            }
            SpacersAndGroupsSection(model: model)
        }
        .formStyle(.grouped)
        .onAppear { draft = model.arrangement }
        .onChange(of: model.arrangement) { old, new in
            if draft == old { draft = new }
        }
        .sheet(item: $editingShortcut) { item in
            ItemShortcutSheet(model: model, item: item)
        }
    }

    private func drop(_ id: String, in zone: MenuBarZone, at index: Int?) {
        guard let item = model.items.first(where: { $0.id == id }), !item.isFixed else { return }
        draft.move(id, to: zone, at: index ?? draft[zone].count)
    }

    @ViewBuilder
    private func itemMenu(_ item: MenuBarItem, currentZone: MenuBarZone) -> some View {
        Button {
            Task { await model.click(item) }
        } label: {
            Text("Click", bundle: .module)
        }
        if !item.isFixed {
            Divider()
            ForEach(MenuBarZone.allCases.filter { $0 != currentZone }, id: \.self) { targetZone in
                Button {
                    drop(item.id, in: targetZone, at: nil)
                } label: {
                    Text(verbatim: "Move to \(Texts.name(of: targetZone))")
                }
            }
            Divider()
        }
        Button {
            editingShortcut = item
        } label: {
            Text("Set Shortcut…", bundle: .module)
        }
        .disabled(model.identitiesUnknown)
        Toggle(
            isOn: Binding(
                get: { model.settings.focusAllowedItems.contains(item.id) },
                set: { keep in
                    model.settings.focusAllowedItems.removeAll { $0 == item.id }
                    if keep { model.settings.focusAllowedItems.append(item.id) }
                })
        ) {
            Text("Keep Visible in Focus Mode", bundle: .module)
        }
        .disabled(model.identitiesUnknown)
    }
}

private struct ZoneLane<Menu: View>: View {
    let zone: MenuBarZone
    let isNewItemZone: Bool
    let items: [MenuBarItem]
    let images: [String: Data]
    let focusAllowed: Set<String>
    let drop: (String, Int?) -> Void
    @ViewBuilder let menu: (MenuBarItem) -> Menu

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: Texts.name(of: zone)).font(.subheadline.weight(.semibold))
                Spacer()
                if isNewItemZone {
                    Text(verbatim: "New Items here")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.45)))
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    if items.isEmpty {
                        Text("Drop items here", bundle: .module)
                            .foregroundStyle(.secondary)
                            .frame(height: 34)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        ItemChip(item: item, data: images[item.id], keptInFocus: focusAllowed.contains(item.id))
                            .draggable(item.id)
                            .dropDestination(for: String.self) { ids, _ in
                                ids.first.map { drop($0, index) }
                                return true
                            }
                            .contextMenu { menu(item) }
                    }
                }
                .padding(6)
            }
            .frame(minHeight: 48)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            .dropDestination(for: String.self) { ids, _ in
                ids.first.map { drop($0, nil) }
                return true
            }
        }
        .padding(.vertical, 2)
    }
}

private struct ItemChip: View {
    let item: MenuBarItem
    let data: Data?
    let keptInFocus: Bool

    var body: some View {
        HStack(spacing: 6) {
            ItemIcon(item: item, data: data, height: 16)
            Text(verbatim: item.title).lineLimit(1)
            if item.isFixed {
                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                    .help(Text("macOS keeps this item in place.", bundle: .module))
            }
            if keptInFocus {
                Image(systemName: "eye").font(.caption2).foregroundStyle(.secondary)
                    .help(Text("Stays visible in Focus Mode.", bundle: .module))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(.background, in: Capsule())
        .overlay(Capsule().strokeBorder(.separator))
    }
}

private struct ItemShortcutSheet: View {
    let model: FurlModel
    let item: MenuBarItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Shortcut for \(item.title)", bundle: .module).font(.headline)
            HotKeyRecorder(hotKey: ShortcutsPane.binding(model: model, action: .clickItem(itemID: item.id)))
            Text("Pressing it clicks the item, even while it is hidden.", bundle: .module)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Done", bundle: .module)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

/// Spacers (BAR-05) and groups (BAR-06, BAR-07).
private struct SpacersAndGroupsSection: View {
    let model: FurlModel
    private static let symbols = ["square.grid.2x2", "folder", "star", "wrench.and.screwdriver", "music.note", "cloud"]

    var body: some View {
        Section {
            ForEach(model.layout.spacers) { spacer in
                HStack {
                    Text("Spacer", bundle: .module)
                    Spacer()
                    Picker(
                        selection: Binding(
                            get: { spacer.width }, set: { width in update(spacer: spacer.id, width: width) })
                    ) {
                        ForEach(MenuBarSpacer.widths, id: \.self) { width in
                            Text("\(Int(width)) pt", bundle: .module).tag(width)
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .frame(width: 100)
                    Button {
                        var layout = model.layout
                        layout.spacers.removeAll { $0.id == spacer.id }
                        model.saveLayout(layout)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Remove spacer", bundle: .module))
                }
            }
            Button {
                var layout = model.layout
                layout.spacers.append(MenuBarSpacer(width: 16))
                model.saveLayout(layout)
            } label: {
                Text("Add Spacer", bundle: .module)
            }
        } header: {
            Text("Spacers", bundle: .module)
        } footer: {
            Text(
                "A spacer appears next to the Furl icon. ⌘-drag it in the menu bar to where you want the gap.",
                bundle: .module
            )
            .foregroundStyle(.secondary)
        }
        Section {
            ForEach(model.layout.groups) { group in
                GroupRow(model: model, group: group, symbols: Self.symbols)
            }
            Button {
                var layout = model.layout
                layout.groups.append(ItemGroup(name: String(localized: "Group", bundle: .module)))
                model.saveLayout(layout)
            } label: {
                Text("Add Group", bundle: .module)
            }
        } header: {
            Text("Groups", bundle: .module)
        } footer: {
            Text(
                "A group is one button in the menu bar that opens its items in a small bar. Keep its items hidden.",
                bundle: .module
            )
            .foregroundStyle(.secondary)
        }
    }

    private func update(spacer id: UUID, width: Double) {
        var layout = model.layout
        guard let index = layout.spacers.firstIndex(where: { $0.id == id }) else { return }
        layout.spacers[index] = MenuBarSpacer(id: id, width: width)
        model.saveLayout(layout)
    }
}

private struct GroupRow: View {
    let model: FurlModel
    let group: ItemGroup
    let symbols: [String]
    @State private var name = ""

    var body: some View {
        HStack {
            Picker(selection: Binding(get: { group.symbol }, set: { symbol in change { $0.symbol = symbol } })) {
                ForEach(symbols, id: \.self) { symbol in
                    Image(systemName: symbol).tag(symbol)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .frame(width: 60)
            TextField(text: $name) {
                Text("Name", bundle: .module)
            }
            .onSubmit { change { $0.name = name.isEmpty ? $0.name : String(name.prefix(40)) } }
            .onChange(of: name) { _, newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed != group.name else { return }
                change { $0.name = String(trimmed.prefix(40)) }
            }
            Menu {
                ForEach(model.items) { item in
                    Toggle(
                        isOn: Binding(
                            get: { group.itemIDs.contains(item.id) },
                            set: { on in
                                change { group in
                                    group.itemIDs.removeAll { $0 == item.id }
                                    if on { group.itemIDs.append(item.id) }
                                }
                            })
                    ) {
                        Text(verbatim: item.title)
                    }
                }
            } label: {
                Text("\(group.itemIDs.count) items", bundle: .module)
            }
            .frame(width: 110)
            .disabled(model.identitiesUnknown)
            Button {
                model.openSecondaryBar(group: group.id)
            } label: {
                Image(systemName: "menubar.dock.rectangle")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Secondary Bar", bundle: .module))
            Button {
                var layout = model.layout
                layout.groups.removeAll { $0.id == group.id }
                model.saveLayout(layout)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Remove group", bundle: .module))
        }
        .onAppear { name = group.name }
    }

    private func change(_ edit: (inout ItemGroup) -> Void) {
        var layout = model.layout
        guard let index = layout.groups.firstIndex(where: { $0.id == group.id }) else { return }
        edit(&layout.groups[index])
        model.saveLayout(layout)
    }
}

// MARK: - Rules

struct RulesPane: View {
    let model: FurlModel
    let rules: RulesController
    @State private var editing: Rule?
    /// A rule whose command the user is asked to approve, with the command shown in full.
    @State private var approving: Rule?

    var body: some View {
        Form {
            PaneHeaderCard(section: .rules)
            Section {
                if rules.rules.isEmpty {
                    Text(
                        "No rules yet. A rule shows an item or a zone, or switches profile, when something happens.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                }
                ForEach(rules.rules) { rule in
                    HStack(alignment: .top) {
                        Toggle(
                            isOn: Binding(
                                get: { rule.isEnabled },
                                set: { enabled in
                                    var changed = rule
                                    changed.isEnabled = enabled
                                    rules.save(changed)
                                })
                        ) {
                            EmptyView()
                        }
                        .labelsHidden()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: rule.name).font(.headline)
                            Text(verbatim: Texts.describe(rule.condition, items: model.items))
                                .foregroundStyle(.secondary)
                            Text(verbatim: Texts.describe(rule.action, items: model.items, profiles: model.profiles))
                                .foregroundStyle(.secondary)
                            if rules.unapproved.contains(rule.id) {
                                Label {
                                    Text(
                                        "Not approved: Furl does not run this command until you approve it.",
                                        bundle: .module)
                                } icon: {
                                    Image(systemName: "exclamationmark.shield")
                                }
                                .foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        if rules.unapproved.contains(rule.id) {
                            Button {
                                approving = rule
                            } label: {
                                Text("Approve…", bundle: .module)
                            }
                        }
                        Button {
                            editing = rule
                        } label: {
                            Text("Edit", bundle: .module)
                        }
                        Button {
                            rules.delete(id: rule.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Delete rule", bundle: .module))
                    }
                }
                Button {
                    editing = Rule(
                        name: String(localized: "New Rule", bundle: .module),
                        condition: .powerAdapter(connected: false),
                        action: .showZone(.hidden, seconds: 10))
                } label: {
                    Text("Add Rule", bundle: .module)
                }
            } header: {
                Text("Rules", bundle: .module)
            }
            // On the section rather than the form, which already has the editor's sheet.
            .sheet(item: $approving) { rule in
                if case .script(let check) = rule.condition {
                    CommandApprovalSheet(command: check.command) { Task { await rules.approve(rule) } }
                }
            }
            Section {
                if rules.log.isEmpty {
                    Text("Nothing has happened yet.", bundle: .module).foregroundStyle(.secondary)
                }
                ForEach(rules.log.prefix(50)) { entry in
                    HStack(alignment: .firstTextBaseline) {
                        Text(entry.date, format: .dateTime.hour().minute().second())
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text(verbatim: entry.ruleName).fontWeight(.medium)
                        Text(verbatim: entry.detail).foregroundStyle(.secondary)
                    }
                }
                if !rules.log.isEmpty {
                    Button {
                        rules.clearLog()
                    } label: {
                        Text("Clear Log", bundle: .module)
                    }
                }
            } header: {
                Text("What rules did", bundle: .module)
            }
            AutomationURLsSection(model: model)
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { rule in
            // The editor approves a command the user typed there, or one approved already.
            RuleEditor(model: model, rule: rule) { edited in Task { await rules.saveEdited(edited) } }
        }
    }
}

private struct AutomationURLsSection: View {
    let model: FurlModel
    @State private var copiedURL: String?

    private static let commands: [(title: String, url: String)] = [
        ("Toggle Hidden Items", "nookbar://toggle"),
        ("Show All Items", "nookbar://show?zone=always-hidden&seconds=15"),
        ("Open Quick Search", "nookbar://quick-search"),
        ("Open Secondary Bar", "nookbar://secondary-bar"),
        ("Toggle Focus Mode", "nookbar://focus-mode"),
    ]

    var body: some View {
        Section {
            HStack {
                Image(systemName: "moon.fill").foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Focus Filter").font(.headline)
                    Text(
                        verbatim:
                            "Add NookBar as a Focus Filter in System Settings > Focus to automatically switch profiles."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Text(verbatim: "Open Focus Settings")
                }
            }
        } header: {
            Text(verbatim: "Focus")
        }
        Section {
            ForEach(Self.commands, id: \.url) { entry in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: entry.title).font(.headline)
                        Text(verbatim: entry.url)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button {
                        if let url = URL(string: entry.url), let command = FurlCommand(url: url) {
                            Task { await model.handle(command) }
                        }
                    } label: {
                        Text(verbatim: "Run")
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.url, forType: .string)
                        copiedURL = entry.url
                    } label: {
                        Text(verbatim: copiedURL == entry.url ? "Copied ✓" : "Copy")
                    }
                }
            }
        } header: {
            Text(verbatim: "Automation URLs")
        }
    }
}

/// Shows a rule's whole command before the user approves it: monospaced, wrapped and scrollable, so nothing is cut
/// off, and with Approve off for commands that could hide part of themselves (ADR-FURL-2026-10-22-006).
private struct CommandApprovalSheet: View {
    let command: String
    let approve: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Run this command with Furl's permissions?", bundle: .module)
                .font(.headline)
            ScrollView {
                Text(verbatim: command)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(minHeight: 60, maxHeight: 200)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            if ScriptCheck.canApprove(command) {
                Text(
                    "Furl runs this command with its own Accessibility and Screen Recording access. Approve it only if you wrote it or trust where it came from.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
            } else {
                Text(verbatim: Texts.commandCannotBeApproved)
                    .foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button(role: .cancel) {
                    dismiss()
                } label: {
                    Text("Cancel", bundle: .module)
                }
                .keyboardShortcut(.cancelAction)
                // No default shortcut: Return should not approve by habit.
                Button {
                    approve()
                    dismiss()
                } label: {
                    Text("Approve", bundle: .module)
                }
                .disabled(!ScriptCheck.canApprove(command))
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

/// Edits one rule: a name, what makes it fire and what it does.
private struct RuleEditor: View {
    enum ConditionKind: String, CaseIterable, Identifiable {
        case appLaunched, appQuit, appActivated, battery, adapter, wifi, bluetooth, time, script, icon
        var id: Self { self }
    }

    enum ActionKind: String, CaseIterable, Identifiable {
        case reveal, zone, profile
        var id: Self { self }
    }

    let model: FurlModel
    let save: (Rule) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rule: Rule
    @State private var conditionKind: ConditionKind
    @State private var actionKind: ActionKind
    @State private var bundleIdentifier = ""
    @State private var percent = 20
    @State private var connected = true
    @State private var text = ""
    @State private var start = Calendar.current.date(from: DateComponents(hour: 9)) ?? Date()
    @State private var end = Calendar.current.date(from: DateComponents(hour: 17)) ?? Date()
    @State private var weekdays: Set<Int> = []
    @State private var interval = 300.0
    @State private var itemID = ""
    @State private var zone = MenuBarZone.hidden
    @State private var seconds = 10.0
    @State private var profileID: UUID?

    init(model: FurlModel, rule: Rule, save: @escaping (Rule) -> Void) {
        self.model = model
        self.save = save
        _rule = State(initialValue: rule)
        _conditionKind = State(initialValue: Self.kind(of: rule.condition))
        _actionKind = State(initialValue: Self.kind(of: rule.action))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                TextField(text: $rule.name) {
                    Text("Name", bundle: .module)
                }
                Section {
                    Picker(selection: $conditionKind) {
                        Text("An app opens", bundle: .module).tag(ConditionKind.appLaunched)
                        Text("An app quits", bundle: .module).tag(ConditionKind.appQuit)
                        Text("An app comes to the front", bundle: .module).tag(ConditionKind.appActivated)
                        Text("Battery drops below a level", bundle: .module).tag(ConditionKind.battery)
                        Text("The power adapter connects or disconnects", bundle: .module).tag(ConditionKind.adapter)
                        Text("Mac joins a Wi-Fi network", bundle: .module).tag(ConditionKind.wifi)
                        Text("A Bluetooth device connects", bundle: .module).tag(ConditionKind.bluetooth)
                        Text("A time of day starts", bundle: .module).tag(ConditionKind.time)
                        Text("A shell script succeeds", bundle: .module).tag(ConditionKind.script)
                        Text("An item's icon changes", bundle: .module).tag(ConditionKind.icon)
                    } label: {
                        Text("When", bundle: .module)
                    }
                    conditionFields
                } header: {
                    Text("Condition", bundle: .module)
                }
                Section {
                    Picker(selection: $actionKind) {
                        Text("Show an item", bundle: .module).tag(ActionKind.reveal)
                        Text("Open a zone", bundle: .module).tag(ActionKind.zone)
                        Text("Switch profile", bundle: .module).tag(ActionKind.profile)
                    } label: {
                        Text("Then", bundle: .module)
                    }
                    actionFields
                } header: {
                    Text("Action", bundle: .module)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(role: .cancel) {
                    dismiss()
                } label: {
                    Text("Cancel", bundle: .module)
                }
                .keyboardShortcut(.cancelAction)
                Button {
                    if let built = build() {
                        save(built)
                        dismiss()
                    }
                } label: {
                    Text("Save Rule", bundle: .module)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(build() == nil)
            }
            .padding(16)
        }
        .frame(width: 520, height: 560)
        .onAppear(perform: load)
    }

    @ViewBuilder private var conditionFields: some View {
        switch conditionKind {
        case .appLaunched, .appQuit, .appActivated:
            Picker(selection: $bundleIdentifier) {
                Text("Choose an app", bundle: .module).tag("")
                ForEach(Self.runningApps(), id: \.0) { id, name in
                    Text(verbatim: name).tag(id)
                }
                if !bundleIdentifier.isEmpty, !Self.runningApps().contains(where: { $0.0 == bundleIdentifier }) {
                    Text(verbatim: bundleIdentifier).tag(bundleIdentifier)
                }
            } label: {
                Text("App", bundle: .module)
            }
        case .battery:
            Stepper(value: $percent, in: 5...95, step: 5) {
                Text("Below \(percent)%", bundle: .module)
            }
        case .adapter:
            Picker(selection: $connected) {
                Text("Connects", bundle: .module).tag(true)
                Text("Disconnects", bundle: .module).tag(false)
            } label: {
                Text("The adapter", bundle: .module)
            }
        case .wifi:
            TextField(text: $text) {
                Text("Network name", bundle: .module)
            }
            Text("macOS shares the network's name only after you allow Location Services for Furl.", bundle: .module)
                .font(.caption).foregroundStyle(.secondary)
        case .bluetooth:
            TextField(text: $text, prompt: Text("Any device", bundle: .module)) {
                Text("Device name contains", bundle: .module)
            }
        case .time:
            DatePicker(selection: $start, displayedComponents: .hourAndMinute) {
                Text("From", bundle: .module)
            }
            DatePicker(selection: $end, displayedComponents: .hourAndMinute) {
                Text("Until", bundle: .module)
            }
            LabeledContent {
                HStack(spacing: 4) {
                    ForEach(Self.weekdayOptions, id: \.day) { item in
                        let selected = weekdays.contains(item.day)
                        Button {
                            if selected {
                                weekdays.remove(item.day)
                            } else {
                                weekdays.insert(item.day)
                            }
                        } label: {
                            Text(verbatim: item.shortLabel)
                                .font(.caption2.weight(.semibold))
                                .frame(minWidth: 26)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(selected ? Color.accentColor : Color.secondary.opacity(0.25))
                    }
                }
            } label: {
                Text(verbatim: weekdays.isEmpty ? "Days (Every day)" : "Days")
            }
        case .script:
            // Wraps instead of scrolling sideways, so the whole command stays in view.
            TextField(text: $text, prompt: Text(verbatim: "pgrep -x zoom.us"), axis: .vertical) {
                Text("Command", bundle: .module)
            }
            .font(.body.monospaced())
            .lineLimit(1...6)
            if !text.isEmpty, !ScriptCheck.canApprove(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                Text(verbatim: Texts.commandCannotBeApproved)
                    .font(.caption).foregroundStyle(.orange)
            }
            Text(
                "Commands run without your shell's startup files and find only the system's own tools; give any other tool its full path.",
                bundle: .module
            )
            .font(.caption).foregroundStyle(.secondary)
            Stepper(value: $interval, in: 60...3_600, step: 60) {
                Text("Run every \(Int(interval / 60)) min", bundle: .module)
            }
        case .icon:
            itemPicker
            Text("Needs icon checks on in Advanced, and Screen Recording access.", bundle: .module)
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var actionFields: some View {
        switch actionKind {
        case .reveal:
            itemPicker
            secondsField
        case .zone:
            Picker(selection: $zone) {
                Text(verbatim: Texts.name(of: .hidden)).tag(MenuBarZone.hidden)
                Text(verbatim: Texts.name(of: .alwaysHidden)).tag(MenuBarZone.alwaysHidden)
            } label: {
                Text("Zone", bundle: .module)
            }
            secondsField
        case .profile:
            Picker(selection: $profileID) {
                Text("Choose a profile", bundle: .module).tag(UUID?.none)
                ForEach(model.profiles) { profile in
                    Text(verbatim: profile.name).tag(UUID?.some(profile.id))
                }
            } label: {
                Text("Profile", bundle: .module)
            }
        }
    }

    private var itemPicker: some View {
        Picker(selection: $itemID) {
            Text("Choose an item", bundle: .module).tag("")
            ForEach(model.items) { item in
                Text(verbatim: item.title).tag(item.id)
            }
            if !itemID.isEmpty, !model.items.contains(where: { $0.id == itemID }) {
                Text(verbatim: itemID).tag(itemID)
            }
        } label: {
            Text("Item", bundle: .module)
        }
        .disabled(model.identitiesUnknown)
    }

    @ViewBuilder private var secondsField: some View {
        if conditionKind == .time {
            Text("It stays until the time range ends.", bundle: .module).foregroundStyle(.secondary)
        } else {
            Stepper(value: $seconds, in: 5...3_600, step: 5) {
                Text("For \(Int(seconds)) s", bundle: .module)
            }
        }
    }

    private func build() -> Rule? {
        let name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let condition: RuleCondition
        switch conditionKind {
        case .appLaunched, .appQuit, .appActivated:
            guard !bundleIdentifier.isEmpty else { return nil }
            condition =
                conditionKind == .appLaunched
                ? .appLaunched(bundleIdentifier: bundleIdentifier)
                : conditionKind == .appQuit
                    ? .appQuit(bundleIdentifier: bundleIdentifier) : .appActivated(bundleIdentifier: bundleIdentifier)
        case .battery: condition = .batteryBelow(percent: percent)
        case .adapter: condition = .powerAdapter(connected: connected)
        case .wifi:
            let ssid = text.trimmingCharacters(in: .whitespaces)
            guard !ssid.isEmpty else { return nil }
            condition = .wifiNetwork(ssid: ssid)
        case .bluetooth: condition = .bluetoothConnected(nameContains: text.trimmingCharacters(in: .whitespaces))
        case .time:
            let calendar = Calendar.current
            let from = calendar.component(.hour, from: start) * 60 + calendar.component(.minute, from: start)
            let until = calendar.component(.hour, from: end) * 60 + calendar.component(.minute, from: end)
            guard from != until else { return nil }
            condition = .timeWindow(TimeWindow(start: from, end: until, weekdays: weekdays))
        case .script:
            let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ScriptCheck.canApprove(command) else { return nil }
            condition = .script(ScriptCheck(command: command, interval: interval))
        case .icon:
            guard !itemID.isEmpty, !model.identitiesUnknown else { return nil }
            condition = .iconChanged(itemID: itemID)
        }
        let duration = conditionKind == .time ? 0 : seconds
        let action: RuleAction
        switch actionKind {
        case .reveal:
            guard !itemID.isEmpty, !model.identitiesUnknown else { return nil }
            action = .revealItem(itemID: itemID, seconds: duration)
        case .zone: action = .showZone(zone, seconds: duration)
        case .profile:
            guard let profileID else { return nil }
            action = .switchProfile(id: profileID)
        }
        return Rule(
            id: rule.id, name: String(name.prefix(60)), isEnabled: rule.isEnabled, condition: condition, action: action)
    }

    private func load() {
        switch rule.condition {
        case .appLaunched(let id), .appQuit(let id), .appActivated(let id): bundleIdentifier = id
        case .batteryBelow(let value): percent = value
        case .powerAdapter(let value): connected = value
        case .wifiNetwork(let ssid): text = ssid
        case .bluetoothConnected(let part): text = part
        case .timeWindow(let window):
            start =
                Calendar.current.date(from: DateComponents(hour: window.start / 60, minute: window.start % 60)) ?? start
            end = Calendar.current.date(from: DateComponents(hour: window.end / 60, minute: window.end % 60)) ?? end
            weekdays = window.weekdays
        case .script(let check):
            text = check.command
            interval = check.interval
        case .iconChanged(let id): itemID = id
        }
        switch rule.action {
        case .revealItem(let id, let value):
            itemID = id
            seconds = value > 0 ? value : 10
        case .showZone(let value, let duration):
            zone = value
            seconds = duration > 0 ? duration : 10
        case .switchProfile(let id): profileID = id
        }
    }

    private static func kind(of condition: RuleCondition) -> ConditionKind {
        switch condition {
        case .appLaunched: .appLaunched
        case .appQuit: .appQuit
        case .appActivated: .appActivated
        case .batteryBelow: .battery
        case .powerAdapter: .adapter
        case .wifiNetwork: .wifi
        case .bluetoothConnected: .bluetooth
        case .timeWindow: .time
        case .script: .script
        case .iconChanged: .icon
        }
    }

    private static func kind(of action: RuleAction) -> ActionKind {
        switch action {
        case .revealItem: .reveal
        case .showZone: .zone
        case .switchProfile: .profile
        }
    }

    private static let weekdayOptions: [(day: Int, shortLabel: String)] = [
        (1, "Su"), (2, "Mo"), (3, "Tu"), (4, "We"), (5, "Th"), (6, "Fr"), (7, "Sa"),
    ]

    /// Regular apps that are running, by name.
    private static func runningApps() -> [(String, String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy != .prohibited }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }
}

// MARK: - Profiles

struct ProfilesPane: View {
    let model: FurlModel
    @State private var newName = ""

    var body: some View {
        Form {
            PaneHeaderCard(section: .profiles)
            Section {
                ForEach(model.profiles) { profile in
                    ProfileRow(model: model, profile: profile)
                }
            } header: {
                Text("Profiles", bundle: .module)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if model.identitiesUnknown {
                        Text(verbatim: Texts.cannotTellItemsApart)
                    }
                    Text(
                        "Switching a profile ⌘-drags items into place, which needs Accessibility access. To switch with a Focus, add Furl's filter in System Settings > Focus.",
                        bundle: .module)
                }
                .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    TextField(text: $newName, prompt: Text("Work, Presenting…", bundle: .module)) {
                        Text("New profile from the current layout", bundle: .module)
                    }
                    Button {
                        model.saveCurrentAsProfile(named: newName)
                        newName = ""
                    } label: {
                        Text("Save", bundle: .module)
                    }
                    .disabled(
                        newName.trimmingCharacters(in: .whitespaces).isEmpty || model.identitiesUnknown
                            || model.zonesUnknown)
                }
                HStack {
                    Button {
                        Task { await model.applyCleanSetupFromUI() }
                    } label: {
                        Text("Clean Setup", bundle: .module)
                    }
                    .disabled(model.isArranging)
                    .help(
                        Text(
                            "Moves every item that can move out of sight, for recordings and presentations.",
                            bundle: .module))
                    Spacer()
                    Button {
                        importProfiles()
                    } label: {
                        Text("Import…", bundle: .module)
                    }
                    Button {
                        exportProfiles()
                    } label: {
                        Text("Export…", bundle: .module)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func importProfiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.importProfiles(from: url)
    }

    private func exportProfiles() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "NookBar Profiles.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.exportProfiles(to: url)
    }
}

private struct ProfileRow: View {
    let model: FurlModel
    let profile: Profile
    @State private var name = ""
    private static let symbols = [
        "menubar.rectangle", "laptopcomputer", "sparkles.tv", "briefcase.fill",
        "moon.stars.fill", "gamecontroller.fill", "terminal.fill", "video.fill",
    ]

    var body: some View {
        HStack {
            Menu {
                ForEach(Self.symbols, id: \.self) { symbol in
                    Button {
                        var changed = profile
                        changed.symbol = symbol
                        model.update(changed)
                    } label: {
                        Label(symbol, systemImage: symbol)
                    }
                }
            } label: {
                Image(systemName: profile.symbol).frame(width: 20)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            TextField(text: $name) {
                Text("Name", bundle: .module)
            }
            .onSubmit {
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { return }
                var changed = profile
                changed.name = String(trimmed.prefix(64))
                model.update(changed)
            }
            .onChange(of: name) { _, newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, trimmed != profile.name else { return }
                var changed = profile
                changed.name = String(trimmed.prefix(64))
                model.update(changed)
            }
            Toggle(
                isOn: Binding(
                    get: { profile.isLocked },
                    set: { locked in
                        var changed = profile
                        changed.isLocked = locked
                        model.update(changed)
                    })
            ) {
                Text("Locked", bundle: .module)
            }
            .toggleStyle(.checkbox)
            .help(Text("A locked profile keeps its layout when you drag items by accident.", bundle: .module))
            if profile.id == model.activeProfile?.id, !model.recordingPaused {
                Text("Active", bundle: .module).foregroundStyle(.secondary).frame(width: 70)
            } else {
                Button {
                    Task { await model.activateProfileFromUI(id: profile.id) }
                } label: {
                    // While the menu bar is away from the active profile, applying it again puts the items back.
                    if profile.id == model.activeProfile?.id {
                        Text("Restore", bundle: .module)
                    } else {
                        Text("Apply", bundle: .module)
                    }
                }
                .frame(width: 70)
                .disabled(model.isArranging)
            }
            Button {
                model.deleteProfile(id: profile.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(model.profiles.count < 2)
            .accessibilityLabel(Text("Delete profile", bundle: .module))
        }
        .onAppear { name = profile.name }
    }
}

// MARK: - Appearance

struct AppearancePane: View {
    @Bindable var model: FurlModel
    @State private var display = ""

    private enum FillKind: String, CaseIterable, Identifiable {
        case none, solid, gradient, glass
        var id: Self { self }
    }

    var body: some View {
        Form {
            PaneHeaderCard(section: .appearance)
            Section {
                Toggle(isOn: $model.settings.style.usesPerDisplay) {
                    Text("A different style for each display", bundle: .module)
                }
                if model.settings.style.usesPerDisplay {
                    Picker(selection: $display) {
                        ForEach(NSScreen.screens, id: \.displayKey) { screen in
                            Text(verbatim: screen.localizedName).tag(screen.displayKey)
                        }
                    } label: {
                        Text("Display", bundle: .module)
                    }
                }
            }
            Section {
                Picker(selection: fillKind) {
                    Text("None", bundle: .module).tag(FillKind.none)
                    Text("Color", bundle: .module).tag(FillKind.solid)
                    Text("Gradient", bundle: .module).tag(FillKind.gradient)
                    Text("Frosted glass", bundle: .module).tag(FillKind.glass)
                } label: {
                    Text("Fill", bundle: .module)
                }
                switch style.wrappedValue.fill {
                case .solid(let color):
                    ColorPicker(
                        selection: Binding(
                            get: { Color(color) }, set: { style.wrappedValue.fill = .solid(RGBAColor($0)) })
                    ) {
                        Text("Color", bundle: .module)
                    }
                case .gradient(let first, let second):
                    ColorPicker(
                        selection: Binding(
                            get: { Color(first) }, set: { style.wrappedValue.fill = .gradient(RGBAColor($0), second) })
                    ) {
                        Text("Left", bundle: .module)
                    }
                    ColorPicker(
                        selection: Binding(
                            get: { Color(second) }, set: { style.wrappedValue.fill = .gradient(first, RGBAColor($0)) })
                    ) {
                        Text("Right", bundle: .module)
                    }
                default:
                    EmptyView()
                }
                LabeledContent {
                    Slider(value: rounded(style.cornerRadius, to: 1), in: 0...20)
                } label: {
                    Text("Corner radius: \(Int(style.wrappedValue.cornerRadius)) pt", bundle: .module)
                }
                LabeledContent {
                    Slider(value: rounded(style.borderWidth, to: 0.5), in: 0...3)
                } label: {
                    Text("Border: \(style.wrappedValue.borderWidth.formatted()) pt", bundle: .module)
                }
                if style.wrappedValue.borderWidth > 0 {
                    ColorPicker(
                        selection: Binding(
                            get: { Color(style.wrappedValue.borderColor) },
                            set: { style.wrappedValue.borderColor = RGBAColor($0) })
                    ) {
                        Text("Border color", bundle: .module)
                    }
                }
                Toggle(isOn: style.shadow) {
                    Text("Shadow under the menu bar", bundle: .module)
                }
                Toggle(isOn: style.separatePills) {
                    Text("A pill behind each item instead of one bar", bundle: .module)
                }
                if style.wrappedValue.hasPoorContrast(menuBarIsDark: Self.menuBarIsDark) {
                    Label {
                        Text("Icons may be hard to see on this color. Pick a lighter or darker one.", bundle: .module)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }
            } header: {
                Text("Menu bar style", bundle: .module)
            }
            Section {
                Button {
                    style.wrappedValue = MenuBarStyle()
                } label: {
                    Text("Use the macOS Look", bundle: .module)
                }
            } footer: {
                Text(
                    "Furl paints under the menu bar, so app menus and items stay on top. When Furl quits, the menu bar looks as before.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { display = NSScreen.main?.displayKey ?? NSScreen.screens.first?.displayKey ?? "" }
    }

    /// The style being edited: the shared one, or the chosen display's.
    private var style: Binding<MenuBarStyle> {
        Binding(
            get: { model.settings.style.style(forDisplay: display) },
            set: { value in
                if model.settings.style.usesPerDisplay {
                    model.settings.style.perDisplay[display] = value
                } else {
                    model.settings.style.shared = value
                }
            })
    }

    private var fillKind: Binding<FillKind> {
        Binding(
            get: {
                switch style.wrappedValue.fill {
                case .none: .none
                case .solid: .solid
                case .gradient: .gradient
                case .vibrancy: .glass
                }
            },
            set: { kind in
                switch kind {
                case .none: style.wrappedValue.fill = .none
                case .solid: style.wrappedValue.fill = .solid(RGBAColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6))
                case .gradient:
                    style.wrappedValue.fill = .gradient(
                        RGBAColor(red: 0.35, green: 0.2, blue: 0.6, alpha: 0.6),
                        RGBAColor(red: 0.1, green: 0.45, blue: 0.7, alpha: 0.6))
                case .glass: style.wrappedValue.fill = .vibrancy
                }
            })
    }

    private static var menuBarIsDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

// MARK: - Shortcuts

struct ShortcutsPane: View {
    let model: FurlModel
    @State private var addingItemShortcut: MenuBarItem?
    private static let actions: [HotKeyAction] = [
        .toggleHidden, .toggleAlwaysHidden, .secondaryBar, .quickSearch, .toggleFurlIcon, .focusMode,
    ]

    var body: some View {
        Form {
            PaneHeaderCard(section: .shortcuts)
            Section {
                ForEach(Self.actions, id: \.self) { action in
                    LabeledContent {
                        HotKeyRecorder(hotKey: Self.binding(model: model, action: action))
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: Texts.name(of: action, items: model.items, profiles: model.profiles))
                                .font(.headline)
                            Text(verbatim: Self.subtitle(of: action))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Shortcuts", bundle: .module)
            } footer: {
                Text("Click a field, then press the keys. Delete clears a shortcut, Escape cancels.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            if !model.profiles.isEmpty {
                Section {
                    ForEach(model.profiles) { profile in
                        LabeledContent {
                            HotKeyRecorder(
                                hotKey: Self.binding(model: model, action: .switchProfile(profileID: profile.id)))
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: profile.symbol).foregroundStyle(Color.accentColor)
                                Text(verbatim: profile.name).font(.headline)
                            }
                        }
                    }
                } header: {
                    Text("Profiles", bundle: .module)
                } footer: {
                    Text(verbatim: "Assign a shortcut to switch to a profile immediately.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                let itemBindings = model.settings.hotKeys.filter {
                    if case .clickItem = $0.action { return true }
                    return false
                }
                if itemBindings.isEmpty {
                    Text("Right-click an item under Menu Bar to give it a shortcut.", bundle: .module)
                        .foregroundStyle(.secondary)
                }
                ForEach(itemBindings, id: \.self) { binding in
                    HStack {
                        Text(verbatim: Texts.name(of: binding.action, items: model.items, profiles: model.profiles))
                        Spacer()
                        HotKeyRecorder(hotKey: Self.binding(model: model, action: binding.action))
                        Button {
                            model.settings.hotKeys.removeAll { $0.action == binding.action }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Menu {
                    ForEach(model.items) { item in
                        Button {
                            addingItemShortcut = item
                        } label: {
                            Text(verbatim: item.title)
                        }
                    }
                } label: {
                    Label {
                        Text(verbatim: "Add Item Shortcut…")
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .disabled(model.items.isEmpty)
            } header: {
                Text("Item shortcuts", bundle: .module)
            }
            if !model.failedHotKeys.isEmpty {
                Section {
                    ForEach(model.failedHotKeys, id: \.self) { binding in
                        Label {
                            Text("\(binding.hotKey.displayText) is taken by another app.", bundle: .module)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $addingItemShortcut) { item in
            ItemShortcutSheet(model: model, item: item)
        }
    }

    private static func subtitle(of action: HotKeyAction) -> String {
        switch action {
        case .toggleHidden: "Show or hide hidden items alongside your visible items"
        case .toggleAlwaysHidden: "Reveal all items, including always-hidden items"
        case .secondaryBar: "Open the floating secondary bar below the menu bar"
        case .quickSearch: "Open the command palette to search and click menu bar items"
        case .toggleFurlIcon: "Show or hide NookBar's own icon in the menu bar"
        case .focusMode: "Hide all items except those allowed in Focus Mode"
        case .clickItem, .switchProfile: ""
        }
    }

    /// The shortcut for an action, read from and written to the settings.
    static func binding(model: FurlModel, action: HotKeyAction) -> Binding<HotKey?> {
        Binding(
            get: { model.settings.hotKeys.first { $0.action == action }?.hotKey },
            set: { hotKey in
                model.settings.hotKeys.removeAll { $0.action == action }
                if let hotKey {
                    model.settings.hotKeys.removeAll { $0.hotKey == hotKey }
                    model.settings.hotKeys.append(HotKeyBinding(action: action, hotKey: hotKey))
                }
            })
    }
}
