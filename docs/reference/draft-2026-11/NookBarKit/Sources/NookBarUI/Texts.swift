import Foundation
import NookBarCore

/// Interface text that more than one screen needs. English here, Vietnamese in the String Catalog.
enum Texts {
    static func name(of zone: MenuBarZone) -> String {
        switch zone {
        case .visible: String(localized: "Visible", bundle: .module)
        case .hidden: String(localized: "Hidden", bundle: .module)
        case .alwaysHidden: String(localized: "Always Hidden", bundle: .module)
        }
    }

    static var needsAccessibility: String {
        String(
            localized:
                "Furl needs Accessibility access to move and click other apps' items. Allow it in Settings > Permissions.",
            bundle: .module)
    }

    static var cannotTellItemsApart: String {
        String(
            localized: "Furl cannot tell items apart yet: since macOS 26 it needs Accessibility access to name them.",
            bundle: .module)
    }

    static var stillArranging: String {
        String(localized: "Furl is still moving items. Try again when it has finished.", bundle: .module)
    }

    static var layoutNotReached: String {
        String(
            localized:
                "Some items are not where the active profile has them after Furl moved them, so Furl will not save the layout until they are back. Restore the profile to put them back.",
            bundle: .module)
    }

    static var commandNotApproved: String {
        String(localized: "Did not run the command: it was not approved in Furl's Settings", bundle: .module)
    }

    static var commandCannotBeApproved: String {
        String(
            localized:
                "This command contains invisible or control characters, or is too long to read in full, so Furl will not approve it.",
            bundle: .module)
    }

    static var cannotApproveCommand: String {
        String(
            localized:
                "Furl could not read or save its approval key in the keychain, so the command will not run. Try again, and allow Furl if macOS asks.",
            bundle: .module)
    }

    static func message(for error: any Error) -> String {
        switch error {
        case MoveError.noAccessibility: needsAccessibility
        case MoveError.blocked(let reason):
            String(localized: "Furl did not move items: \(reason). Try again in a moment.", bundle: .module)
        case MoveError.itemNotFound: String(localized: "The item is no longer in the menu bar.", bundle: .module)
        case MoveError.notMoved: String(localized: "The item did not move. Try again.", bundle: .module)
        case let error as ProfileError: message(for: error)
        default: error.localizedDescription
        }
    }

    static func message(for error: ProfileError) -> String {
        switch error {
        case .empty: String(localized: "The file holds no profiles.", bundle: .module)
        case .tooLarge:
            String(localized: "The file is too large, or there would be more than 50 profiles.", bundle: .module)
        case .invalidName:
            String(localized: "A profile in the file has no name or one longer than 64 characters.", bundle: .module)
        case .unreadable: String(localized: "This is not a file of Furl profiles.", bundle: .module)
        }
    }

    static func name(of permission: Permission) -> String {
        switch permission {
        case .accessibility: String(localized: "Accessibility", bundle: .module)
        case .screenRecording: String(localized: "Screen Recording", bundle: .module)
        case .location: String(localized: "Location Services", bundle: .module)
        case .bluetooth: String(localized: "Bluetooth", bundle: .module)
        }
    }

    static func purpose(of permission: Permission) -> String {
        switch permission {
        case .accessibility:
            String(
                localized: "Names items, moves them into their zones and clicks hidden items for you.", bundle: .module)
        case .screenRecording:
            String(
                localized:
                    "Shows pictures of hidden items and notices when an item's icon changes. Furl never records your screen.",
                bundle: .module)
        case .location:
            String(
                localized:
                    "macOS shares the Wi-Fi network's name only with apps allowed to use Location Services. Needed for Wi-Fi rules only.",
                bundle: .module)
        case .bluetooth:
            String(
                localized: "Tells Furl when a Bluetooth device connects. Needed for Bluetooth rules only.",
                bundle: .module)
        }
    }

    static func name(of action: HotKeyAction, items: [MenuBarItem], profiles: [Profile] = []) -> String {
        switch action {
        case .toggleHidden: String(localized: "Show or hide hidden items", bundle: .module)
        case .toggleAlwaysHidden: String(localized: "Show or hide always-hidden items", bundle: .module)
        case .secondaryBar: String(localized: "Open the secondary bar", bundle: .module)
        case .quickSearch: String(localized: "Quick Search", bundle: .module)
        case .toggleFurlIcon: String(localized: "Show or hide the Furl icon", bundle: .module)
        case .focusMode: String(localized: "Focus Mode", bundle: .module)
        case .clickItem(let id):
            String(localized: "Click \(items.first { $0.id == id }?.title ?? id)", bundle: .module)
        case .switchProfile(let id):
            profiles.first { $0.id == id }?.name ?? id.uuidString
        }
    }

    static func describe(_ condition: RuleCondition, items: [MenuBarItem]) -> String {
        switch condition {
        case .appLaunched(let id): String(localized: "\(id) opens", bundle: .module)
        case .appQuit(let id): String(localized: "\(id) quits", bundle: .module)
        case .appActivated(let id): String(localized: "\(id) comes to the front", bundle: .module)
        case .batteryBelow(let percent): String(localized: "Battery drops below \(percent)%", bundle: .module)
        case .powerAdapter(let connected):
            connected
                ? String(localized: "The power adapter is connected", bundle: .module)
                : String(localized: "The power adapter is disconnected", bundle: .module)
        case .wifiNetwork(let ssid): String(localized: "Joins the Wi-Fi network \(ssid)", bundle: .module)
        case .bluetoothConnected(let part):
            part.isEmpty
                ? String(localized: "A Bluetooth device connects", bundle: .module)
                : String(localized: "A Bluetooth device named like \(part) connects", bundle: .module)
        case .timeWindow(let window):
            String(localized: "Between \(clock(window.start)) and \(clock(window.end))", bundle: .module)
        case .script(let check): String(localized: "The script succeeds: \(check.command)", bundle: .module)
        case .iconChanged(let id):
            String(localized: "The icon of \(items.first { $0.id == id }?.title ?? id) changes", bundle: .module)
        }
    }

    static func describe(_ action: RuleAction, items: [MenuBarItem], profiles: [Profile]) -> String {
        switch action {
        case .revealItem(let id, let seconds):
            String(
                localized: "Show \(items.first { $0.id == id }?.title ?? id) for \(Int(seconds)) s", bundle: .module)
        case .showZone(let zone, let seconds):
            String(localized: "Open \(name(of: zone)) for \(Int(seconds)) s", bundle: .module)
        case .switchProfile(let id):
            String(localized: "Switch to \(profiles.first { $0.id == id }?.name ?? "?")", bundle: .module)
        }
    }

    /// "08:30" from minutes after midnight.
    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}
