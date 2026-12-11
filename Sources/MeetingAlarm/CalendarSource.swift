import EventKit
import MeetingAlarmCore

/// Reads events from macOS Calendar (which syncs the Google account) and filters them.
@MainActor
final class CalendarSource {
    let store = EKEventStore()

    var isAuthorized: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    func requestAccess() async -> Bool {
        do { return try await store.requestFullAccessToEvents() } catch {
            Log.write("calendar access error: \(error)")
            return false
        }
    }

    /// Ask CalDAV accounts to sync now if they are due.
    func refreshSources() { store.refreshSourcesIfNecessary() }

    func events(from: Date, to: Date) -> [EKEvent] {
        guard isAuthorized else { return [] }
        let pred = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        return store.events(matching: pred)
    }

    func meetings(from: Date, to: Date) -> [Meeting] {
        events(from: from, to: to)
            .filter { $0.status != .canceled && EventFilter.shouldAlert(Self.facts(for: $0)) }
            .map(Self.meeting(from:))
    }

    /// Calendars that come from a Google account in Internet Accounts.
    func googleCalendars() -> [EKCalendar] {
        guard isAuthorized else { return [] }
        return store.calendars(for: .event).filter {
            $0.source.sourceType == .calDAV && $0.source.title.localizedCaseInsensitiveContains("google")
        }
    }

    /// Most recent Google-side change across Google calendar events from 30 days back to 60 ahead.
    func newestGoogleChange(now: Date) -> Date? {
        let cals = googleCalendars()
        guard !cals.isEmpty else { return nil }
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-30 * 86400),
                                            end: now.addingTimeInterval(60 * 86400), calendars: cals)
        return store.events(matching: pred).compactMap(\.lastModifiedDate).max()
    }

    static func facts(for e: EKEvent) -> EventFacts {
        let attendees = e.attendees ?? []
        let me = attendees.first { $0.isCurrentUser }
        let others = attendees.filter {
            !$0.isCurrentUser && $0.participantType != .room && $0.participantType != .resource
        }
        return EventFacts(isAllDay: e.isAllDay,
                          myResponse: response(me?.participantStatus),
                          otherAttendeeCount: others.count,
                          organizerIsMe: e.organizer == nil || e.organizer!.isCurrentUser)
    }

    static func meeting(from e: EKEvent) -> Meeting {
        let base = e.eventIdentifier ?? e.calendarItemIdentifier
        return Meeting(
            id: "\(base)|\(Int(e.startDate.timeIntervalSince1970))",
            title: e.title?.isEmpty == false ? e.title! : "(No title)",
            start: e.startDate,
            end: e.endDate,
            joinURL: MeetingLink.find(in: [e.url?.absoluteString, e.location, e.notes]))
    }

    private static func response(_ s: EKParticipantStatus?) -> MyResponse {
        switch s {
        case .accepted: return .accepted
        case .tentative: return .tentative
        case .pending: return .pending
        case .declined: return .declined
        default: return .unknown
        }
    }
}
