import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The secondary bar's log lines (DIAG-03, INV4): numbers and case names only, never a key, a name or a bundle.
@Suite("Secondary bar log")
struct SecondaryBarEventLogTests {
    @Test("each event's line says what happened in numbers and case names")
    func lines() {
        let group = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
        #expect(
            BarEvent.opened(.zones([.hidden]), members: 3, pictures: 1).logLine
                == "Opened the secondary bar for the hidden zone: 3 members, 1 with a picture")
        #expect(
            BarEvent.opened(.group(group), members: 2, pictures: 0).logLine
                == "Opened the secondary bar for a group: 2 members, 0 with a picture")
        #expect(
            BarEvent.opened(.zones([.hidden]), members: 3, pictures: 0, display: DisplayPosition(index: 2, count: 2))
                .logLine
                == "Opened the secondary bar for the hidden zone on display 2 of 2: 3 members, 0 with a picture")
        #expect(BarEvent.closed(.outsideClick).logLine == "Closed the secondary bar: click-outside")
        #expect(
            BarEvent.openedForRoom.logLine
                == "A click on NookBar's icon opened the secondary bar: the items it would show do not fit")
        #expect(
            BarEvent.clicked(.clicked(.menuClosed), readings: 2).logLine
                == "Delegated click: clicked menu-closed after 2 readings")
        #expect(
            BarEvent.clicked(.refused(.blocked(.zoom)), readings: 0).logLine
                == "Delegated click: refused blocked-zoom after 0 readings")
        #expect(BarEvent.pictures(4).logLine == "Took 4 pictures of items")
        #expect(
            BarEvent.madeOwnItems(spacers: 1, groups: 2, widgets: 0).logLine
                == "Made NookBar's own items: 1 spacers, 2 groups, 0 widgets")
        #expect(BarEvent.removedOwnItems(3).logLine == "Removed NookBar's 3 own items")
        #expect(
            BarEvent.memberRefused(.noAccessibility).logLine == "Did not add an item to a group: no-accessibility")
    }

    @Test("no line names a key, a group or a bundle", .tags(.negative))
    func noNames() {
        let group = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
        let lines = [
            BarEvent.opened(.group(group), members: 1, pictures: 1).logLine,
            BarEvent.clicked(.failed(.noRoom), readings: 3).logLine,
        ]
        for line in lines {
            #expect(!line.contains("com."))
            #expect(!line.contains(group.uuidString))
        }
    }
}
