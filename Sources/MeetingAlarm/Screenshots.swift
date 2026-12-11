import AppKit
import SwiftUI
import MeetingAlarmCore

/// `MeetingAlarm --screenshots DIR` renders the overlay with dummy meetings to PNGs, then quits.
/// Uses the real OverlayView over a stand-in desktop; no screen capture needed.
@MainActor
enum Screenshots {
    static func render(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func at(_ h: Int, _ m: Int) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: today)! }
        let zoom = URL(string: "https://example.zoom.us/j/123456789")!

        let design = Meeting(id: "1", title: "Product Design Review", start: at(10, 0), end: at(10, 45), joinURL: zoom)
        save(alerts: [MeetingAlert(meetings: [design], start: design.start, urgent: false)],
             now: design.start.addingTimeInterval(-600), pulse: 0, to: dir.appendingPathComponent("alert-10min.png"))

        let sync = Meeting(id: "2", title: "Weekly Team Sync", start: at(14, 30), end: at(15, 0), joinURL: zoom)
        save(alerts: [MeetingAlert(meetings: [sync], start: sync.start, urgent: true)],
             now: sync.start.addingTimeInterval(-118), pulse: 1, to: dir.appendingPathComponent("alert-2min.png"))
    }

    private static func save(alerts: [MeetingAlert], now: Date, pulse: Double, to url: URL) {
        let size = CGSize(width: 1600, height: 900)
        let view = OverlayView(alerts: alerts, onJoin: { _ in }, onSnooze: {}, onDismiss: {})
        let framed = ZStack {
            FakeDesktop()
            view.content(now: now, pulse: pulse)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)

        let r = ImageRenderer(content: framed)
        r.scale = 1
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            Log.write("screenshot render failed: \(url.lastPathComponent)")
            return
        }
        try? png.write(to: url)
    }
}

/// Generic window shapes so the dimmed overlay reads as sitting on top of a desktop.
private struct FakeDesktop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.20, green: 0.35, blue: 0.60), Color(red: 0.45, green: 0.30, blue: 0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RoundedRectangle(cornerRadius: 12).fill(.white).frame(width: 760, height: 520).offset(x: -300, y: 40)
            RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.92)).frame(width: 640, height: 440).offset(x: 380, y: -60)
            VStack { Rectangle().fill(.black.opacity(0.35)).frame(height: 28); Spacer() }
        }
    }
}
