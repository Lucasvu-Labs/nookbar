import Foundation
import NookBarCore
import Testing

@Suite("SettingsSection and SettingsWorkspace")
struct SettingsSectionTests {
    @Test(
        "R2, U2: SettingsWorkspace partitions all 11 SettingsSections deterministically and preserves legacy rawValues")
    func workspacePartitionAndRawValues() {
        #expect(SettingsWorkspace.allCases == [.studio, .look, .automation, .system])
        #expect(SettingsWorkspace.studio.sections == [.menuBar, .secondaryBar, .widgets])
        #expect(SettingsWorkspace.look.sections == [.appearance, .profiles])
        #expect(SettingsWorkspace.automation.sections == [.rules, .shortcuts])
        #expect(SettingsWorkspace.system.sections == [.general, .permissions, .advanced, .about])

        let flattened = SettingsWorkspace.allCases.flatMap(\.sections)
        #expect(flattened.count == SettingsSection.allCases.count)
        #expect(Set(flattened) == Set(SettingsSection.allCases))

        for workspace in SettingsWorkspace.allCases {
            for section in workspace.sections {
                #expect(section.workspace == workspace)
            }
        }

        #expect(
            SettingsSection.allCases.map(\.rawValue) == [
                "general", "menu-bar", "secondary-bar", "rules", "profiles",
                "appearance", "shortcuts", "widgets", "advanced", "permissions", "about",
            ])
    }
}
