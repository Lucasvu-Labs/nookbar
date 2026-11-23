import Foundation
import NookBarCore
import Testing

@Suite("Time windows")
struct TimeWindowTests {
    /// A Gregorian calendar in Hanoi's time zone, which has no summer time.
    static let hanoi: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = unwrapped(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        return calendar
    }()

    /// 2026-11-09 is a Monday.
    static func date(_ day: Int, _ hour: Int, _ minute: Int = 0, calendar: Calendar = hanoi) -> Date {
        unwrapped(calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute)))
    }

    let weekdays = TimeWindow(startMinute: 9 * 60, endMinute: 17 * 60, weekdays: [2, 3, 4, 5, 6])

    @Test("09:00 to 17:00 on weekdays holds from 09:00 on Monday, starting that day")
    func weekdayWindow() throws {
        let occurrence = try #require(weekdays.occurrence(holding: Self.date(9, 9), calendar: Self.hanoi))
        #expect(occurrence.start == Self.date(9, 9))
        #expect(occurrence.end == Self.date(9, 17))
        #expect(occurrence.day == DateComponents(year: 2026, month: 11, day: 9))
        #expect(weekdays.occurrence(holding: Self.date(9, 8, 59), calendar: Self.hanoi) == nil)
        #expect(weekdays.occurrence(holding: Self.date(9, 17), calendar: Self.hanoi) == nil)
    }

    @Test("a window from 22:00 to 02:00 on Friday still holds at 01:00 on Saturday")
    func pastMidnight() throws {
        let friday = TimeWindow(startMinute: 22 * 60, endMinute: 2 * 60, weekdays: [6])
        let occurrence = try #require(friday.occurrence(holding: Self.date(14, 1), calendar: Self.hanoi))
        #expect(occurrence.day == DateComponents(year: 2026, month: 11, day: 13))
        #expect(occurrence.end == Self.date(14, 2))
        // Saturday's own window would start at 22:00, but Saturday is not one of its days.
        #expect(friday.occurrence(holding: Self.date(14, 23), calendar: Self.hanoi) == nil)
    }

    @Test("a Monday-only window holds nothing on Tuesday", .tags(.negative))
    func otherWeekday() {
        let monday = TimeWindow(startMinute: 9 * 60, endMinute: 17 * 60, weekdays: [2])
        #expect(monday.occurrence(holding: Self.date(10, 10), calendar: Self.hanoi) == nil)
    }

    @Test("the next start skips the days the window does not hold", .tags(.negative))
    func nextStart() {
        // Friday 18:00: the next weekday start is Monday 09:00.
        #expect(weekdays.nextStart(after: Self.date(13, 18), calendar: Self.hanoi) == Self.date(16, 9))
        #expect(weekdays.nextStart(after: Self.date(9, 8), calendar: Self.hanoi) == Self.date(9, 9))
        #expect(
            TimeWindow(startMinute: 60, endMinute: 60).nextStart(after: Self.date(9, 0), calendar: Self.hanoi) == nil)
    }

    @Test("an empty weekday set means every day; a start equal to its end holds never", .tags(.negative))
    func everyDayAndEmpty() {
        let daily = TimeWindow(startMinute: 0, endMinute: 30)
        #expect(daily.occurrence(holding: Self.date(15, 0, 10), calendar: Self.hanoi) != nil)
        let empty = TimeWindow(startMinute: 600, endMinute: 600)
        #expect(empty.isEmpty)
        #expect(empty.occurrence(holding: Self.date(9, 10), calendar: Self.hanoi) == nil)
    }

    @Test("the day of an occurrence stays the same when the time zone changes", .tags(.negative))
    func timeZoneChange() throws {
        var bangkok = Self.hanoi
        bangkok.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let instant = Self.date(9, 9, 30)
        let before = try #require(weekdays.occurrence(holding: instant, calendar: Self.hanoi))
        // 09:30 in Hanoi is 11:30 in Tokyo: the same Monday's window, by the calendar day it starts on.
        let after = try #require(weekdays.occurrence(holding: instant, calendar: bangkok))
        #expect(before.day == after.day)
    }
}
