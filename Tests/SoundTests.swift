import XCTest
@testable import MaquinaMobile

final class SoundTests: XCTestCase {
    func testEveryRecordingOfTheCatalogueShipsInTheApp() {
        XCTAssertEqual(ButtonSounds.all.count, 62)
        XCTAssertEqual(Set(ButtonSounds.all.map(\.id)).count, 62)
        for sound in ButtonSounds.all {
            XCTAssertNotNil(Bundle.main.url(forResource: sound.file, withExtension: "mp3"), sound.id)
            XCTAssertTrue((3...10).contains(sound.takes), sound.id)
            XCTAssertTrue(ButtonSounds.groups.contains { $0.id == sound.group }, sound.id)
        }
        for effect in ButtonSounds.effects {
            XCTAssertNotNil(Bundle.main.url(forResource: effect.file, withExtension: "mp3"), effect.id)
        }
        XCTAssertNotNil(Bundle.main.url(forResource: "button-sounds-license", withExtension: "txt"))
    }

    func testTheSpaceBarPlaysItsKeyboardsOwnSpace() {
        XCTAssertEqual(ButtonSounds.keySound("halo-soft", space: true), "halo-space")
        XCTAssertEqual(ButtonSounds.keySound("asus-kbd-hard", space: true), "asus-kbd-space")
        XCTAssertEqual(ButtonSounds.keySound("halo-soft", space: false), "halo-soft")
        XCTAssertEqual(ButtonSounds.keySound("ps5-clicky", space: true), "ps5-clicky")
        XCTAssertEqual(ButtonSounds.keySound("uhk-space", space: true), "uhk-space")
        XCTAssertEqual(ButtonSounds.keySound("iidx", space: true), "iidx")
        XCTAssertEqual(ButtonSounds.keySound("tick-sprite", space: true), "tick-sprite")
    }

    func testATakeIsPressedAtItsSecondAndReleasedLater() throws {
        let press = try XCTUnwrap(ButtonSounds.span(take: 2, release: false))
        let release = try XCTUnwrap(ButtonSounds.span(take: 2, release: true))
        XCTAssertEqual(press.start, 2)
        XCTAssertEqual(press.length, 0.19, accuracy: 0.0001)
        XCTAssertEqual(release.start, 2.2, accuracy: 0.0001)
        XCTAssertEqual(release.length, 0.79, accuracy: 0.0001)
        let tick = try XCTUnwrap(ButtonSounds.sound("tick-sprite"))
        XCTAssertEqual(try XCTUnwrap(ButtonSounds.span(take: 2, release: false, of: tick)).start, 0.14, accuracy: 0.0001)
        XCTAssertNil(ButtonSounds.span(take: 2, release: true, of: tick))
    }

    func testTheRetroCrunchHoldsEveryFourthSampleAtFourBits() {
        var samples: [Float] = [0.1, 0.5, 0.9, -0.3, 0.33, 0.2, 0.2, 0.2]
        samples.withUnsafeMutableBufferPointer { ButtonSounds.crush($0.baseAddress!, count: $0.count) }
        XCTAssertEqual(samples, [0.125, 0.125, 0.125, 0.125, 0.3125, 0.3125, 0.3125, 0.3125])
    }

    func testPitchSpreadStaysInRange() {
        XCTAssertEqual(ButtonSounds.pitchRate(0.1, random: 0), 0.9, accuracy: 0.0001)
        XCTAssertEqual(ButtonSounds.pitchRate(0.1, random: 1), 1.1, accuracy: 0.0001)
        XCTAssertEqual(ButtonSounds.pitchRate(5, random: 1), 1.5, accuracy: 0.0001)
    }

    @MainActor
    func testTypingADifferentKeyboardDoesNotFailWithoutAudio() {
        UserDefaults.standard.set("halo-soft", forKey: SoundSettings.keyboard)
        defer { UserDefaults.standard.removeObject(forKey: SoundSettings.keyboard) }
        KeySounds.shared.prepareChoices()
        KeySounds.shared.typed(bytes: "a")
        KeySounds.shared.typed(bytes: " ")
        KeySounds.shared.typed(bytes: "\u{7f}")
        KeySounds.shared.typed(bytes: "pegado largo de texto")
    }
}
