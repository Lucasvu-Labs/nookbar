import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// What Settings › Profiles, Settings › Shortcuts and a widget say about profiles, in the user's words (R1, R4, R8, R9,
/// R11 of SPEC-FURL-2026-11-09-010).
@Suite("Profiles pane")
struct ProfilesPaneTests {
    @Test("each message of Settings › Profiles has words of its own, and the import's errors name the profile")
    func messages() {
        let messages: [ProfileMessage] = [
            .name(.empty), .name(.tooLong), .name(.invalidCharacters), .limitReached, .activeProfile,
            .refused(.noAccessibility), .fileFailed, .imported(2), .exported(3), .returnedToFirst("Everyday"),
            .focusFilterMissing,
        ]
        let texts = messages.map(\.text)
        #expect(texts.allSatisfy { !$0.isEmpty })
        #expect(Set(texts).count == texts.count)
        let errors: [ProfileImportError] = [
            .tooLarge, .unreadable, .unsupportedVersion(2), .empty, .tooMany(51), .invalidName(2), .invalidKey(2),
            .keyInTwoZones(2), .tooManyKeys(2), .invalidSymbol(2),
        ]
        let errorTexts = errors.map { ProfileMessage.importFailed($0).text }
        #expect(Set(errorTexts).count == errorTexts.count)
        #expect(ProfileMessage.importFailed(.invalidName(2)).text.contains("2"))
        #expect(ProfileMessage.importFailed(.tooMany(51)).text.contains("51"))
        #expect(ProfileMessage.returnedToFirst("Everyday").text.contains("“Everyday”"))
    }

    @Test("while no profile is in use the pane says Everyday comes next, or that 50 profiles is the most (R1, R1.g)")
    func noProfileInUseTexts() {
        let everyday = NoProfileInUse.everydayNext.text
        let limit = NoProfileInUse.limitReached.text
        #expect(everyday.contains("Everyday"))
        #expect(limit.contains("50"))
        #expect(everyday != limit)
    }

    @Test("every symbol a profile may show draws on this Mac (Q4)")
    func symbolsDraw() {
        for symbol in ProfileSymbol.allowed {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }

    @Test("Focus Mode and a profile have names in Settings › Shortcuts; a renamed profile shows its new name (R8.b)")
    func shortcutTitles() {
        #expect(ShortcutAction.focusMode.title == "Focus Mode")
        let work = UUID()
        #expect(ShortcutAction.profile(work).title(profileName: { _ in "Office" }) == "Office")
        #expect(
            ShortcutRefusal.taken(.profile(work)).text(profileName: { _ in "Office" })
                == "These keys are already Office's.")
        #expect(WidgetAction.focusMode.title == "Focus Mode")
    }
}
