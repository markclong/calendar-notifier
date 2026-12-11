import Foundation

/// One alert to show: meetings that share a start time.
public struct MeetingAlert: Equatable, Sendable {
    public let meetings: [Meeting]
    public let start: Date
    /// True when this is the last (smallest) lead time, or the meeting is within it.
    public let urgent: Bool

    public init(meetings: [Meeting], start: Date, urgent: Bool) {
        self.meetings = meetings
        self.start = start
        self.urgent = urgent
    }
}

/// Decides which alerts are due. Holds no timers; call `due(now:)` on each tick.
public final class AlertScheduler {
    /// Lead times in seconds, e.g. [600, 120].
    public var leadTimes: [TimeInterval] {
        didSet { leadTimes = Array(Set(leadTimes.filter { $0 > 0 })).sorted(by: >) }
    }
    /// How long after start an unfired alert may still show (covers sleep/wake).
    public let lateGrace: TimeInterval

    private var meetings: [Meeting] = []
    private var fired: [String: Set<Int>] = [:]  // meetingID -> fired lead seconds
    private var snoozedUntil: [String: Date] = [:] // meetingID -> time

    public init(leadTimes: [TimeInterval], lateGrace: TimeInterval = 300) {
        self.leadTimes = Array(Set(leadTimes.filter { $0 > 0 })).sorted(by: >)
        self.lateGrace = lateGrace
    }

    public func update(meetings: [Meeting]) {
        self.meetings = meetings
        let ids = Set(meetings.map(\.id))
        fired = fired.filter { ids.contains($0.key) }
        snoozedUntil = snoozedUntil.filter { ids.contains($0.key) }
    }

    /// Meetings whose alert should show now, grouped by start time. Marks them fired.
    public func due(now: Date) -> [MeetingAlert] {
        var dueMeetings: [(Meeting, Bool)] = []
        for m in meetings {
            if now >= m.start.addingTimeInterval(lateGrace) { continue }

            // Leads whose fire time has passed.
            let passed = Set(leadTimes.filter { now >= m.start.addingTimeInterval(-$0) }.map { Int($0) })
            let smallest = Int(leadTimes.last ?? 0)
            let urgent = passed.contains(smallest)

            if let until = snoozedUntil[m.id] {
                if now >= until {
                    snoozedUntil[m.id] = nil
                    fired[m.id, default: []].formUnion(passed)
                    dueMeetings.append((m, urgent))
                }
                continue
            }

            guard !passed.subtracting(fired[m.id, default: []]).isEmpty else { continue }
            // Show once for the most recent lead; older missed leads are skipped.
            fired[m.id, default: []].formUnion(passed)
            dueMeetings.append((m, urgent))
        }

        let groups = Dictionary(grouping: dueMeetings, by: { $0.0.start })
        return groups.keys.sorted().map { start in
            let g = groups[start]!
            return MeetingAlert(meetings: g.map(\.0).sorted { $0.title < $1.title },
                         start: start,
                         urgent: g.contains { $0.1 })
        }
    }

    public func snooze(_ alert: MeetingAlert, until: Date) {
        for m in alert.meetings { snoozedUntil[m.id] = until }
    }

    /// Next meeting that has not started yet.
    public func next(after now: Date) -> Meeting? {
        meetings.filter { $0.start > now }.min { $0.start < $1.start }
    }

    public func upcoming(from now: Date) -> [Meeting] {
        meetings.filter { $0.end > now }.sorted { $0.start < $1.start }
    }
}
