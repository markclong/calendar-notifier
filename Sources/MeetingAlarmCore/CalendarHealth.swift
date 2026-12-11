import Foundation

public enum CalendarHealth: Equatable, Sendable {
    case ok
    case noAccess
    /// No Google calendar visible: account removed or its Calendars toggle turned off.
    case accountMissing
    /// Google calendar present, but no event change seen for too long. Likely a sync or login problem.
    case stale(lastChange: Date?)
}

public enum HealthCheck {
    /// - Parameters:
    ///   - newestChange: most recent `lastModifiedDate` across Google calendar events.
    ///   - maxWeekdayHours: allowed silence, counting only Monday to Friday.
    public static func evaluate(authorized: Bool,
                                googleCalendarCount: Int,
                                newestChange: Date?,
                                now: Date,
                                maxWeekdayHours: Double = 48,
                                calendar: Calendar = .current) -> CalendarHealth {
        guard authorized else { return .noAccess }
        guard googleCalendarCount > 0 else { return .accountMissing }
        guard let last = newestChange else { return .stale(lastChange: nil) }
        let silent = weekdayHours(from: last, to: now, calendar: calendar)
        return silent > maxWeekdayHours ? .stale(lastChange: last) : .ok
    }

    /// Hours between two dates that fall on weekdays.
    public static func weekdayHours(from: Date, to: Date, calendar: Calendar = .current) -> Double {
        guard to > from else { return 0 }
        var total: TimeInterval = 0
        var cursor = from
        while cursor < to {
            let dayStart = calendar.startOfDay(for: cursor)
            let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
            let segmentEnd = min(nextDay, to)
            if !calendar.isDateInWeekend(cursor) { total += segmentEnd.timeIntervalSince(cursor) }
            cursor = segmentEnd
        }
        return total / 3600
    }
}
