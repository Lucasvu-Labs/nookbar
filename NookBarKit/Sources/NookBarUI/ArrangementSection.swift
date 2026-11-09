import NookBarCore
import SwiftUI

extension LayoutController {
    /// What Settings › Menu Bar's arrangement says, in the order it says it (R4, R9).
    public enum Notice: Equatable, Sendable {
        /// NookBar may not drag: Accessibility is missing (PERM-04).
        case needsAccessibility
        /// Accessibility is allowed, but macOS does not let NookBar post events (PERM-04).
        case cannotPost
        /// A Debug or measure copy that records its drags instead of posting them (R7).
        case recordsDrags
        case running(ArrangeJob.Kind, moved: Int, of: Int)
        /// The layout is unsettled: Restore and Keep This Layout (HIDE-22).
        case unsettled
        /// The last run was refused or failed.
        case result(LastArrangement)
    }

    /// The notices that apply now.
    public var notices: [Notice] {
        var notices: [Notice] = []
        if !canDrag {
            notices.append(recordsDrags ? .recordsDrags : accessibilityAllowed ? .cannotPost : .needsAccessibility)
        }
        if case .running(let kind, let moved, let total) = activity {
            notices.append(.running(kind, moved: moved, of: total))
        }
        if isUnsettled {
            notices.append(.unsettled)
        }
        if let lastArrangement, activity == .idle {
            switch lastArrangement.result {
            case .done: break
            case .refused(.noAccessibility) where !canDrag: break
            case .refused, .failed: notices.append(.result(lastArrangement))
            }
        }
        return notices
    }
}

extension LayoutController.Notice {
    /// The notice in the user's words.
    var text: String {
        switch self {
        case .needsAccessibility:
            String(
                localized:
                    "NookBar needs Accessibility to move items. Allow it, then arrange the items here.",
                bundle: .module)
        case .recordsDrags:
            String(
                localized: "This copy of NookBar records its drags instead of posting them, so it moves no item.",
                bundle: .module)
        case .cannotPost:
            String(
                localized:
                    "macOS does not let NookBar post the events that move items, though Accessibility is allowed. Turn NookBar off and on again in System Settings › Privacy & Security › Accessibility.",
                bundle: .module)
        case .running(_, _, let total) where total == 0:
            String(localized: "Getting ready to move items…", bundle: .module)
        case .running(_, let moved, let total):
            String(localized: "Moving \(moved + 1) of \(total)…", bundle: .module)
        case .unsettled:
            String(
                localized:
                    "The menu bar is not as NookBar saved it, so NookBar saves no layout for now. Restore moves the items back; Keep This Layout saves the menu bar as it is.",
                bundle: .module)
        case .result(let last):
            last.result.explanation
        }
    }

    var symbol: String {
        switch self {
        case .needsAccessibility, .cannotPost, .unsettled: "exclamationmark.triangle"
        case .running: "arrow.left.arrow.right"
        case .recordsDrags: "info.circle"
        case .result: "info.circle"
        }
    }
}

extension ArrangeResult {
    /// Why a run stopped, in the user's words; empty for a run that reached its arrangement.
    var explanation: String {
        switch self {
        case .done: ""
        case .refused(let reason), .failed(let reason, _): reason.explanation
        }
    }
}

extension ArrangeReason {
    /// The reason in the user's words.
    var explanation: String {
        switch self {
        case .noAccessibility:
            String(localized: "NookBar could not move items: Accessibility is not allowed.", bundle: .module)
        case .temporaryItems:
            String(
                localized: "NookBar could not move items: some items are known only by their place.", bundle: .module)
        case .controlsMissing, .controlsOutOfOrder, .zonesProblem:
            String(
                localized: "NookBar could not move items: its own items are missing or out of order.",
                bundle: .module)
        case .incompleteReading:
            String(localized: "NookBar could not move items: some apps did not answer in time.", bundle: .module)
        case .menuBarMoving:
            String(localized: "NookBar could not move items: the menu bar kept moving.", bundle: .module)
        case .noLayout:
            String(localized: "There is no saved layout to restore.", bundle: .module)
        case .blocked(.zoom):
            String(localized: "NookBar did not move items: Zoom is on.", bundle: .module)
        case .blocked(.menuBarHidden):
            String(
                localized:
                    "NookBar did not move items: the menu bar is hidden, as under a full-screen video or in Mission Control.",
                bundle: .module)
        case .blocked(.missionControl):
            String(localized: "NookBar did not move items: Mission Control is open.", bundle: .module)
        case .blocked(.spotlight):
            String(localized: "NookBar did not move items: Spotlight is open.", bundle: .module)
        case .blocked(.spaceChanging):
            String(localized: "NookBar did not move items: the Space was changing.", bundle: .module)
        case .blocked(.menuOpen):
            String(localized: "NookBar did not move items: a menu stayed open.", bundle: .module)
        case .blocked(.mouseInUse):
            String(localized: "NookBar did not move items: the mouse was in use.", bundle: .module)
        case .notFound:
            String(
                localized: "NookBar stopped: an item it was moving is no longer where it was in the menu bar.",
                bundle: .module)
        case .notReached:
            String(
                localized: "NookBar could not reach the arrangement: macOS did not take some of its drags.",
                bundle: .module)
        case .interrupted:
            String(
                localized: "NookBar stopped moving items: a Space change, an error or quitting interrupted a drag.",
                bundle: .module)
        }
    }
}

extension Zone {
    /// The zone's name in Settings.
    var title: String {
        switch self {
        case .visible: String(localized: "Visible", bundle: .module)
        case .hidden: String(localized: "Hidden", bundle: .module)
        case .alwaysHidden: String(localized: "Always Hidden", bundle: .module)
        }
    }
}

/// Settings › Menu Bar's arrangement (HIDE-01, HIDE-07, HIDE-22, R9): the items of the last full reading by zone, each
/// with its zone and, in Visible, Move Left and Move Right; the zone for new items; and what NookBar has to say about
/// its arranging, with Restore and Keep This Layout while the layout is unsettled.
struct ArrangementSection: View {
    @Bindable var layout: LayoutController
    @Bindable var permissions: PermissionsModel

    private var busy: Bool {
        if case .running = layout.activity { true } else { false }
    }

    var body: some View {
        Section(String(localized: "Arrangement", bundle: .module)) {
            ForEach(Array(layout.notices.enumerated()), id: \.offset) { _, notice in
                VStack(alignment: .leading, spacing: 8) {
                    Label(notice.text, systemImage: notice.symbol)
                        .fixedSize(horizontal: false, vertical: true)
                    if notice == .unsettled {
                        HStack {
                            Spacer()
                            Button(String(localized: "Keep This Layout", bundle: .module)) { layout.keepThisLayout() }
                                .disabled(busy)
                            Button(String(localized: "Restore", bundle: .module)) { layout.restore() }
                                .disabled(busy || !layout.canDrag)
                        }
                    }
                    if notice == .needsAccessibility || notice == .cannotPost {
                        PermissionRow(model: permissions, permission: .accessibility)
                    }
                }
            }
            Picker(String(localized: "New items go to", bundle: .module), selection: $layout.newItemZone) {
                ForEach(Zone.allCases, id: \.self) { zone in
                    Text(zone.title).tag(zone)
                }
            }
            Text(
                "Choose a zone for an item, and NookBar moves it with ⌘-drags, showing every zone while it does.",
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(Zone.allCases, id: \.self) { zone in
            Section(zone.title) {
                let rows = layout.rows(in: zone)
                if rows.isEmpty {
                    Text("No items", bundle: .module)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    ArrangementRowView(
                        layout: layout, row: row, zone: zone, first: index == 0, last: index == rows.count - 1,
                        enabled: layout.canDrag && !busy)
                }
            }
        }
    }
}

/// One item of the arrangement: its app, its own name when its app lists several, its zone, and in Visible Move Left
/// and Move Right.
struct ArrangementRowView: View {
    let layout: LayoutController
    let row: ArrangementRow
    let zone: Zone
    let first: Bool
    let last: Bool
    let enabled: Bool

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
            if zone == .visible {
                Button {
                    layout.moveLeft(row.key)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .help(String(localized: "Move Left", bundle: .module))
                .accessibilityLabel(String(localized: "Move Left", bundle: .module))
                .disabled(!enabled || first)
                Button {
                    layout.moveRight(row.key)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .help(String(localized: "Move Right", bundle: .module))
                .accessibilityLabel(String(localized: "Move Right", bundle: .module))
                .disabled(!enabled || last)
            }
            Picker(
                String(localized: "Zone", bundle: .module),
                selection: Binding(get: { zone }, set: { layout.move(row.key, to: $0) })
            ) {
                ForEach(Zone.allCases, id: \.self) { zone in
                    Text(zone.title).tag(zone)
                }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(!enabled)
        }
    }
}
