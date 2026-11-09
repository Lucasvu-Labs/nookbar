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
