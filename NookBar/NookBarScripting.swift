import AppKit
import NookBarCore
import NookBarUI

// NookBar's AppleScript commands (AUTO-01; R2 of slice 12), named in `NookBar.sdef` by their Objective-C names. They
// live in the app target next to the composition root and only ask the command router (ADR-FURL-2026-10-22-004). Cocoa
// scripting runs a command on the main thread; each one suspends its script, asks the router, and resumes it with the
// result, or with an error number and NookBar's own words.

/// A command of `NookBar.sdef`. Not on the main actor, as `NSScriptCommand` is not; Cocoa scripting calls it on the main
/// thread, and its answer comes back there.
nonisolated class NookBarScriptCommand: NSScriptCommand {
    /// What this script asks for; nil when its arguments make no command.
    func command() -> Command? { nil }

    override func performDefaultImplementation() -> Any? {
        guard let command = command() else {
            scriptErrorNumber = -1715
            scriptErrorString = String(localized: "The command is missing a name.")
            return nil
        }
        let name = directParameter as? String
        suspendExecution()
        nonisolated(unsafe) let script = self
        Task { @MainActor in
            let result = await CommandBridge.perform(command, source: .appleScript)
            script.finish(result, name: name)
        }
        return nil
    }

    /// Resumes the script with `result`: the items' names for `list items`, nothing for the others, or the error in
    /// NookBar's words, which repeat only the name the script gave.
    @MainActor
    private func finish(_ result: CommandResult, name: String?) {
        switch result {
        case .done:
            resumeExecution(withResult: nil)
        case .items(let names):
            resumeExecution(withResult: names)
        case .failed(let failure):
            scriptErrorNumber = failure.scriptErrorNumber
            scriptErrorString = CommandBridge.message(for: failure, name: name)
            resumeExecution(withResult: nil)
        }
    }
}

@objc(NookBarToggleHiddenZoneCommand)
final class ToggleHiddenZoneCommand: NookBarScriptCommand {
    override func command() -> Command? { .toggle(.hidden) }
}

@objc(NookBarOpenQuickSearchCommand)
final class OpenQuickSearchCommand: NookBarScriptCommand {
    override func command() -> Command? { .openQuickSearch }
}

@objc(NookBarListItemsCommand)
final class ListItemsCommand: NookBarScriptCommand {
    override func command() -> Command? { .listItems }
}

@objc(NookBarClickItemCommand)
final class ClickItemCommand: NookBarScriptCommand {
    override func command() -> Command? {
        guard let name = directParameter as? String else { return nil }
        let secondary = (evaluatedArguments?["secondary"] as? Bool) ?? false
        return .clickItem(name: name, secondary: secondary)
    }
}

@objc(NookBarSwitchProfileCommand)
final class SwitchProfileCommand: NookBarScriptCommand {
    override func command() -> Command? {
        guard let name = directParameter as? String else { return nil }
        return .switchProfile(.name(name))
    }
}
