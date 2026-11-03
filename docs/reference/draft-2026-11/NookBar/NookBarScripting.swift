import AppKit
import NookBarCore
import NookBarUI

// AppleScript commands from Furl.sdef (AUTO-01). AppleScript calls them on the main thread.

@objc(FurlToggleHiddenCommand)
nonisolated final class ToggleHiddenCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { FurlRuntime.model.toggleHiddenFromUser() }
        return nil
    }
}

@objc(FurlQuickSearchCommand)
nonisolated final class QuickSearchCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { FurlRuntime.model.openQuickSearch() }
        return nil
    }
}

@objc(FurlListItemsCommand)
nonisolated final class ListItemsCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { FurlRuntime.model.items.map(\.title) }
    }
}

@objc(FurlClickItemCommand)
nonisolated final class ClickItemCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let name = directParameter as? String ?? ""
        let secondary = (evaluatedArguments?["secondary"] as? Bool) ?? false
        let found = MainActor.assumeIsolated { () -> Bool in
            guard let item = FurlRuntime.model.item(named: name) else { return false }
            Task { await FurlRuntime.model.click(item, rightButton: secondary) }
            return true
        }
        if !found {
            scriptErrorNumber = errAENoSuchObject
            scriptErrorString = String(localized: "Furl found no menu bar item named \(name).")
        }
        return nil
    }
}

@objc(FurlSwitchProfileCommand)
nonisolated final class SwitchProfileCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let name = directParameter as? String ?? ""
        let found = MainActor.assumeIsolated { () -> Bool in
            guard let profile = FurlRuntime.model.profile(named: name) else { return false }
            Task { await FurlRuntime.model.switchProfile(id: profile.id) }
            return true
        }
        if !found {
            scriptErrorNumber = errAENoSuchObject
            scriptErrorString = String(localized: "Furl has no profile named \(name).")
        }
        return nil
    }
}
