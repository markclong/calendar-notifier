import Foundation
import ServiceManagement

enum Log {
    static let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MeetingAlarm")

    static func write(_ line: String, file: String = "alarm.log") {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(file)
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}

enum Settings {
    static let presets: [[Int]] = [[10, 2], [15, 5, 1], [10, 5, 2], [5, 1], [2]]
    private static let key = "leadMinutes"

    /// MeetingAlert lead times in minutes. Custom values: `defaults write local.meetingalarm leadMinutes -array 12 3`
    static var leadMinutes: [Int] {
        get {
            let v = (UserDefaults.standard.array(forKey: key) as? [Int])?.filter { $0 > 0 } ?? []
            return v.isEmpty ? [10, 2] : v.sorted(by: >)
        }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Weekday hours without any Google event change before warning "not syncing".
    /// Override: `defaults write local.meetingalarm staleWeekdayHours -float 36`
    static var staleWeekdayHours: Double {
        let v = UserDefaults.standard.double(forKey: "staleWeekdayHours")
        return v > 0 ? v : 48
    }

    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                Log.write("launch at login \(newValue) failed: \(error)")
            }
        }
    }
}
