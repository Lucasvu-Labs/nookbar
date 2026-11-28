import AppKit
import NookBarCore
import SwiftUI

/// Settings › Menu Bar (SPEC-FURL-2026-11-09-009): what NookBar has to say on top, the active profile, the zones as
/// wells that items drag between, the Palette, Customize, and the reading's details at the bottom.
struct MenuBarPane: View {
    @Bindable var model: MenuBarModel
    @Bindable var permissions: PermissionsModel
    var zones: ZonesController?
    var layout: LayoutController?
    var wells: ZoneWellsModel?
    var secondaryBar: SecondaryBarController?
    var pointerReveal: PointerRevealController?
    var appIcon: (String) -> NSImage? = { _ in nil }
    var menuBarIcon: NSImage? = nil
    var openSection: (SettingsSection) -> Void = { _ in }
    @State private var details = false

    var body: some View {
        let hasFullReading = layout?.lastFullReading != nil
        Form {
            Section {
                Text("Drag items between the zones to arrange your menu bar.", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let zones {
                    ZoneNotices(zones: zones)
                }
                if permissions.state(of: .accessibility) != .granted {
                    Text(
                        "NookBar needs Accessibility to read the items in the menu bar. Hiding and showing items will work without it.",
                        bundle: .module
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    PermissionRow(model: permissions, permission: .accessibility)
                }
                if let layout {
                    ArrangementNotices(
                        layout: layout, permissions: permissions,
                        omitting: ArrangementNotices.omitted(
                            fullReading: hasFullReading,
                            wellNotices: wells.map { [$0.staticUnavailableNotice, $0.transientNotice] }))
                }
            }
            // Once the bar is read, the Visible card names the profile in use; before that, its section does.
            if let layout, !hasFullReading {
                ProfileSection(layout: layout, openSection: openSection)
            }
            if let layout, let wells {
                Section {
                    if !hasFullReading {
                        Text(
                            "NookBar has not read the menu bar with every zone shown yet. Show every zone, or press Read Again in Details.",
                            bundle: .module
                        )
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ZoneWellsView(
                            model: wells, pictures: secondaryBar?.pictures ?? [:],
                            systemPictures: secondaryBar?.systemPictures(matching: layout.lastFullReading?.identities)
                                ?? [:],
                            appIcon: appIcon, openProfiles: { openSection(.profiles) })
                    }
                }
            }
            if let zones {
                CustomizeSection(
                    zones: zones, secondaryBar: secondaryBar, pointerReveal: pointerReveal, permissions: permissions,
                    menuBarIcon: menuBarIcon, openSection: openSection)
                DisplaysSection(zones: zones)
            }
            Section {
                DisclosureGroup(String(localized: "Details", bundle: .module), isExpanded: $details) {
                    if permissions.state(of: .accessibility) == .granted {
                        MenuBarStatus(model: model)
                        if !model.rows.isEmpty {
                            Text("Items, left to right", bundle: .module).font(.headline)
                            ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                                MenuBarItemRow(row: row)
                            }
                        }
                        if let decision = model.decision, model.shown != nil {
                            Text("Layout", bundle: .module).font(.headline)
                            LayoutDecisionView(decision: decision)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The zones' notices, and Show Hidden Items or Hide Items, which reach the zones while macOS hides the icon (HIDE-02).
/// Each row is keyed by its notice's kind: the arrangement's notices share the section (SPEC-FURL-2026-11-13-002 R1).
struct ZoneNotices: View {
    @Bindable var zones: ZonesController

    var body: some View {
        ForEach(zones.notices, id: \.rowID) { notice in
            Label(notice.text, systemImage: notice.symbol)
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            Text(
                "Click NookBar's icon to show or hide the items left of it; Option-click for Always Hidden too.",
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if zones.visibility.isShown(.hidden) {
                Button(String(localized: "Hide Items", bundle: .module)) { zones.hideItems() }
            } else {
                Button(String(localized: "Show Hidden Items", bundle: .module)) { zones.showHiddenItems() }
            }
        }
    }
}

/// The arrangement's notices, with Restore and Keep This Layout while the layout is unsettled (HIDE-22). Each row is keyed
/// by its notice's kind: the zones' notices share the section (SPEC-FURL-2026-11-13-002 R1).
struct ArrangementNotices: View {
    static let inlineDuplicates: Set<String> = [
        LayoutController.Notice.recordsDrags.rowID,
        LayoutController.Notice.locked("").rowID,
        LayoutController.Notice.running(.settings, moved: 0, of: 0).rowID,
        LayoutController.Notice.switching(to: "", moved: 0, of: 0).rowID,
    ]

    /// The notices the top section leaves to the wells, once a full reading draws them: `wellNotices` are the ones
    /// the wells show now, nil without wells. Only those are left out, so a locked profile stays named while the
    /// wells show another notice (SPEC-FURL-2026-11-18-008 R4).
    static func omitted(fullReading: Bool, wellNotices: [LayoutController.Notice?]?) -> Set<String> {
        guard fullReading, let wellNotices else { return [] }
        return inlineDuplicates.intersection(wellNotices.compactMap { $0?.rowID })
    }

    @Bindable var layout: LayoutController
    @Bindable var permissions: PermissionsModel
    /// Whether the lock's notice shows: Settings › Profiles shows the lock in the profile's row instead.
    var showsLock = true
    var omitting: Set<String> = []

    static func visible(
        in notices: [LayoutController.Notice], showsLock: Bool, omitting: Set<String> = []
    ) -> [LayoutController.Notice] {
        notices.filter { notice in
            if case .locked = notice, !showsLock { return false }
            return !omitting.contains(notice.rowID)
        }
    }

    private var busy: Bool {
        if case .running = layout.activity { true } else { false }
    }

    private var shown: [LayoutController.Notice] {
        Self.visible(in: layout.notices, showsLock: showsLock, omitting: omitting)
    }

    var body: some View {
        ForEach(shown, id: \.rowID) { notice in
            VStack(alignment: .leading, spacing: 8) {
                Label(notice.text, systemImage: notice.symbol)
                    .fixedSize(horizontal: false, vertical: true)
                switch notice {
                case .unsettled:
                    HStack {
                        Spacer()
                        Button(String(localized: "Keep This Layout", bundle: .module)) { layout.keepThisLayout() }
                            .disabled(busy || layout.editBlock != nil)
                        Button(String(localized: "Restore", bundle: .module)) { layout.restore() }
                            .disabled(busy || !layout.canDrag)
                    }
                case .running, .switching:
                    // PROF-07: Stop ends the run before its next drag.
                    HStack {
                        Spacer()
                        Button(String(localized: "Stop", bundle: .module)) { layout.cancel() }
                    }
                case .mode(.focusMode):
                    HStack {
                        Spacer()
                        Button(String(localized: "Turn Off", bundle: .module)) { layout.setFocusMode(false) }
                            .disabled(busy || !layout.canDrag)
                    }
                case .mode(.cleanSetup):
                    HStack {
                        Spacer()
                        Button(String(localized: "Done", bundle: .module)) { layout.endCleanSetup() }
                            .disabled(busy || !layout.canDrag)
                    }
                default:
                    EmptyView()
                }
                if notice == .needsAccessibility || notice == .cannotPost {
                    PermissionRow(model: permissions, permission: .accessibility)
                }
            }
        }
    }
}

/// The profile in use, with its symbol, its lock and its counts, and Profiles… (SPEC-FURL-2026-11-09-009 R5, modified by
/// R1 of slice 8).
struct ProfileSection: View {
    let layout: LayoutController
    var openSection: (SettingsSection) -> Void = { _ in }

    var body: some View {
        Section(String(localized: "Profile", bundle: .module)) {
            HStack {
                if let profile = layout.profiles?.active {
                    let counts = LayoutCounts(profile)
                    Image(systemName: profile.symbol)
                    Text(verbatim: profile.name)
                    Text("Active", bundle: .module)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.3)))
                    if profile.locked {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(String(localized: "Locked", bundle: .module))
                    }
                    Spacer()
                    Text(
                        "\(counts.visible) visible, \(counts.hidden) hidden, \(counts.alwaysHidden) always hidden",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                } else {
                    Text("No layout saved yet.", bundle: .module)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                Button(String(localized: "Profiles…", bundle: .module)) { openSection(.profiles) }
            }
        }
    }
}

/// Customize (R6): the icon, the divider lines, auto-collapse, item pictures with Retake Pictures, and Groups.
struct CustomizeSection: View {
    @Bindable var zones: ZonesController
    var secondaryBar: SecondaryBarController?
    var pointerReveal: PointerRevealController?
    @Bindable var permissions: PermissionsModel
    var menuBarIcon: NSImage? = nil
    var openSection: (SettingsSection) -> Void

    private var menuLogo: NSImage? {
        guard let copy = menuBarIcon?.copy() as? NSImage else { return nil }
        copy.isTemplate = true
        copy.size = NSSize(width: 16, height: 14)
        return copy
    }

    var body: some View {
        let pickerLogo = menuLogo
        Section(String(localized: "Customize", bundle: .module)) {
            Picker(String(localized: "Icon", bundle: .module), selection: $zones.iconStyle) {
                ForEach(IconStyle.allCases, id: \.self) { style in
                    Label {
                        Text(style.title)
                    } icon: {
                        IconStyleGlyph(style: style, logo: pickerLogo)
                    }
                    .tag(style)
                }
            }
            IconPreviewGrid(selection: $zones.iconStyle, logo: pickerLogo)
            Toggle(String(localized: "Show divider lines", bundle: .module), isOn: $zones.dividerLines)
                .toggleStyle(.switch)
            // R1 of SPEC-FURL-2026-11-19-002: the gap beside a shown zone's divider, for both zones.
            Picker(String(localized: "Gap beside the divider", bundle: .module), selection: $zones.dividerGap) {
                ForEach(DividerGap.allCases, id: \.self) { gap in
                    Text(gap.title).tag(gap)
                }
            }
            Toggle(String(localized: "Collapse automatically", bundle: .module), isOn: $zones.autoCollapse)
                .toggleStyle(.switch)
            if zones.autoCollapse {
                Stepper(value: $zones.autoCollapseDelay, in: AutoCollapse.delays) {
                    Text(
                        String(
                            localized: "After \(zones.autoCollapseDelay) seconds away from the menu bar",
                            bundle: .module))
                }
            }
            // R6 of SPEC-FURL-2026-11-20-003.
            Toggle(
                String(localized: "Show Hidden items on a display with room", bundle: .module),
                isOn: $zones.showsHiddenWithRoom
            )
            .toggleStyle(.switch)
            Text(
                "Where the menu bar has room for every Visible and Hidden item, Hidden stays shown. On a display without that room, such as a MacBook's with its notch, the zones stay as you left them.",
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Toggle(String(localized: "Keep items right of the notch", bundle: .module), isOn: $zones.moveFromNotch)
                .toggleStyle(.switch)
            Text(
                "On a display with a notch, NookBar moves the Visible items that do not fit right of it into Hidden. Moving items needs Accessibility.",
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if let pointerReveal {
                RevealRows(reveal: pointerReveal)
            }
            if let secondaryBar {
                PicturesRow(bar: secondaryBar, permissions: permissions, zones: zones)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Groups", bundle: .module)
                    Text("Group items behind a button of their own.", bundle: .module)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Open Secondary Bar…", bundle: .module)) { openSection(.secondaryBar) }
            }
        }
    }
}

/// Settings › Menu Bar › Displays (HIDE-09, R6 of slice 10): with more than one display plugged in, each with its own
/// auto-collapse choice; the zones each display was left with come back by themselves.
struct DisplaysSection: View {
    @Bindable var zones: ZonesController

    var body: some View {
        if !zones.displayRows.isEmpty {
            Section(String(localized: "Displays", bundle: .module)) {
                ForEach(zones.displayRows) { row in
                    Picker(
                        selection: Binding(
                            get: { zones.autoCollapseChoice(for: row.key) },
                            set: { zones.setAutoCollapseChoice($0, for: row.key) })
                    ) {
                        ForEach(AutoCollapseChoice.allCases, id: \.self) { choice in
                            Text(choice.title).tag(choice)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                            if row.position == 1 {
                                Text("Main display", bundle: .module)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Text(
                    "NookBar remembers whether you left the zones shown on each display, and collapses them as that display's choice says.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension AutoCollapseChoice {
    /// The choice in the user's words (R6 of slice 10).
    var title: String {
        switch self {
        case .sameAsAll: String(localized: "Same as all displays", bundle: .module)
        case .on: String(localized: "Collapse automatically", bundle: .module)
        case .off: String(localized: "Keep shown", bundle: .module)
        }
    }
}

extension ZonesController.DisplayRow {
    /// The display's name, or its place when macOS gives it none (R6 of slice 10).
    var title: String {
        if let name, !name.isEmpty {
            return name
        }
        return String(localized: "Display \(position)", bundle: .module)
    }
}

/// Hover, a click and scrolling over the stretch NookBar's collapsed items hold (HIDE-03, R10 of slice 7).
struct RevealRows: View {
    @Bindable var reveal: PointerRevealController

    var body: some View {
        Toggle(String(localized: "Show hidden items on hover", bundle: .module), isOn: $reveal.revealOnHover)
            .toggleStyle(.switch)
        if reveal.revealOnHover {
            Picker(String(localized: "Hover delay", bundle: .module), selection: $reveal.hoverDelay) {
                ForEach([100, 200, 300, 500, 1000, 2000], id: \.self) { milliseconds in
                    Text(String(localized: "\(milliseconds) ms", bundle: .module)).tag(milliseconds)
                }
            }
        }
        Toggle(String(localized: "Show hidden items on click", bundle: .module), isOn: $reveal.revealOnClick)
            .toggleStyle(.switch)
        Toggle(String(localized: "Scroll or swipe to show and hide", bundle: .module), isOn: $reveal.revealOnScroll)
            .toggleStyle(.switch)
        Text(
            "These work over the empty part of the menu bar where NookBar keeps hidden items.",
            bundle: .module
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Item pictures, shared with Settings › Secondary Bar (BAR-02), and Retake Pictures, which shows every zone so the
/// next reading takes them again.
struct PicturesRow: View {
    @Bindable var bar: SecondaryBarController
    @Bindable var permissions: PermissionsModel
    let zones: ZonesController

    var body: some View {
        Toggle(String(localized: "Show item pictures", bundle: .module), isOn: $bar.itemPictures)
            .toggleStyle(.switch)
        if bar.itemPictures {
            if permissions.state(of: .screenRecording) != .granted {
                PermissionRow(model: permissions, permission: .screenRecording)
            } else {
                HStack {
                    Text(
                        "NookBar takes pictures whenever it reads the menu bar with every zone shown.", bundle: .module
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(String(localized: "Retake Pictures", bundle: .module)) { zones.showEveryZone() }
                }
            }
        }
    }
}

extension ZonesController.Notice {
    /// The notice in the user's words.
    var text: String {
        switch self {
        case .uncleanStart:
            String(
                localized:
                    "NookBar did not quit normally last time, so every zone is shown. Click NookBar's icon to hide them again.",
                bundle: .module)
        case .problem(.outOfOrder):
            String(
                localized:
                    "NookBar's items are out of order, so every zone is shown. ⌘-drag them back: each divider beside its gap, the Always Hidden pair left of the Hidden pair, both left of NookBar's icon.",
                bundle: .module)
        case .problem(.missing):
            String(
                localized:
                    "One of NookBar's items is turned off, so every zone is shown. Turn NookBar on in System Settings › Menu Bar.",
                bundle: .module)
        case .problem(.lengthsExhausted):
            String(
                localized:
                    "macOS would not keep NookBar's dividers long enough on this display, so every zone is shown.",
                bundle: .module)
        case .problem(.notPlaced):
            String(
                localized:
                    "Some of NookBar's items are not in the menu bar yet, so every zone is shown. They hide again once macOS has placed them.",
                bundle: .module)
        case .iconWithoutRoom:
            String(
                localized:
                    "The menu bar has no room for NookBar's icon, so macOS hides it. The zones stay as they are; Show Hidden Items opens Hidden from here.",
                bundle: .module)
        case .hiddenMayShow:
            String(
                localized:
                    "Some items in Hidden may still be in view: on this display the dividers cannot push them further.",
                bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .uncleanStart, .problem: "exclamationmark.triangle"
        case .iconWithoutRoom, .hiddenMayShow: "info.circle"
        }
    }

    /// The notice's row in Settings › Menu Bar: one per kind of notice, and never an arrangement notice's, since a
    /// grouped Form draws one row per identity across a whole section, where the arrangement's notices are listed too
    /// (SPEC-FURL-2026-11-13-002 R1). At most one problem shows at a time, so the problems share a row.
    var rowID: String {
        switch self {
        case .uncleanStart: "zones.unclean-start"
        case .problem: "zones.problem"
        case .iconWithoutRoom: "zones.icon-without-room"
        case .hiddenMayShow: "zones.hidden-may-show"
        }
    }
}

extension DividerGap {
    /// The gap's name in Settings (R1 of SPEC-FURL-2026-11-19-002).
    var title: String {
        switch self {
        case .blank: String(localized: "Blank", bundle: .module)
        case .arrow: String(localized: "Arrow", bundle: .module)
        }
    }
}

extension IconStyle {
    /// The style's name in Settings.
    var title: String {
        switch self {
        case .nookBar: String(localized: "NookBar logo", bundle: .module)
        case .chevron: String(localized: "Chevron", bundle: .module)
        case .ellipsis: String(localized: "Ellipsis", bundle: .module)
        case .lines: String(localized: "Lines", bundle: .module)
        case .sparkles: String(localized: "Sparkles", bundle: .module)
        case .circle: String(localized: "Circles", bundle: .module)
        case .bolt: String(localized: "Bolt", bundle: .module)
        case .flame: String(localized: "Flame", bundle: .module)
        case .star: String(localized: "Star", bundle: .module)
        case .moon: String(localized: "Moon & Stars", bundle: .module)
        case .wand: String(localized: "Magic Wand", bundle: .module)
        case .cat: String(localized: "Cat", bundle: .module)
        }
    }
}

/// Renders one `IconStyle`'s glyph cleanly inside both the dropdown `Picker` and preview tiles.
private struct IconStyleGlyph: View {
    let style: IconStyle
    let logo: NSImage?

    var body: some View {
        if let symbol = style.symbolName {
            Image(systemName: symbol)
        } else if let logo {
            Image(nsImage: logo)
                .renderingMode(.template)
        } else {
            Image(systemName: "menubar.dock.rectangle")
        }
    }
}

/// Visual icon selector grid so users immediately see what `Chevron` and every fun icon look like before picking.
private struct IconPreviewGrid: View {
    @Binding var selection: IconStyle
    let logo: NSImage?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(IconStyle.allCases, id: \.self) { style in
                let selected = selection == style
                Button {
                    selection = style
                } label: {
                    VStack(spacing: 4) {
                        IconStyleGlyph(style: style, logo: logo)
                            .font(.system(size: 14, weight: .medium))
                            .frame(height: 18)
                        // fx-49: the chosen tile's title turns semibold too, as PresetCard's does, so the choice
                        // never rests on the accent alone (about 2.4 to 2.9:1 for graphics in Dark Mode).
                        Text(style.title)
                            .font(.caption2)
                            .fontWeight(selected ? .semibold : .regular)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                    .foregroundStyle(Color.primary)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                selected ? Color.accentColor : Color.primary.opacity(0.10),
                                lineWidth: selected ? 1.5 : 1)
                    )
                }
                .buttonStyle(.plain)
                .help(style.title)
                .accessibilityLabel(style.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// When NookBar read the menu bar, what it found, whether NookBarScanner answers, and Read Again.
struct MenuBarStatus: View {
    @Bindable var model: MenuBarModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch (model.scannerState, model.shown) {
            case (.notAnswering, nil):
                Label(
                    String(
                        localized: "NookBarScanner is not answering. NookBar has not read the menu bar yet.",
                        bundle: .module),
                    systemImage: "exclamationmark.triangle")
            case (.notAnswering, .some(let reading)):
                Label(
                    String(
                        localized:
                            "NookBarScanner is not answering. The list is the last complete reading, which may be out of date.",
                        bundle: .module),
                    systemImage: "exclamationmark.triangle")
                ReadingFacts(reading: reading)
            case (_, nil):
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Reading the menu bar…", bundle: .module)
                }
            case (_, .some(let reading)):
                ReadingFacts(reading: reading)
                if let notice = reading.incompleteNotice {
                    Text(notice)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button(String(localized: "Read Again", bundle: .module)) { model.readAgain() }
            }
        }
    }
}

/// A reading's time, counts and duration.
struct ReadingFacts: View {
    let reading: MenuBarReading

    var body: some View {
        LabeledContent(
            String(localized: "Read", bundle: .module),
            value: reading.readDate.formatted(.relative(presentation: .named)))
        LabeledContent(
            String(localized: "Apps read", bundle: .module),
            value: String(
                localized: "\(reading.apps(.read)) of \(reading.scan.apps.count)", bundle: .module))
        LabeledContent(String(localized: "Items", bundle: .module), value: "\(reading.items.count)")
        LabeledContent(
            String(localized: "Time taken", bundle: .module),
            value: String(localized: "\(Int(reading.scan.duration / .milliseconds(1))) ms", bundle: .module))
    }
}

/// HIDE-19's decision on the last reading, and why it holds (R7).
struct LayoutDecisionView: View {
    let decision: LayoutSaveGate.Decision

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch decision {
            case .record:
                Label(
                    String(localized: "This reading could become a saved layout.", bundle: .module),
                    systemImage: "checkmark.circle")
            case .hold(let reasons):
                Text("A layout would not be saved now:", bundle: .module)
                ForEach(LayoutSaveGate.HoldReason.allCases.filter(reasons.contains), id: \.self) { reason in
                    Label(reason.explanation, systemImage: "pause.circle")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("NookBar saves a layout only from a reading taken with every zone shown.", bundle: .module)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// One item of the list: its app, its own name when its app lists several, and its kind.
struct MenuBarItemRow: View {
    let row: MenuBarRow

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.appName)
                if let itemName = row.itemName {
                    Text(verbatim: itemName)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if row.locked {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(String(localized: "Locked", bundle: .module))
            }
            Text(row.kind.title)
                .foregroundStyle(.secondary)
        }
    }
}

extension MenuBarRow.Kind {
    var title: String {
        switch self {
        case .nookBar(.icon): String(localized: "NookBar's icon", bundle: .module)
        case .nookBar(.hiddenDivider): String(localized: "NookBar's divider for Hidden", bundle: .module)
        case .nookBar(.hiddenExtension): String(localized: "NookBar's extension for Hidden", bundle: .module)
        case .nookBar(.alwaysHiddenDivider): String(localized: "NookBar's divider for Always Hidden", bundle: .module)
        case .nookBar(.alwaysHiddenExtension):
            String(localized: "NookBar's extension for Always Hidden", bundle: .module)
        // The filler has no text of its own: it is one more of NookBar's items here (SPEC-FURL-2026-11-24-004).
        case .nookBar(.hiddenFiller), .nookBar(nil): String(localized: "NookBar's item", bundle: .module)
        case .named: String(localized: "Named", bundle: .module)
        case .system: String(localized: "System item", bundle: .module)
        case .unnamed: String(localized: "Known only by its place", bundle: .module)
        }
    }
}

extension MenuBarReading {
    /// What Settings › Menu Bar says under an incomplete reading: the apps that did not answer in time, by name, when one
    /// to three distinct names remain, or else that some apps did not; nil for a complete reading. The names are for this
    /// pane alone, never the log or Copy Diagnostics (SPEC-FURL-2026-11-20-004).
    var incompleteNotice: String? {
        guard !isComplete else { return nil }
        let names = timedOutAppNames
        guard (1...3).contains(names.count) else {
            return String(localized: "Some apps did not answer in time, so the list may miss items.", bundle: .module)
        }
        return String(
            format: String(localized: "%@ did not answer in time, so the list may miss items.", bundle: .module),
            Self.listing(names, localization: Bundle.module.preferredLocalizations.first ?? "en"))
    }

    /// `names` as one list, joined in the language of `localization`, the one the sentence around it comes from: the
    /// region's own locale may speak another language, as en_US does under NookBar's Vietnamese.
    static func listing(_ names: [String], localization: String) -> String {
        names.formatted(.list(type: .and).locale(Locale(identifier: localization)))
    }
}

extension LayoutSaveGate.HoldReason {
    /// Why a reading would not become a layout, in the user's words.
    var explanation: String {
        switch self {
        case .temporaryItems:
            String(localized: "Some items are known only by their place in the menu bar.", bundle: .module)
        case .ownItemsMissing:
            String(localized: "NookBar did not find its own icon and dividers.", bundle: .module)
        case .zonesCollapsed:
            String(localized: "A zone was collapsed, so its items are not in the reading.", bundle: .module)
        case .incompleteReading:
            String(localized: "The reading is incomplete.", bundle: .module)
        case .menuBarHidden:
            String(
                localized: "The main display's menu bar is hidden, as under a full-screen video.", bundle: .module)
        case .recordingPaused:
            String(localized: "Recording layouts is paused.", bundle: .module)
        case .arranging:
            String(localized: "NookBar is arranging items.", bundle: .module)
        case .unsettled:
            String(localized: "The menu bar changed less than 25 seconds ago.", bundle: .module)
        }
    }
}
