import Foundation
import Testing
@testable import MeetingAlarmCore

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func m(_ id: String, startsIn s: TimeInterval, title: String? = nil) -> Meeting {
    Meeting(id: id, title: title ?? id, start: t0.addingTimeInterval(s),
            end: t0.addingTimeInterval(s + 1800), joinURL: nil)
}
func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

// MARK: Filter

@Test func filterOptionA() {
    #expect(EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .accepted, otherAttendeeCount: 2)))
    #expect(EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .pending, otherAttendeeCount: 1)))
    #expect(EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .tentative, otherAttendeeCount: 1)))
    #expect(EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .unknown, otherAttendeeCount: 1)))
    #expect(!EventFilter.shouldAlert(.init(isAllDay: true, myResponse: .accepted, otherAttendeeCount: 3)))
    #expect(!EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .declined, otherAttendeeCount: 3)))
    #expect(!EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .accepted, otherAttendeeCount: 0)))
}

@Test func inviteWithHiddenGuestListAlerts() {
    #expect(EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .pending, otherAttendeeCount: 0, organizerIsMe: false)))
    #expect(!EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .unknown, otherAttendeeCount: 0, organizerIsMe: true)))
    #expect(!EventFilter.shouldAlert(.init(isAllDay: false, myResponse: .declined, otherAttendeeCount: 0, organizerIsMe: false)))
}

// MARK: Links

@Test func findsZoomInNotes() {
    let url = MeetingLink.find(in: [nil, "Room 4", "Join: https://example.zoom.us/j/123456789?pwd=abc\nThanks"])
    #expect(url?.absoluteString == "https://example.zoom.us/j/123456789?pwd=abc")
}

@Test func findsMeetAndTeams() {
    #expect(MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])?.host == "meet.google.com")
    #expect(MeetingLink.find(in: ["<a href=\"https://teams.microsoft.com/l/meetup-join/19%3a\">x</a>"])?
        .absoluteString == "https://teams.microsoft.com/l/meetup-join/19%3a")
}

@Test func firstFieldWins() {
    let url = MeetingLink.find(in: ["https://zoom.us/j/1", "https://meet.google.com/abc-defg-hij"])
    #expect(url?.absoluteString == "https://zoom.us/j/1")
}

@Test func noLink() {
    #expect(MeetingLink.find(in: [nil, "", "Conference room B", "https://example.com"]) == nil)
}

// MARK: Scheduler

@Test func firesAtEachLeadOnce() {
    let s = AlertScheduler(leadTimes: [600, 120])
    s.update(meetings: [m("a", startsIn: 1200)])
    #expect(s.due(now: at(0)).isEmpty)
    #expect(s.due(now: at(599)).isEmpty)
    let first = s.due(now: at(600))
    #expect(first.count == 1 && first[0].urgent == false)
    #expect(s.due(now: at(615)).isEmpty)
    let second = s.due(now: at(1080))
    #expect(second.count == 1 && second[0].urgent == true)
    #expect(s.due(now: at(1100)).isEmpty)
    #expect(s.due(now: at(1300)).isEmpty)
}

@Test func missedLeadsCollapseToOne() {
    // Woke from sleep 1 minute before start: one urgent alert, not two.
    let s = AlertScheduler(leadTimes: [600, 120])
    s.update(meetings: [m("a", startsIn: 60)])
    let a = s.due(now: at(0))
    #expect(a.count == 1 && a[0].urgent)
    #expect(s.due(now: at(15)).isEmpty)
}

@Test func lateWithinGraceStillFires() {
    let s = AlertScheduler(leadTimes: [600, 120], lateGrace: 300)
    s.update(meetings: [m("a", startsIn: -240)])
    #expect(s.due(now: at(0)).count == 1)
}

@Test func tooLateDoesNotFire() {
    let s = AlertScheduler(leadTimes: [600, 120], lateGrace: 300)
    s.update(meetings: [m("a", startsIn: -300)])
    #expect(s.due(now: at(0)).isEmpty)
}

@Test func sameStartGroups() {
    let s = AlertScheduler(leadTimes: [600])
    s.update(meetings: [m("b", startsIn: 300), m("a", startsIn: 300), m("c", startsIn: 900)])
    let a = s.due(now: at(0))
    #expect(a.count == 1)
    #expect(a[0].meetings.map(\.id) == ["a", "b"])
}

@Test func snoozeReshowsOnceWithoutDuplicate() {
    let s = AlertScheduler(leadTimes: [600, 120])
    s.update(meetings: [m("a", startsIn: 150)])
    let a = s.due(now: at(0))          // 10-min lead (missed) -> shows
    #expect(a.count == 1 && !a[0].urgent)
    s.snooze(a[0], until: at(60))
    #expect(s.due(now: at(30)).isEmpty) // 2-min lead passed during snooze: suppressed
    let again = s.due(now: at(60))
    #expect(again.count == 1 && again[0].urgent)
    #expect(s.due(now: at(75)).isEmpty) // no duplicate for 2-min lead
}

@Test func updateKeepsFiredState() {
    let s = AlertScheduler(leadTimes: [600])
    s.update(meetings: [m("a", startsIn: 300)])
    #expect(s.due(now: at(0)).count == 1)
    s.update(meetings: [m("a", startsIn: 300)])
    #expect(s.due(now: at(15)).isEmpty)
}

@Test func leadTimesNormalized() {
    let s = AlertScheduler(leadTimes: [120, 600, 120, 0])
    #expect(s.leadTimes == [600, 120])
}

// MARK: Health

var utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()
func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

@Test func weekdayHoursSkipsWeekend() {
    // Fri 2026-12-11 18:00 -> Mon 2026-12-14 06:00: 6h Fri + 6h Mon.
    #expect(HealthCheck.weekdayHours(from: d("2026-12-11T18:00:00Z"), to: d("2026-12-14T06:00:00Z"), calendar: utc) == 12)
    #expect(HealthCheck.weekdayHours(from: d("2026-12-09T00:00:00Z"), to: d("2026-12-10T12:00:00Z"), calendar: utc) == 36)
    #expect(HealthCheck.weekdayHours(from: d("2026-12-12T01:00:00Z"), to: d("2026-12-12T09:00:00Z"), calendar: utc) == 0)
}

@Test func healthStates() {
    let now = d("2026-12-11T15:00:00Z")
    #expect(HealthCheck.evaluate(authorized: false, googleCalendarCount: 2, newestChange: now, now: now) == .noAccess)
    #expect(HealthCheck.evaluate(authorized: true, googleCalendarCount: 0, newestChange: now, now: now) == .accountMissing)
    #expect(HealthCheck.evaluate(authorized: true, googleCalendarCount: 2, newestChange: nil, now: now) == .stale(lastChange: nil))
    let recent = d("2026-12-10T15:00:00Z")
    #expect(HealthCheck.evaluate(authorized: true, googleCalendarCount: 2, newestChange: recent, now: now, calendar: utc) == .ok)
    let old = d("2026-12-08T14:00:00Z")   // 73 weekday hours
    #expect(HealthCheck.evaluate(authorized: true, googleCalendarCount: 2, newestChange: old, now: now, calendar: utc) == .stale(lastChange: old))
}

@Test func mondayMorningAfterQuietWeekendIsOk() {
    // Last change Fri 15:00, now Mon 09:00: 9h Fri + 9h Mon = 18 weekday hours.
    let h = HealthCheck.evaluate(authorized: true, googleCalendarCount: 1, newestChange: d("2026-12-11T15:00:00Z"),
                                 now: d("2026-12-14T09:00:00Z"), calendar: utc)
    #expect(h == .ok)
}
