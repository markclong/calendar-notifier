import AppKit
import MeetingAlarmCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let calendar = CalendarSource()
    private let overlay = OverlayController()
    private lazy var scheduler = AlertScheduler(leadTimes: Settings.leadMinutes.map { TimeInterval($0 * 60) })
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var lastSourceRefresh = Date.distantPast
    private var lastHealthCheck = Date.distantPast
    private var health: CalendarHealth = .ok

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "⏰"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        overlay.onSnooze = { [weak self] alerts in
            let until = Date().addingTimeInterval(60)
            alerts.forEach { self?.scheduler.snooze($0, until: until) }
        }

        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: calendar.store,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lastHealthCheck = .distantPast
                self?.tick()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                Log.write("woke")
                self?.calendar.refreshSources()
                self?.lastHealthCheck = .distantPast
                self?.tick()
                // Network may lag after wake; check again shortly.
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self?.tick() }
            }
        }

        Task {
            let ok = calendar.isAuthorized ? true : await calendar.requestAccess()
            Log.write("started; calendar access=\(ok); leads=\(Settings.leadMinutes)")
            if CommandLine.arguments.contains("--dump") { dumpAndExit() }
            if CommandLine.arguments.contains("--test") { testAlert() }
            tick()
        }

        let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)   // keep ticking while a menu is open
        timer = t
    }

    // MARK: Tick

    private func tick() {
        let now = Date()
        if now.timeIntervalSince(lastSourceRefresh) > 300 {
            calendar.refreshSources()
            lastSourceRefresh = now
        }
        if now.timeIntervalSince(lastHealthCheck) > 300 {
            checkHealth(now: now)
            lastHealthCheck = now
        }
        let meetings = calendar.meetings(from: now.addingTimeInterval(-3600), to: now.addingTimeInterval(86400))
        scheduler.update(meetings: meetings)
        let due = scheduler.due(now: now)
        if !due.isEmpty {
            for a in due {
                Log.write("ALERT urgent=\(a.urgent) start=\(a.start) \(a.meetings.map(\.title))")
            }
            overlay.show(due)
        }
        updateTitle(now: now)
    }

    private func checkHealth(now: Date) {
        let h = HealthCheck.evaluate(authorized: calendar.isAuthorized,
                                     googleCalendarCount: calendar.googleCalendars().count,
                                     newestChange: calendar.newestGoogleChange(now: now),
                                     now: now,
                                     maxWeekdayHours: Settings.staleWeekdayHours)
        if h != health { Log.write("health \(health) -> \(h)") }
        health = h
    }

    private var healthWarning: String? {
        switch health {
        case .ok: return nil
        case .noAccess: return "No calendar access"
        case .accountMissing: return "Google calendar disconnected"
        case .stale: return "Calendar not syncing"
        }
    }

    private func updateTitle(now: Date) {
        if let warning = healthWarning {
            statusItem.button?.title = "⏰ ⚠︎ \(warning)"
            return
        }
        guard let next = scheduler.next(after: now) else {
            statusItem.button?.title = "⏰"
            return
        }
        let mins = Int(ceil(next.start.timeIntervalSince(now) / 60))
        guard mins <= 120 else {
            statusItem.button?.title = "⏰"
            return
        }
        let title = next.title.count > 20 ? String(next.title.prefix(19)) + "…" : next.title
        let when = mins >= 60 ? "\(mins / 60)h\(mins % 60)m" : "\(mins)m"
        statusItem.button?.title = "⏰ \(when) \(title)"
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let now = Date()

        switch health {
        case .ok: break
        case .noAccess:
            menu.addItem(item("Grant calendar access…", #selector(openCalendarPrivacy)))
            menu.addItem(.separator())
        case .accountMissing:
            info(menu, "⚠︎ No Google calendar found. Meeting alerts are off.")
            info(menu, "Re-add Google, with Calendars on, in Internet Accounts.")
            menu.addItem(item("Open Internet Accounts…", #selector(openInternetAccounts)))
            menu.addItem(.separator())
        case .stale(let last):
            let when = last.map { RelativeDateTimeFormatter().localizedString(for: $0, relativeTo: now) } ?? "never"
            info(menu, "⚠︎ Last calendar change seen \(when). Alerts may be missing.")
            info(menu, "Check the Google account in Internet Accounts.")
            menu.addItem(item("Open Internet Accounts…", #selector(openInternetAccounts)))
            menu.addItem(.separator())
        }

        let endOfDay = Calendar.current.startOfDay(for: now).addingTimeInterval(86400)
        let today = scheduler.upcoming(from: now).filter { $0.start < endOfDay }
        let header = NSMenuItem(title: today.isEmpty ? "No more meetings today" : "Today", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let f = DateFormatter()
        f.timeStyle = .short
        for m in today.prefix(12) {
            let suffix = m.joinURL == nil ? "" : "  ↗"
            let mi = NSMenuItem(title: "\(f.string(from: m.start))   \(m.title)\(suffix)",
                                action: m.joinURL == nil ? nil : #selector(openLink(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = m.joinURL
            menu.addItem(mi)
        }

        menu.addItem(.separator())
        menu.addItem(item("Test alert", #selector(testAlert)))

        let leads = NSMenuItem(title: "Alert times", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let current = Settings.leadMinutes
        for p in Settings.presets {
            let mi = item(p.map { "\($0)" }.joined(separator: ", ") + " min before", #selector(setLeads(_:)))
            mi.representedObject = p
            mi.state = p == current ? .on : .off
            sub.addItem(mi)
        }
        if !Settings.presets.contains(current) {
            let mi = NSMenuItem(title: current.map { "\($0)" }.joined(separator: ", ") + " min (custom)",
                                action: nil, keyEquivalent: "")
            mi.state = .on
            sub.addItem(mi)
        }
        leads.submenu = sub
        menu.addItem(leads)

        let login = item("Launch at login", #selector(toggleLogin))
        login.state = Settings.launchAtLogin ? .on : .off
        menu.addItem(login)

        menu.addItem(item("Open log", #selector(openLog)))
        menu.addItem(.separator())
        menu.addItem(item("Quit Meeting Alarm", #selector(quit), key: "q"))
    }

    private func info(_ menu: NSMenu, _ text: String) {
        let i = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        i.isEnabled = false
        menu.addItem(i)
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func openLink(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func testAlert() {
        let start = Date().addingTimeInterval(120)
        let m = Meeting(id: "test-\(UUID())", title: "Test meeting", start: start,
                        end: start.addingTimeInterval(1800), joinURL: URL(string: "https://zoom.us/test"))
        overlay.show([MeetingAlert(meetings: [m], start: start, urgent: true)])
    }

    @objc private func setLeads(_ sender: NSMenuItem) {
        guard let p = sender.representedObject as? [Int] else { return }
        Settings.leadMinutes = p
        scheduler.leadTimes = p.map { TimeInterval($0 * 60) }
        Log.write("leads=\(p)")
    }

    @objc private func toggleLogin() { Settings.launchAtLogin.toggle() }

    @objc private func openCalendarPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }

    @objc private func openInternetAccounts() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
    }

    @objc private func openLog() {
        Log.write("log opened")
        NSWorkspace.shared.open(Log.dir.appendingPathComponent("alarm.log"))
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Debug

    /// `open -a MeetingAlarm --args --dump` writes the next 24h of events and filter decisions, then quits.
    private func dumpAndExit() {
        let now = Date()
        var lines = ["authorized=\(calendar.isAuthorized)"]
        for e in calendar.events(from: now, to: now.addingTimeInterval(86400)) {
            let f = CalendarSource.facts(for: e)
            let m = CalendarSource.meeting(from: e)
            lines.append("""
                \(e.startDate!) | \(e.title ?? "") | cal=\(e.calendar.title) allDay=\(f.isAllDay) \
                me=\(f.myResponse) others=\(f.otherAttendeeCount) orgIsMe=\(f.organizerIsMe) \
                attendees=\((e.attendees ?? []).map { "\($0.participantType.rawValue)/\($0.isCurrentUser)" }) status=\(e.status.rawValue) \
                ALERT=\(e.status != .canceled && EventFilter.shouldAlert(f)) link=\(m.joinURL?.host ?? "none")
                """)
        }
        for c in calendar.store.calendars(for: .event) {
            lines.append("CAL title=\(c.title) type=\(c.type.rawValue) source=\(c.source.title) sourceType=\(c.source.sourceType.rawValue) id=\(c.calendarIdentifier)")
        }
        let past = calendar.events(from: now.addingTimeInterval(-30 * 86400), to: now.addingTimeInterval(60 * 86400))
        let mods = past.compactMap { e in e.lastModifiedDate.map { ($0, e.calendar.title) } }.sorted { $0.0 > $1.0 }
        lines.append("MODS total=\(past.count) withDate=\(mods.count)")
        for (d, c) in mods.prefix(20) { lines.append("MOD \(d) cal=\(c)") }
        lines.append("HEALTH googleCals=\(calendar.googleCalendars().count) newest=\(String(describing: calendar.newestGoogleChange(now: now)))")
        let url = Log.dir.appendingPathComponent("dump.txt")
        try? FileManager.default.createDirectory(at: Log.dir, withIntermediateDirectories: true)
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }
}
