import NookBarCore
import SwiftUI

/// Settings › Menu Bar: the hiding settings and the zones' notices (slice 4, R12), what NookBar read from the menu bar
/// (slice 3, R8), and the arrangement, where the user moves items between zones (slice 5, R9).
struct MenuBarPane: View {
    @Bindable var model: MenuBarModel
    @Bindable var permissions: PermissionsModel
    var zones: ZonesController?
    var layout: LayoutController?

    var body: some View {
        Form {
            if let zones {
                HidingSection(zones: zones)
            }
            if permissions.state(of: .accessibility) != .granted {
                Section {
                    Text(
                        "NookBar needs Accessibility to read the items in the menu bar. Hiding and showing items will work without it.",
                        bundle: .module
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    PermissionRow(model: permissions, permission: .accessibility)
                }
            } else {
                Section {
                    MenuBarStatus(model: model)
                }
                if let layout, layout.lastFullReading != nil || !layout.notices.isEmpty {
                    ArrangementSection(layout: layout, permissions: permissions)
                }
                if !model.rows.isEmpty {
                    Section(String(localized: "Items, left to right", bundle: .module)) {
                        ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                            MenuBarItemRow(row: row)
                        }
                    }
                }
                if let decision = model.decision, model.shown != nil {
                    Section(String(localized: "Layout", bundle: .module)) {
                        LayoutDecisionView(decision: decision)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The hiding settings, Show Hidden Items or Hide Items, and what NookBar has to say about its zones (R12). It needs no
/// permission.
struct HidingSection: View {
    @Bindable var zones: ZonesController

    var body: some View {
        Section(String(localized: "Hiding", bundle: .module)) {
            ForEach(Array(zones.notices.enumerated()), id: \.offset) { _, notice in
                Label(notice.text, systemImage: notice.symbol)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker(String(localized: "Icon", bundle: .module), selection: $zones.iconStyle) {
                ForEach(IconStyle.allCases, id: \.self) { style in
                    Text(style.title).tag(style)
                }
            }
            Toggle(String(localized: "Show divider lines", bundle: .module), isOn: $zones.dividerLines)
                .toggleStyle(.switch)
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
        case .narrowerDisplay:
            String(
                localized:
                    "On a display narrower than the main one, macOS may drop NookBar's dividers, so items there stay in view.",
                bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .uncleanStart, .problem: "exclamationmark.triangle"
        case .iconWithoutRoom, .hiddenMayShow, .narrowerDisplay: "info.circle"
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
        }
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
                if !reading.isComplete {
                    Text(
                        "Some apps did not answer in time, so the list may miss items.", bundle: .module
                    )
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
        case .nookBar(nil): String(localized: "NookBar's item", bundle: .module)
        case .named: String(localized: "Named", bundle: .module)
        case .system: String(localized: "System item", bundle: .module)
        case .unnamed: String(localized: "Known only by its place", bundle: .module)
        }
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
