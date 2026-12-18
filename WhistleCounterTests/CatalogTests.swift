import UIKit
import XCTest
@testable import WhistleCounter

final class CatalogTests: XCTestCase {
    func testEveryIconExists() {
        for sound in SoundCatalog.featured {
            XCTAssertNotNil(UIImage(systemName: sound.symbol), "\(sound.name): \(sound.symbol)")
        }
    }

    func testEveryLabelIsOneTheRecognizerKnows() {
        let known = Set(AudioPipeline.knownSoundLabels())
        for sound in SoundCatalog.featured {
            for label in sound.labels { XCTAssertTrue(known.contains(label), "\(sound.name): \(label)") }
        }
    }

    func testVehicleLabelsBelongToOutsideSounds() {
        XCTAssertEqual(SoundCatalog.sound(forLabel: "engine_idling").name, "Car engine")
        XCTAssertEqual(SoundCatalog.sound(forLabel: "car_passing_by").name, "Traffic passing")
        XCTAssertEqual(SoundCatalog.sound(forLabel: "door_slam").name, "Door")
        XCTAssertEqual(SoundCatalog.labelName("engine_accelerating_revving"), "Engine accelerating revving")
    }
}
