import XCTest
@testable import MaquinaMobile

final class SoundTests: XCTestCase {
    func testEveryRecordingOfTheCatalogueShipsInTheApp() {
        XCTAssertEqual(ButtonSounds.all.count, 55)
        XCTAssertEqual(Set(ButtonSounds.all.map(\.id)).count, 55)
        for sound in ButtonSounds.all {
            XCTAssertNotNil(Bundle.main.url(forResource: sound.id, withExtension: "mp3"), sound.id)
            XCTAssertTrue((4...8).contains(sound.takes), sound.id)
            XCTAssertTrue(ButtonSounds.groups.contains { $0.id == sound.group }, sound.id)
        }
        XCTAssertNotNil(Bundle.main.url(forResource: "button-sounds-license", withExtension: "txt"))
    }

    func testTheSpaceBarPlaysItsKeyboardsOwnSpace() {
        XCTAssertEqual(ButtonSounds.keySound("halo-soft", space: true), "halo-space")
        XCTAssertEqual(ButtonSounds.keySound("asus-kbd-hard", space: true), "asus-kbd-space")
        XCTAssertEqual(ButtonSounds.keySound("halo-soft", space: false), "halo-soft")
        XCTAssertEqual(ButtonSounds.keySound("ps5-clicky", space: true), "ps5-clicky")
        XCTAssertEqual(ButtonSounds.keySound("uhk-space", space: true), "uhk-space")
    }

    func testATakeIsPressedAtItsSecondAndReleasedLater() {
        XCTAssertEqual(ButtonSounds.span(take: 2, release: false).start, 2)
        XCTAssertEqual(ButtonSounds.span(take: 2, release: false).length, 0.19, accuracy: 0.0001)
        XCTAssertEqual(ButtonSounds.span(take: 2, release: true).start, 2.2, accuracy: 0.0001)
        XCTAssertEqual(ButtonSounds.span(take: 2, release: true).length, 0.79, accuracy: 0.0001)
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
