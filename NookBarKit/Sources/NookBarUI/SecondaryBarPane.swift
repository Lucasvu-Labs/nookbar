import NookBarCore
import SwiftUI

/// Settings › Secondary Bar (R7): the bar and item pictures with Screen Recording, the user's groups and spacers.
struct SecondaryBarPane: View {
    /// A spacer's widths (BAR-05).
    static let spacerWidths = SpacerWidth.presets

    @Bindable var bar: SecondaryBarController
    @Bindable var ownItems: OwnItemsController
    @Bindable var permissions: PermissionsModel

    var body: some View {
        Form {
            Section(String(localized: "Secondary Bar", bundle: .module)) {
                Text(
                    "When the hidden items do not fit beside the app's menus, a click on NookBar's icon shows them in a bar below the menu bar. Click an item there to open it.",
                    bundle: .module
                )
                .fixedSize(horizontal: false, vertical: true)
                Toggle(String(localized: "Show item pictures", bundle: .module), isOn: $bar.itemPictures)
                    .toggleStyle(.switch)
                Text(
                    "Pictures need Screen Recording. NookBar keeps them in memory only and never saves them.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                if bar.itemPictures, permissions.state(of: .screenRecording) != .granted {
                    PermissionRow(model: permissions, permission: .screenRecording)
                }
                HStack {
                    Spacer()
                    Button(String(localized: "Show Secondary Bar", bundle: .module)) {
                        bar.open(.zones([.alwaysHidden, .hidden]), anchor: nil)
                    }
                }
            }
            GroupsSection(bar: bar, ownItems: ownItems, permissions: permissions)
            Section(String(localized: "Spacers", bundle: .module)) {
                ForEach(ownItems.items.spacers) { spacer in
                    HStack {
                        Picker(
                            String(localized: "Width", bundle: .module),
                            selection: Binding(
                                get: { spacer.width }, set: { ownItems.setWidth($0, ofSpacer: spacer.id) })
                        ) {
                            ForEach(Self.spacerWidths, id: \.self) { width in
                                Text(String(localized: "\(Int(width)) pt", bundle: .module)).tag(width)
                            }
                        }
                        Button(String(localized: "Delete", bundle: .module)) { ownItems.removeSpacer(spacer.id) }
                    }
                }
                HStack {
                    Text(
                        "A new item appears at the left end of the menu bar, so every zone shows: ⌘-drag it where you want it.",
                        bundle: .module
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(String(localized: "Add Spacer", bundle: .module)) { ownItems.addSpacer() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The groups: each with its name, its members and an Add Item menu of the items it may take (R6).
struct GroupsSection: View {
    @Bindable var bar: SecondaryBarController
    @Bindable var ownItems: OwnItemsController
    @Bindable var permissions: PermissionsModel

    var body: some View {
        Section(String(localized: "Groups", bundle: .module)) {
            Text(
                "An item in a group waits in Hidden, and the group's button opens the secondary bar with it.",
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if let refusal = ownItems.refusal {
                HStack {
                    Label(refusal.text, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                    if refusal.offersSettings {
                        Spacer()
                        Button(String(localized: "Open Settings", bundle: .module)) {
                            permissions.openSystemSettings(.accessibility)
                        }
                    }
                }
            }
            ForEach(ownItems.items.groups) { group in
                GroupRow(group: group, bar: bar, ownItems: ownItems)
            }
            HStack {
                Spacer()
                Button(String(localized: "Add Group", bundle: .module)) {
                    ownItems.addGroup(name: String(localized: "Group", bundle: .module))
                }
            }
        }
    }
}

/// One group: its name, its members with Remove, Add Item and Delete Group.
struct GroupRow: View {
    /// A member as the user knows it: its app's name from the last reading and its own name when its app has several,
    /// else the key, for an app that is not running.
    static func name(of key: ItemKey, in reading: MenuBarReading?) -> String {
        guard let reading, let index = reading.identities.firstIndex(of: .stable(key)) else {
            return key.name.map { key.bundleIdentifier + " – " + $0 } ?? key.bundleIdentifier
        }
        let app = reading.items[index].appName
        return key.name.map { app + " – " + $0 } ?? app
    }

    let group: ItemGroup
    @Bindable var bar: SecondaryBarController
    @Bindable var ownItems: OwnItemsController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField(
                    String(localized: "Name", bundle: .module),
                    text: Binding(get: { group.name }, set: { ownItems.rename(group: group.id, to: $0) }))
                Button(String(localized: "Delete Group", bundle: .module)) { ownItems.removeGroup(group.id) }
            }
            ForEach(group.members, id: \.key) { member in
                HStack {
                    Text(Self.name(of: member.key, in: bar.lastFullReading))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Remove", bundle: .module)) { ownItems.removeMember(member.key) }
                }
            }
            let candidates = ownItems.candidates(in: bar.lastFullReading, running: bar.running)
            Menu(String(localized: "Add Item", bundle: .module)) {
                if candidates.isEmpty {
                    Text("No item to add", bundle: .module)
                }
                ForEach(candidates) { candidate in
                    Button(candidate.appName + (candidate.key.name.map { " – " + $0 } ?? "")) {
                        ownItems.addMember(
                            candidate.key, toGroup: group.id, reading: bar.lastFullReading, running: bar.running)
                    }
                }
            }
            .fixedSize()
        }
    }
}

/// Settings › Widgets (R10): each widget's symbol, text and action.
struct WidgetsPane: View {
    /// The actions this build runs (R10, Q11).
    static let actions = WidgetAction.offered
    static let symbols = NookBarCore.Widget.symbols

    @Bindable var ownItems: OwnItemsController

    var body: some View {
        Form {
            Section(String(localized: "Widgets", bundle: .module)) {
                Text(
                    "A widget is a menu bar item of your own that shows or hides the hidden items, opens the secondary bar or Quick Search, turns Focus Mode on or off, or opens Settings.",
                    bundle: .module
                )
                .fixedSize(horizontal: false, vertical: true)
                ForEach(ownItems.items.widgets) { widget in
                    WidgetRow(widget: widget, ownItems: ownItems)
                }
                HStack {
                    Spacer()
                    Button(String(localized: "Add Widget", bundle: .module)) {
                        ownItems.addWidget(symbol: Self.symbols[0], badge: "", action: .secondaryBar)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// One widget: its symbol, its text (at most 12 characters) and its action, and Delete.
struct WidgetRow: View {
    let widget: NookBarCore.Widget
    @Bindable var ownItems: OwnItemsController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker(
                    String(localized: "Symbol", bundle: .module),
                    selection: Binding(get: { widget.symbol }, set: { symbol in change { $0.symbol = symbol } })
                ) {
                    ForEach(WidgetsPane.symbols, id: \.self) { symbol in
                        Label(symbol, systemImage: symbol).tag(symbol)
                    }
                }
                Button(String(localized: "Delete", bundle: .module)) { ownItems.removeWidget(widget.id) }
            }
            TextField(
                String(localized: "Text", bundle: .module),
                text: Binding(get: { widget.badge }, set: { badge in change { $0.badge = badge } }))
            Picker(
                String(localized: "Action", bundle: .module),
                selection: Binding(get: { widget.action.effective }, set: { action in change { $0.action = action } })
            ) {
                ForEach(WidgetsPane.actions, id: \.self) { action in
                    Text(action.title).tag(action)
                }
            }
        }
    }

    /// Hands the controller the widget with one field changed.
    private func change(_ edit: (inout NookBarCore.Widget) -> Void) {
        var changed = widget
        edit(&changed)
        ownItems.updateWidget(changed)
    }
}

extension OwnItemsController.Refusal {
    /// Why an item did not join a group, in the user's words.
    var text: String {
        switch self {
        case .noAccessibility:
            String(localized: "NookBar needs Accessibility to move items into a group.", bundle: .module)
        case .cannotPost:
            String(localized: "macOS does not let NookBar move items right now.", bundle: .module)
        case .recording:
            String(
                localized: "This copy of NookBar records its drags, so it cannot move items into a group.",
                bundle: .module)
        case .notMovable:
            String(localized: "NookBar cannot move that item.", bundle: .module)
        case .inAnotherGroup:
            String(localized: "That item is already in a group.", bundle: .module)
        case .cannotPlan:
            String(
                localized: "NookBar cannot move items now: an item in the menu bar is known only by its place.",
                bundle: .module)
        case .locked:
            String(
                localized: "The profile in use is locked, so groups cannot change. Unlock it in Settings › Profiles.",
                bundle: .module)
        case .modeOn:
            String(
                localized: "Turn off Focus Mode or finish Clean Setup before you change a group.", bundle: .module)
        }
    }

    /// Whether the pane offers Open Settings beside it.
    var offersSettings: Bool {
        self == .noAccessibility
    }
}
