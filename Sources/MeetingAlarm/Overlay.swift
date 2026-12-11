import AppKit
import SwiftUI
import MeetingAlarmCore

/// Borderless panel that can take keyboard focus so Esc works.
final class OverlayPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// Covers every screen with the alert until the user acts.
@MainActor
final class OverlayController {
    private var panels: [OverlayPanel] = []
    private var alerts: [MeetingAlert] = []
    var onSnooze: (([MeetingAlert]) -> Void)?

    var isShowing: Bool { !panels.isEmpty }

    func show(_ new: [MeetingAlert]) {
        guard !new.isEmpty else { return }
        // Merge with what is already up, newest start-time grouping wins.
        var byStart: [Date: MeetingAlert] = [:]
        for a in alerts + new {
            if let old = byStart[a.start] {
                let ids = Set(old.meetings.map(\.id))
                byStart[a.start] = MeetingAlert(meetings: old.meetings + a.meetings.filter { !ids.contains($0.id) },
                                         start: a.start, urgent: old.urgent || a.urgent)
            } else {
                byStart[a.start] = a
            }
        }
        alerts = byStart.keys.sorted().map { byStart[$0]! }
        rebuild()
    }

    func dismiss() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        alerts.removeAll()
    }

    private func snooze() {
        let current = alerts
        dismiss()
        onSnooze?(current)
    }

    private func join(_ url: URL) {
        NSWorkspace.shared.open(url)
        dismiss()
    }

    private func rebuild() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()

        for screen in NSScreen.screens {
            let panel = OverlayPanel(contentRect: screen.frame,
                                     styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.onEscape = { [weak self] in self?.dismiss() }

            let view = OverlayView(
                alerts: alerts,
                onJoin: { [weak self] url in self?.join(url) },
                onSnooze: { [weak self] in self?.snooze() },
                onDismiss: { [weak self] in self?.dismiss() })
            panel.contentView = NSHostingView(rootView: view)
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        NSApp.activate(ignoringOtherApps: true)
        panels.first?.makeKey()
    }
}

struct OverlayView: View {
    let alerts: [MeetingAlert]
    let onJoin: (URL) -> Void
    let onSnooze: () -> Void
    let onDismiss: () -> Void

    private var urgent: Bool { alerts.contains { $0.urgent } }
    private var meetings: [Meeting] { alerts.flatMap(\.meetings) }
    private var start: Date { alerts.map(\.start).min() ?? .now }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let now = ctx.date
            let pulse = urgent ? (sin(now.timeIntervalSinceReferenceDate * .pi * 1.5) + 1) / 2 : 0
            content(now: now, pulse: pulse)
        }
        .ignoresSafeArea()
    }

    /// One frame of the overlay. Also used to render README screenshots.
    func content(now: Date, pulse: Double) -> some View {
            ZStack {
                Color.black.opacity(0.82)
                Color.red.opacity(0.35 * pulse)

                VStack(spacing: 28) {
                    Text(countdown(now: now))
                        .font(.system(size: 96, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(urgent ? Color(red: 1, green: 0.45, blue: 0.4) : .white)

                    ForEach(meetings, id: \.id) { m in
                        VStack(spacing: 8) {
                            Text(m.title)
                                .font(.system(size: 48, weight: .bold))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                            Text(timeRange(m))
                                .font(.system(size: 26))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }

                    HStack(spacing: 20) {
                        ForEach(meetings.filter { $0.joinURL != nil }, id: \.id) { m in
                            BigButton(title: meetings.count > 1 ? "Join \(m.title)" : "Join",
                                      color: .green) { onJoin(m.joinURL!) }
                        }
                        BigButton(title: "Snooze 1 min", color: .gray, action: onSnooze)
                        BigButton(title: "Dismiss", color: .gray, action: onDismiss)
                    }
                    .padding(.top, 20)

                    Text("Esc to dismiss")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .foregroundStyle(.white)
                .padding(60)
                .frame(maxWidth: 1200)
            }
    }

    private func countdown(now: Date) -> String {
        let s = Int(start.timeIntervalSince(now).rounded())
        let a = abs(s)
        let text = String(format: "%d:%02d", a / 60, a % 60)
        return s >= 0 ? "Starts in \(text)" : "Started \(text) ago"
    }

    private func timeRange(_ m: Meeting) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return "\(f.string(from: m.start)) – \(f.string(from: m.end))"
    }
}

struct BigButton: View {
    let title: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 26, weight: .semibold))
                .padding(.horizontal, 36)
                .padding(.vertical, 16)
                .frame(minWidth: 200)
                .background(color.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}
