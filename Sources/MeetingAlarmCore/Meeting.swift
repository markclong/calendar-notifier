import Foundation

/// A calendar event reduced to what the alarm needs.
public struct Meeting: Equatable, Sendable {
    public let id: String          // unique per occurrence
    public let title: String
    public let start: Date
    public let end: Date
    public let joinURL: URL?

    public init(id: String, title: String, start: Date, end: Date, joinURL: URL?) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.joinURL = joinURL
    }
}

public enum MyResponse: Sendable {
    case accepted, tentative, pending, declined, unknown
}

/// Raw facts about an event, used to decide whether it should alert.
public struct EventFacts: Sendable {
    public let isAllDay: Bool
    public let myResponse: MyResponse
    /// Attendees other than the current user.
    public let otherAttendeeCount: Int
    /// True when the current user created the event (or no organizer is recorded).
    public let organizerIsMe: Bool

    public init(isAllDay: Bool, myResponse: MyResponse, otherAttendeeCount: Int, organizerIsMe: Bool = true) {
        self.isAllDay = isAllDay
        self.myResponse = myResponse
        self.otherAttendeeCount = otherAttendeeCount
        self.organizerIsMe = organizerIsMe
    }
}

public enum EventFilter {
    /// Option A: timed, not declined, not a solo block.
    /// Solo = you organized it and no one else is on it. Invites from others with a hidden
    /// guest list show only you as attendee, so they still alert.
    public static func shouldAlert(_ f: EventFacts) -> Bool {
        if f.isAllDay { return false }
        if f.myResponse == .declined { return false }
        if f.otherAttendeeCount == 0 && f.organizerIsMe { return false }
        return true
    }
}
