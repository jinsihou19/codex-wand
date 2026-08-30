import CoreGraphics
import Foundation
import Testing
@testable import XiaomiRemoteBridgeMac

@Suite("Gain knob geometry")
struct GainKnobGeometryTests {
    @Test func mapsTheWholeDialIncludingTheRightHalf() {
        #expect(ControlRoomGainKnob.value(at: CGPoint(x: 66, y: 0), size: 132) == 10)
        #expect(ControlRoomGainKnob.value(at: CGPoint(x: 132, y: 66), size: 132) == 17)
        #expect(ControlRoomGainKnob.value(at: CGPoint(x: 113, y: 113), size: 132) == 20)
        #expect(ControlRoomGainKnob.value(at: CGPoint(x: 19, y: 113), size: 132) == 0)
        #expect(ControlRoomGainKnob.value(at: CGPoint(x: 66, y: 66), size: 132) == nil)
    }

    @Test func clampsLegacyStoredGainToTheNewTravel() throws {
        let suiteName = "GainKnobGeometryTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(24.0, forKey: "gainDB")

        #expect(AppSettings(defaults: defaults).gainDB == 20)
    }
}
