import NookBarCore
import Testing

@testable import NookBarUI

/// The path Settings shows after Open System Settings names the pane as System Settings does on the running macOS
/// (PERM-09). macOS 27 renamed the Accessibility pane of Privacy & Security; T11 of the slice 2 spec saw it on 27.2.
@Suite("System Settings paths")
struct PermissionPathTests {
    @Test("the Accessibility pane is Device Control and Data Access from macOS 27, Accessibility before")
    func accessibility() {
        #expect(
            Permission.accessibility.systemSettingsPath(macOS: 26)
                == "System Settings › Privacy & Security › Accessibility")
        #expect(
            Permission.accessibility.systemSettingsPath(macOS: 27)
                == "System Settings › Privacy & Security › Device Control and Data Access")
    }

    @Test("a revoked permission's note says it is no longer allowed for this copy of NookBar, and what to do")
    func turnedOffNotes() {
        #expect(
            Permission.screenRecording.turnedOffNote
                == "Screen Recording is no longer allowed for this copy of NookBar. NookBar can't show pictures of menu bar items until it is allowed again; if System Settings shows NookBar on, turn it off and on again."
        )
        #expect(
            Permission.accessibility.turnedOffNote
                == "Accessibility is no longer allowed for this copy of NookBar. NookBar can't read, move or click menu bar items until it is allowed again; if System Settings shows NookBar on, turn it off and on again."
        )
    }

    @Test("the Screen Recording pane keeps its name on macOS 26 and 27")
    func screenRecording() {
        for major in [26, 27] {
            #expect(
                Permission.screenRecording.systemSettingsPath(macOS: major)
                    == "System Settings › Privacy & Security › Screen & System Audio Recording")
        }
    }
}
