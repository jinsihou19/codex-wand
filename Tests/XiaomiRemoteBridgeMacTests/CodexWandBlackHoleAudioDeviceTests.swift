import Testing
@testable import XiaomiRemoteBridgeMac

@Suite("Doubao-compatible CodexWand BlackHole device")
struct CodexWandBlackHoleAudioDeviceTests {
    @Test func recognizesDeviceByUID() {
        let device = AudioDeviceInfo(
            id: 1,
            uid: CodexWandBlackHoleAudioDevice.uid,
            name: "用户重命名"
        )

        #expect(CodexWandBlackHoleAudioDevice.find(in: [device])?.id == device.id)
    }

    @Test func recognizesDeviceByName() {
        let device = AudioDeviceInfo(
            id: 2,
            uid: "unknown",
            name: CodexWandBlackHoleAudioDevice.name
        )

        #expect(CodexWandBlackHoleAudioDevice.find(in: [device])?.id == device.id)
        #expect(CodexWandBlackHoleAudioDevice.status(in: [device]).contains("已检测到"))
    }

    @Test func reportsMissingDevice() {
        let device = AudioDeviceInfo(id: 3, uid: "BuiltIn", name: "MacBook 麦克风")

        #expect(CodexWandBlackHoleAudioDevice.find(in: [device]) == nil)
        #expect(CodexWandBlackHoleAudioDevice.status(in: [device]).contains("未检测到"))
    }
}
