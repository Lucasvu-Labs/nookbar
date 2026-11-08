import NookBarCore
import SwiftUI

/// Settings › Menu Bar (R8): what NookBar read from the menu bar, read-only. Nothing here moves an item; later slices
/// arrange the zones here.
struct MenuBarPane: View {
    @Bindable var model: MenuBarModel
    @Bindable var permissions: PermissionsModel

    var body: some View {
        Form {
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
            Text("NookBar does not save layouts yet.", bundle: .module)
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
