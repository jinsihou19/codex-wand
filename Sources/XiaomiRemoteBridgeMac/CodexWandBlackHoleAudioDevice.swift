import Foundation

enum CodexWandBlackHoleAudioDevice {
    static let uid = "CodexWand BlackHole2ch_UID"
    static let name = "CodexWand BlackHole 2ch"

    static func find(in devices: [AudioDeviceInfo]) -> AudioDeviceInfo? {
        devices.first { $0.uid == uid || $0.name == name }
    }

    static func status(in devices: [AudioDeviceInfo]) -> String {
        find(in: devices) == nil
            ? "未检测到 \(name)"
            : "已检测到 \(name)（豆包兼容）"
    }
}
