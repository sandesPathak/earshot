import XCTest
@testable import WhistleCounter

final class TrackerLogicTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    /// Feeds confidences at the classifier's real pace (every 0.5 s); returns how many events fired.
    private func events(_ confidences: [Double]) -> Int {
        var gate = EventGate()
        return confidences.enumerated().filter { gate.feed($1, at: t0.addingTimeInterval(Double($0) * 0.5)) }.count
    }

    func testOneLongSoundIsOneEvent() {
        XCTAssertEqual(events([0, 0.9, 0.95, 0.9, 0.85, 0.9, 0.8, 0, 0, 0]), 1)
    }

    func testTwoSeparateRingsAreTwoEvents() {
        let ring = [0.9, 0.9, 0.9]
        let gap = [Double](repeating: 0, count: 10) // 5 s of quiet
        XCTAssertEqual(events(gap + ring + gap + ring + gap), 2)
    }

    func testFlickerDuringOneSoundDoesNotDoubleCount() {
        XCTAssertEqual(events([0.9, 0.2, 0.9, 0.3, 0.9, 0.1, 0.9, 0, 0, 0, 0]), 1)
    }

    func testWeakConfidenceNeverFires() {
        XCTAssertEqual(events([0.4, 0.5, 0.55, 0.5, 0.4]), 0)
    }

    func testSuggestsUntrackedSoundAfterAboutASecond() {
        var suggester = Suggester()
        let bell = ["door_bell": 0.9]
        XCTAssertNil(suggester.feed(bell, tracked: [], at: t0))
        XCTAssertEqual(suggester.feed(bell, tracked: [], at: t0.addingTimeInterval(0.5))?.id, "doorbell")
        // Snoozed after offering once.
        XCTAssertNil(suggester.feed(bell, tracked: [], at: t0.addingTimeInterval(1)))
        XCTAssertNil(suggester.feed(bell, tracked: [], at: t0.addingTimeInterval(1.5)))
    }

    func testDoesNotSuggestTrackedOrEverydaySounds() {
        var suggester = Suggester()
        for i in 0..<4 {
            XCTAssertNil(suggester.feed(["door_bell": 0.9], tracked: ["doorbell"], at: t0.addingTimeInterval(Double(i))))
            XCTAssertNil(suggester.feed(["speech": 0.95], tracked: [], at: t0.addingTimeInterval(Double(i))))
        }
    }

    func testWhistleWithoutTrackerSuggestsCooker() {
        var suggester = Suggester()
        XCTAssertEqual(suggester.whistleHeard(tracked: [], at: t0)?.id, SoundCatalog.cookerWhistleID)
        XCTAssertNil(suggester.whistleHeard(tracked: [SoundCatalog.cookerWhistleID], at: t0.addingTimeInterval(3600)))
    }

    func testCountLines() {
        var cooker = Tracker(sound: SoundCatalog.sound(id: SoundCatalog.cookerWhistleID))
        cooker.times = [t0, t0]
        XCTAssertEqual(cooker.countLine, "2 of 3 whistles")
        var bell = Tracker(sound: SoundCatalog.sound(id: "doorbell"))
        XCTAssertEqual(bell.countLine, "Not heard yet")
        bell.times = [t0]
        XCTAssertEqual(bell.countLine, "1 ring")
    }

    func testEveryCatalogLabelIsKnownToTheClassifier() {
        let known = Set(AudioPipeline.knownSoundLabels())
        for sound in SoundCatalog.featured {
            for label in sound.labels { XCTAssertTrue(known.contains(label), "\(sound.name): \(label)") }
        }
    }
}
