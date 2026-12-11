// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MeetingAlarm",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MeetingAlarmCore"),
        .executableTarget(name: "MeetingAlarm", dependencies: ["MeetingAlarmCore"]),
        .testTarget(name: "MeetingAlarmCoreTests", dependencies: ["MeetingAlarmCore"]),
    ],
    swiftLanguageModes: [.v5]
)
