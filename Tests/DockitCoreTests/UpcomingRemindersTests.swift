import Foundation
import XCTest
@testable import DockitCore

final class UpcomingRemindersTests: XCTestCase {
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let pacific = TimeZone(identifier: "America/Los_Angeles")!

    private struct Record {
        let title: String?
        let due: DateComponents?
        let done: Bool
        init(_ title: String?, _ due: DateComponents?, done: Bool = false) {
            self.title = title
            self.due = due
            self.done = done
        }
    }

    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func due(_ day: Int = 3, _ hour: Int? = nil, _ minute: Int? = nil,
                     zone: TimeZone? = nil) -> DateComponents {
        DateComponents(timeZone: zone, year: 2026, month: 6, day: day, hour: hour, minute: minute)
    }

    private func select(_ records: [Record], at stamp: String = "2026-06-03T13:30:00Z",
                        zone: TimeZone? = nil) -> UpcomingReminders {
        UpcomingReminders.select(records, now: date(stamp), timeZone: zone ?? utc,
                                 completed: { $0.done }, due: { $0.due }, title: { $0.title })
    }

    func testTodayAlwaysPrecedesTomorrowAtMidnightEvenWhenTheListIsFull() {
        let allDay = Record("Today", due(3))
        let midnight = Array(repeating: Record("Tomorrow", due(4, 0, 0)), count: 12)
        for records in [[allDay] + midnight, midnight + [allDay]] {
            let result = select(records)
            XCTAssertEqual(result.today, 1)
            XCTAssertEqual(result.items.first?.title, "Today")
            XCTAssertEqual(result.items.count, 8)
        }
    }

    func testOnlyPendingDatedRowsCanSupplyTitles() {
        let records = [Record("Done", due(), done: true), Record("No date", nil),
                       Record("Bad date", due(31)), Record("Visible", due(4, 8))]
        var fetchedDates = 0, fetchedTitles = 0
        let result = UpcomingReminders.select(records, now: date("2026-06-03T13:30:00Z"), timeZone: utc,
            completed: { $0.done }, due: {
                fetchedDates += 1
                return $0.due
            }, title: {
                fetchedTitles += 1
                return $0.title
            })
        XCTAssertEqual(fetchedDates, 3)
        XCTAssertEqual(fetchedTitles, 1)
        XCTAssertEqual(result.total, 1)
        XCTAssertEqual(result.items.map(\.title), ["Visible"])
        XCTAssertEqual(result.today, 0)
        XCTAssertEqual(result.overdue, 0)
        XCTAssertEqual(result.nextChange, date("2026-06-04T00:00:00Z"))
    }

    func testTodayExcludesExpiredTimersAndCalendarMidnightIsNotAllDay() {
        let result = select([Record("All day", due()), Record("Noon", due(3, 12, 0)),
                             Record("Midnight", due(3, 0, 0)), Record("Next", due(3, 14, 10)),
                             Record("Tomorrow", due(4, 8, 0))])
        XCTAssertEqual(result.total, 5)
        XCTAssertEqual(result.overdue, 2)
        XCTAssertEqual(result.today, 2)
        XCTAssertEqual(result.items.map(\.title), ["Noon", "Midnight", "Next", "All day", "Tomorrow"])
        XCTAssertEqual(result.items.map(\.allDay), [false, false, false, true, false])
        XCTAssertEqual(result.items.map(\.today), [true, true, true, true, false])
        XCTAssertEqual(result.items.map(\.overdue), [true, true, false, false, false])
        XCTAssertEqual(result.nextChange, date("2026-06-03T14:10:01Z"))
    }

    func testAtAnExactDeadlineAndAfterWakeAcrossMidnight() {
        let records = [Record("At the boundary", due(3, 13, 30)), Record("Date only", due())]
        let before = select(records)
        XCTAssertEqual(before.overdue, 0)
        XCTAssertEqual(before.nextChange, date("2026-06-03T13:30:01Z"))
        let after = select(records, at: "2026-06-03T13:30:01Z")
        XCTAssertEqual(after.overdue, 1)
        XCTAssertEqual(after.today, 1)
        let tomorrow = select(records, at: "2026-06-04T00:00:00Z")
        XCTAssertEqual(tomorrow.overdue, 2)
        XCTAssertEqual(tomorrow.today, 0)
        XCTAssertTrue(tomorrow.items.allSatisfy { $0.overdue && !$0.today })
    }

    func testFloatingAndFixedTimesWhenTravelling() {
        let records = [Record("Floating", due(3, 9, 0)), Record("Absolute", due(3, 9, 0, zone: utc)),
                       Record("Date only", due(3, zone: utc))]
        let result = select(records, zone: pacific)
        XCTAssertEqual(result.overdue, 1)
        XCTAssertEqual(result.today, 2)
        XCTAssertEqual(result.items.map(\.title), ["Absolute", "Floating", "Date only"])
        XCTAssertEqual(result.items.map(\.time), ["2026-06-03T09:00:00Z", "2026-06-03T16:00:00Z",
                                                "2026-06-03T07:00:00Z"].map { Int(date($0).timeIntervalSince1970) })
        let atHome = select(records)
        XCTAssertEqual(atHome.overdue, 2)
        XCTAssertEqual(atHome.today, 1)
    }

    func testAllDayTracksCivilDayLengthsAndSkipsNonexistentTimes() {
        for (month, day, start, end, hours) in [(3, 8, "2026-03-08T08:00:00Z", "2026-03-09T07:00:00Z", 23),
                                                (11, 1, "2026-11-01T07:00:00Z", "2026-11-02T08:00:00Z", 25)] {
            let entry = Record("Civil day", DateComponents(year: 2026, month: month, day: day))
            let summary = select([entry], at: start, zone: pacific)
            XCTAssertEqual(summary.overdue, 0)
            XCTAssertEqual(summary.today, 1)
            XCTAssertEqual(summary.nextChange, date(end))
            XCTAssertEqual(summary.nextChange.timeIntervalSince(date(start)), TimeInterval(hours * 3600))
            XCTAssertEqual(select([entry], at: end, zone: pacific).overdue, 1)
        }
        let gap = DateComponents(year: 2026, month: 3, day: 8, hour: 2, minute: 30)
        XCTAssertEqual(select([Record("Nonexistent", gap)], zone: pacific).total, 0)
    }

    func testBacklogCannotCrowdOutUpcomingAndTitlesStayBounded() {
        let past = (1...12).map { (hour: Int) in Record("Past \(hour)", due(3, hour, 0)) }
        let future = (14...23).map { (hour: Int) in Record("Next \(hour)", due(3, hour, 0)) }
        var titles = 0
        let result = UpcomingReminders.select(past + future, now: date("2026-06-03T13:30:00Z"), timeZone: utc,
            completed: { $0.done }, due: { $0.due }, title: { titles += 1; return $0.title })
        XCTAssertEqual(result.total, 22)
        XCTAssertEqual(result.overdue, 12)
        XCTAssertEqual(result.today, 10)
        XCTAssertEqual(titles, 8)
        XCTAssertEqual(result.items.map(\.title), ["Past 12", "Past 11", "Past 10", "Next 14", "Next 15",
                                                "Next 16", "Next 17", "Next 18"])
        XCTAssertEqual(select(past).items.count, 8)
        XCTAssertEqual(select(future).items.count, 8)
        XCTAssertEqual(select(past + future.prefix(1)).items.last?.title, "Next 14")
    }

    func testInvalidComponentsAreNotNormalizedIntoAlerts() {
        let invalid = [DateComponents(), DateComponents(year: 2025, month: 2, day: 29), due(0), due(3, 24),
                       due(3, 12, 60), due(3, nil, 1), DateComponents(year: 2026, month: 2)]
        let result = select(invalid.map { Record("Bad input", $0) })
        XCTAssertTrue(result.items.isEmpty)
        XCTAssertEqual(result.total, 0)
        XCTAssertEqual(result.nextChange, date("2026-06-04T00:00:00Z"))
    }

    func testPayloadHasOnlyDisplayFieldsAndSafeSingleLineLabels() throws {
        let result = select([Record(nil, due()), Record("   ", due()), Record("First\n\u{202E} Second  ", due()),
                             Record(String(repeating: "字", count: 128), due())])
        XCTAssertEqual(result.items.prefix(3).map(\.title), ["未命名提醒", "未命名提醒", "First Second"])
        XCTAssertEqual(result.items.last?.title.count, 64)
        for row in result.items {
            XCTAssertEqual(Set(row.payload.keys), ["title", "time", "allDay", "today", "overdue"])
            XCTAssertTrue(JSONSerialization.isValidJSONObject(row.payload))
        }
    }
}
