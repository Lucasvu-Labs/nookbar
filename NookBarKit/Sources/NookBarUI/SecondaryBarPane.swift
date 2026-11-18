import AppKit
import NookBarCore
import SwiftUI

/// Settings › Secondary Bar (R7): the bar and item pictures with Screen Recording, the user's groups and spacers.
struct SecondaryBarPane: View {
    /// A spacer's widths (BAR-05).
    static let spacerWidths = SpacerWidth.presets

    @Bindable var bar: SecondaryBarController
    @Bindable var ownItems: OwnItemsController
    @Bindable var permissions: PermissionsModel
    var appIcon: (String) -> NSImage? = { _ in nil }

    var body: some View {
        Form {
            Section(String(localized: "Secondary Bar", bundle: .module)) {
                Text(
                    "When the hidden items do not fit beside the app's menus, a click on NookBar's icon shows them in a bar below the menu bar. Click an item there to open it.",
                    bundle: .module
                )
                .fixedSize(horizontal: false, vertical: true)
                Toggle(String(localized: "Always open Secondary Bar", bundle: .module), isOn: $bar.alwaysShow)
                    .toggleStyle(.switch)
                Text(
                    "When on, clicking NookBar's icon, Show/Hide widgets, or pointer reveal opens the Secondary Bar directly instead of expanding menu bar items.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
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
            GroupsSection(bar: bar, ownItems: ownItems, permissions: permissions, appIcon: appIcon)
            Section(String(localized: "Spacers", bundle: .module)) {
                ForEach(ownItems.items.spacers) { spacer in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Slider(
                                value: Binding(
                                    get: { spacer.width },
                                    set: { ownItems.setWidth($0, ofSpacer: spacer.id) }),
                                in: SpacerWidth.range,
                                step: 1
                            ) {
                                Text("Width", bundle: .module)
                            }
                            Text(String(localized: "\(Int(spacer.width)) pt", bundle: .module))
                                .monospacedDigit()
                                .frame(width: 46, alignment: .trailing)
                            Text("Style", bundle: .module)
                                .foregroundStyle(.secondary)
                            Picker(
                                String(localized: "Style", bundle: .module),
                                selection: Binding(
                                    get: { spacer.style },
                                    set: { ownItems.setStyle($0, ofSpacer: spacer.id) })
                            ) {
                                ForEach(SpacerStyle.allCases, id: \.self) { style in
                                    Text(style.menuTitle).tag(style)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 108)
                            Button(String(localized: "Delete", bundle: .module)) {
                                ownItems.removeSpacer(spacer.id)
                            }
                        }
                    }
                }
                HStack {
                    Text(
                        "Drag a spacer in Settings › Menu Bar, or add one here and place it per profile.",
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
    var appIcon: (String) -> NSImage? = { _ in nil }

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
                GroupRow(group: group, bar: bar, ownItems: ownItems, appIcon: appIcon)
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
    static func itemImage(for key: ItemKey, picture: ItemPicture?, appIcon: (String) -> NSImage?) -> NSImage {
        let cell = BarContent.Cell(
            key: key, appName: key.bundleIdentifier, width: 20, picture: picture, itemName: key.name)
        if let rendered = SecondaryBarCell.image(for: cell, appIcon: appIcon, fitting: NSSize(width: 20, height: 20)) {
            return rendered
        }
        let fallback = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: nil) ?? NSImage()
        fallback.isTemplate = true
        fallback.size = NSSize(width: 20, height: 20)
        return fallback
    }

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
    var appIcon: (String) -> NSImage? = { _ in nil }
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Picker(
                    String(localized: "Icon", bundle: .module),
                    selection: Binding(get: { group.symbol }, set: { symbol in update { $0.symbol = symbol } })
                ) {
                    ForEach(ItemGroup.symbols, id: \.self) { symbol in
                        Image(systemName: symbol).tag(symbol)
                    }
                }
                .labelsHidden()
                .frame(width: 52)
                TextField(
                    String(localized: "Name", bundle: .module),
                    text: Binding(get: { group.name }, set: { ownItems.rename(group: group.id, to: $0) }),
                    prompt: Text("Name", bundle: .module)
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                Button(String(localized: "Delete Group", bundle: .module)) { ownItems.removeGroup(group.id) }
            }
            HStack(spacing: 14) {
                Toggle(
                    String(localized: "Show name", bundle: .module),
                    isOn: Binding(get: { group.showsName }, set: { on in update { $0.showsName = on } }))
                Toggle(
                    String(localized: "Show count", bundle: .module),
                    isOn: Binding(get: { group.showsBadge }, set: { on in update { $0.showsBadge = on } }))
                Toggle(
                    String(localized: "Open on hover", bundle: .module),
                    isOn: Binding(get: { group.opensOnHover }, set: { on in update { $0.opensOnHover = on } }))
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
            ForEach(Array(group.members.enumerated()), id: \.element.key) { index, member in
                let picture = bar.pictures[member.key]
                let backing = SecondaryBarCell.contrastingBackingColor(
                    for: picture, darkAppearance: colorScheme == .dark)
                HStack(spacing: 6) {
                    Image(nsImage: Self.itemImage(for: member.key, picture: picture, appIcon: appIcon))
                        .frame(width: 20, height: 20)
                        .background {
                            if let backing {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color(nsColor: backing))
                            }
                        }
                    Text(Self.name(of: member.key, in: bar.lastFullReading))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        ownItems.moveMember(inGroup: group.id, from: index, to: index - 1)
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == 0)
                    .accessibilityLabel(String(localized: "Move Up", bundle: .module))
                    Button {
                        ownItems.moveMember(inGroup: group.id, from: index, to: index + 1)
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index >= group.members.count - 1)
                    .accessibilityLabel(String(localized: "Move Down", bundle: .module))
                    Button(String(localized: "Remove", bundle: .module)) { ownItems.removeMember(member.key) }
                }
            }
            let candidates = ownItems.candidates(in: bar.lastFullReading, running: bar.running)
            Menu(String(localized: "Add Item", bundle: .module)) {
                if candidates.isEmpty {
                    Text("No item to add", bundle: .module)
                }
                ForEach(candidates) { candidate in
                    Button {
                        ownItems.addMember(
                            candidate.key, toGroup: group.id, reading: bar.lastFullReading, running: bar.running)
                    } label: {
                        Label {
                            Text(candidate.appName + (candidate.key.name.map { " – " + $0 } ?? ""))
                        } icon: {
                            Image(
                                nsImage: Self.itemImage(
                                    for: candidate.key, picture: bar.pictures[candidate.key], appIcon: appIcon))
                        }
                    }
                }
            }
            .fixedSize()
        }
    }

    private func update(_ edit: (inout ItemGroup) -> Void) {
        var next = group
        edit(&next)
        ownItems.updateGroup(next)
    }
}

/// Settings › Widgets (R10): each widget's symbol, text and action.
struct WidgetsPane: View {
    /// The actions this build runs (R10, Q11).
    static let actions = WidgetAction.offered
    static let symbols = NookBarCore.Widget.symbols
    static let templates = WidgetTemplate.allCases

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
                    Menu(String(localized: "Add Preset", bundle: .module)) {
                        ForEach(Self.templates, id: \.self) { template in
                            Button {
                                ownItems.addWidget(from: template)
                            } label: {
                                Label(template.menuTitle, systemImage: template.makeWidget().drawnSymbol)
                            }
                        }
                    }
                    .fixedSize()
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

/// One widget: its enabled switch, symbol, text (at most 12 characters), action, Run and Delete.
struct WidgetRow: View {
    let widget: NookBarCore.Widget
    @Bindable var ownItems: OwnItemsController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(
                    String(localized: "Enabled", bundle: .module),
                    isOn: Binding(get: { widget.isEnabled }, set: { on in change { $0.isEnabled = on } })
                )
                .toggleStyle(.switch)
                Spacer()
                Button(String(localized: "Run", bundle: .module)) {
                    ownItems.runWidget(widget.id)
                }
                Button(String(localized: "Delete", bundle: .module)) { ownItems.removeWidget(widget.id) }
            }
            Picker(
                String(localized: "Symbol", bundle: .module),
                selection: Binding(get: { widget.symbol }, set: { symbol in change { $0.symbol = symbol } })
            ) {
                ForEach(WidgetsPane.symbols, id: \.self) { symbol in
                    Image(systemName: symbol).tag(symbol)
                }
            }
            TextField(
                String(localized: "Text", bundle: .module),
                text: Binding(get: { widget.badge }, set: { badge in change { $0.badge = badge } }),
                prompt: Text("Optional", bundle: .module))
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

extension WidgetTemplate {
    var menuTitle: String {
        makeWidget().action.effective.title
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
