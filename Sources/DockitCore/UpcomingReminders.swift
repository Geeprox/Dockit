import Foundation

/// Local projection of dated, unfinished reminders. The source can be an EventKit
/// array, but no source objects or stable reminder identifiers escape this pass.
public struct UpcomingReminders: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        public let title: String
        public let time: Int
        public let allDay: Bool
        public let today: Bool
        public let overdue: Bool

        public var payload: [String: Any] {
            ["title": title, "time": time, "allDay": allDay, "today": today, "overdue": overdue]
        }
    }

    public static let limit = 8
    public let total: Int
    public let overdue: Int
    /// Today's unfinished items that haven't passed their deadline.
    public let today: Int
    public let items: [Item]
    public let updated: Date
    public let nextChange: Date

    private struct Due {
        let date: Date
        let deadline: Date
        let allDay: Bool
    }

    private struct Candidate {
        let index: Int
        let due: Due
        let today: Bool
        let overdue: Bool
    }

    /// Read dates first. Asking for titles only after selection keeps the other
    /// reminders' titles out of the bridge, including those without a due date.
    public static func select<Element>(
        _ records: [Element], now: Date = Date(), timeZone: TimeZone = .current,
        completed: (Element) -> Bool, due: (Element) -> DateComponents?, title: (Element) -> String?
    ) -> UpcomingReminders {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        let day = local.dateInterval(of: .day, for: now)
        var nextChange = day?.end ?? now.addingTimeInterval(60)
        var total = 0, overdue = 0, today = 0
        var past: [Candidate] = [], pending: [Candidate] = []
        for (index, record) in records.enumerated() {
            guard !completed(record), let parts = due(record),
                  let date = resolve(parts, local: local) else { continue }
            let isToday = local.isDate(date.date, inSameDayAs: now)
            let late = date.allDay ? date.deadline <= now : date.deadline < now
            let value = Candidate(index: index, due: date, today: isToday, overdue: late)
            total += 1
            if late {
                overdue += 1
                keep(value, in: &past)
            } else {
                if isToday { today += 1 }
                if !date.allDay { nextChange = min(nextChange, date.deadline.addingTimeInterval(1)) }
                keep(value, in: &pending)
            }
        }

        // Reserve up to five places for upcoming items even with a large backlog.
        let pastCount = min(past.count, max(3, limit - pending.count))
        let chosen = past.prefix(pastCount) + pending.prefix(limit - pastCount)
        let rows = chosen.map { candidate in
            Item(title: label(title(records[candidate.index])), time: Int(candidate.due.date.timeIntervalSince1970),
                 allDay: candidate.due.allDay, today: candidate.today, overdue: candidate.overdue)
        }
        return .init(total: total, overdue: overdue, today: today, items: rows,
                     updated: now, nextChange: nextChange)
    }

    /// Bound temporary storage independently of the size of the reminder store.
    private static func keep(_ value: Candidate, in rows: inout [Candidate]) {
        let insertion = rows.firstIndex {
            // Today (all day) ends at the same instant as tomorrow at 00:00.
            // Prefer the earlier civil date among upcoming tasks regardless of EventKit order.
            if value.due.deadline == $0.due.deadline {
                return value.overdue ? value.due.date > $0.due.date : value.due.date < $0.due.date
            }
            return value.overdue ? value.due.deadline > $0.due.deadline : value.due.deadline < $0.due.deadline
        } ?? rows.count
        guard insertion < limit else { return }
        rows.insert(value, at: insertion)
        if rows.count > limit { rows.removeLast() }
    }

    // EventKit due dates are Gregorian. Date-only items keep their civil date
    // when travelling. A timed item with no zone floats in the local zone.
    private static func resolve(_ parts: DateComponents, local: Calendar) -> Due? {
        guard let year = parts.year, (1...9999).contains(year), let month = parts.month,
              (1...12).contains(month), let day = parts.day, (1...31).contains(day),
              parts.era == nil || parts.era == 1 else { return nil }
        let allDay = parts.hour == nil && parts.minute == nil && parts.second == nil
        guard allDay || parts.hour != nil else { return nil }
        let hour = parts.hour ?? 12, minute = parts.minute ?? 0, second = parts.second ?? 0
        guard (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else { return nil }
        var origin = local
        if !allDay, let zone = parts.timeZone { origin.timeZone = zone }
        let wanted = DateComponents(year: year, month: month, day: day,
                                    hour: hour, minute: minute, second: second)
        guard let instant = origin.date(from: wanted) else { return nil }
        // Calendar.date(from:) normalizes invalid dates and nonexistent DST times.
        // Do not silently move deadlines to a different hour or calendar day.
        let check = origin.dateComponents([.year, .month, .day, .hour, .minute, .second], from: instant)
        guard check.year == year, check.month == month, check.day == day,
              check.hour == hour, check.minute == minute, check.second == second else { return nil }
        if allDay {
            guard let civilDay = local.dateInterval(of: .day, for: instant) else { return nil }
            return Due(date: civilDay.start, deadline: civilDay.end, allDay: true)
        }
        return Due(date: instant, deadline: instant, allDay: false)
    }

    private static func label(_ raw: String?) -> String {
        let controls = CharacterSet.controlCharacters.union(.newlines)
        let visible = (raw ?? "").unicodeScalars.prefix(512).map { controls.contains($0) ? " " : String($0) }.joined()
        let text = visible.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return "未命名提醒" }
        return text.count <= 64 ? text : String(text.prefix(63)) + "…"
    }
}
