# Meeting Alarm

macOS menu bar app that covers every screen with a hard-to-miss alert before meetings. No sound.

- Alerts 10 and 2 minutes before each meeting (configurable). The 2-minute alert pulses red.
- Covers all monitors, above full-screen apps, on every Space. Stays until Join, Snooze 1 min, Dismiss, or Esc.
- Join button for Zoom, Google Meet, and Teams links.
- Menu bar shows the next meeting countdown and today's meetings.
- Warns in the menu bar if calendar access is lost, the Google calendar disappears, or it stops syncing.

## Screenshots

10 minutes before:

![10-minute alert](docs/screenshots/alert-10min.png)

2 minutes before (background pulses red):

![2-minute alert](docs/screenshots/alert-2min.png)

Dummy meetings. The overlay covers every monitor and dims whatever is behind it.

## How it gets meetings

Reads macOS Calendar data through EventKit. Add your Google account in
System Settings > Internet Accounts with Calendars on. Calendar.app does not need to be running.

Alerts fire for timed events you have not declined. Skipped: all-day events and solo blocks
(events you created with no other attendees).

## Build and run

Requires macOS 14+ and Xcode Command Line Tools.

```bash
scripts/build-app.sh            # builds, signs for this Mac, installs ~/Applications/MeetingAlarm.app
open ~/Applications/MeetingAlarm.app
scripts/test.sh                 # unit tests
```

Allow calendar access on first launch. Use "Launch at login" in the menu to start it automatically.

## Settings

- Alert times: menu > Alert times, or `defaults write local.meetingalarm leadMinutes -array 12 3`
- Sync warning threshold (weekday hours without any calendar change, default 48):
  `defaults write local.meetingalarm staleWeekdayHours -float 36`

## Debugging

- Log: `~/Library/Logs/MeetingAlarm/alarm.log` (menu > Open log)
- `open -a MeetingAlarm --args --dump` writes the next 24h of events and filter decisions to
  `~/Library/Logs/MeetingAlarm/dump.txt`, then quits.
- `open -a MeetingAlarm --args --test` shows a test alert on launch.
- `swift build && .build/debug/MeetingAlarm --screenshots docs/screenshots` regenerates the README images
  from the real overlay view with dummy meetings.
