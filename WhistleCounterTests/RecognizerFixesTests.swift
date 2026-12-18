import XCTest
@testable import WhistleCounter

/// The confusion rules and vehicle summing in SurroundingsLog, with results like the real
/// recordings in TestSounds/real.
final class RecognizerFixesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)

    private func listed(_ results: [[String: Double]], log: SurroundingsLog = SurroundingsLog()) -> [String] {
        var log = log
        for (i, confidences) in results.enumerated() {
            log.feed(confidences, source: .unknown, at: t0.addingTimeInterval(Double(i) * 0.75))
        }
        return log.entries.map(\.soundID).sorted()
    }

    // MARK: Baby crying heard as a cat

    /// baby_crying_fs668793: the cry and a cat together, then the end of the cry as a cat alone.
    func testCryHeardAsACatIsOnlyTheBaby() {
        let results = [
            ["baby_crying": 0.73, "crying_sobbing": 0.72, "cat_meow": 0.6, "cat": 0.54],
            ["baby_crying": 0.81, "crying_sobbing": 0.81, "cat_meow": 0.64],
            ["cat_meow": 0.64, "baby_crying": 0.6, "cat": 0.57],
            ["cat_meow": 0.61, "cat": 0.54],
            ["cat_meow": 0.93, "cat": 0.87],
            ["cat_meow": 0.62, "cat": 0.58],
        ]
        XCTAssertEqual(listed(results), ["baby"])
    }

    func testCatOnItsOwnIsStillListed() {
        XCTAssertEqual(listed([["cat_meow": 0.98], ["cat_meow": 0.97]]), ["cat"])
    }

    func testCatLongAfterTheBabyIsListed() {
        var log = SurroundingsLog()
        log.feed(["baby_crying": 0.9], source: .unknown, at: t0)
        log.feed(["baby_crying": 0.9], source: .unknown, at: t0.addingTimeInterval(0.75))
        log.feed(["cat_meow": 0.9], source: .unknown, at: t0.addingTimeInterval(7))
        log.feed(["cat_meow": 0.9], source: .unknown, at: t0.addingTimeInterval(7.75))
        XCTAssertEqual(log.entries.map(\.soundID).sorted(), ["baby", "cat"])
    }

    func testCryBelowTheBarDoesNotHideTheCat() {
        XCTAssertEqual(listed([["cat_meow": 0.9, "baby_crying": 0.5], ["cat_meow": 0.9, "baby_crying": 0.5]]), ["cat"])
    }

    func testClearForgetsTheBaby() {
        var log = SurroundingsLog()
        log.feed(["baby_crying": 0.9], source: .unknown, at: t0)
        log.clear()
        log.feed(["cat_meow": 0.9], source: .unknown, at: t0.addingTimeInterval(0.75))
        log.feed(["cat_meow": 0.9], source: .unknown, at: t0.addingTimeInterval(1.5))
        XCTAssertEqual(log.entries.map(\.soundID), ["cat"])
    }

    // MARK: Microwave beeps heard as a truck reversing

    /// microwave_beeps_fs638160: the microwave, then its beeps as reverse_beeps and truck.
    func testMicrowaveBeepsHeardAsATruckAreOnlyTheMicrowave() {
        let results = [
            ["microwave_oven": 0.91, "beep": 0.91],
            ["microwave_oven": 0.92, "beep": 0.85],
            ["truck": 0.72, "reverse_beeps": 0.71, "microwave_oven": 0.62],
            ["truck": 0.85, "reverse_beeps": 0.84],
            ["truck": 0.94, "reverse_beeps": 0.93],
        ]
        XCTAssertEqual(listed(results), ["microwave"])
    }

    func testTruckOnItsOwnIsStillListed() {
        XCTAssertEqual(listed([["truck": 0.9], ["truck": 0.9]]), ["truck"])
    }

    // MARK: Bell heard with a chime doorbell

    func testBellHeardWithAChimeIsTheDoorbell() {
        XCTAssertEqual(listed([["tuning_fork": 0.97, "bell": 0.9], ["tuning_fork": 0.92, "bell": 0.82]]), ["doorbell"])
        XCTAssertEqual(SoundCatalog.sound(forLabel: "bell", in: ["bell": 0.9]).id, "label:bell")
    }

    // MARK: Vehicle labels summed

    /// car_engine_idling_fs346861: an idling car split between bus, traffic and engine labels.
    func testSplitVehicleLabelsListTheCarEngine() {
        let result = ["bus": 0.32, "traffic_noise": 0.46, "engine_accelerating_revving": 0.34,
                      "car_passing_by": 0.3, "engine": 0.3, "truck": 0.24]
        XCTAssertEqual(listed([result, result]), ["car_engine"])
    }

    func testSplitTrafficLabelsWithoutAnEngineListTraffic() {
        let result = ["bus": 0.45, "traffic_noise": 0.4, "car_passing_by": 0.3]
        XCTAssertEqual(listed([result, result]), ["traffic"])
    }

    func testSumBelowTheBarListsNothing() {
        // cooker_pitadora_fs586235's screech, without race_car and vehicle_skidding: 0.63.
        let result = ["engine": 0.26, "engine_accelerating_revving": 0.22, "car_passing_by": 0.15,
                      "race_car": 0.37, "vehicle_skidding": 0.43]
        XCTAssertEqual(listed([result, result, result]), [])
    }

    func testTinyLabelsAreNotAdded() {
        var result: [String: Double] = [:]
        for label in VehicleSum.vehicleLabels { result[label] = 0.099 }
        XCTAssertNil(VehicleSum.sound(in: result, passed: [], threshold: 0.5))
    }

    func testNoSumWhenOneVehicleLabelPassesOnItsOwn() {
        let result = ["truck": 0.9, "bus": 0.4, "engine": 0.4]
        XCTAssertNil(VehicleSum.sound(in: result, passed: ["truck"], threshold: 1))
        XCTAssertEqual(listed([result, result]), ["truck"])
    }

    func testSumIsSkippedOverMusicAndForAMutedSound() {
        let result = ["bus": 0.45, "traffic_noise": 0.4, "engine": 0.3]
        let withMusic = result.merging(["music": 0.9]) { $1 }
        XCTAssertFalse(listed([withMusic, withMusic]).contains("car_engine"))

        var log = SurroundingsLog()
        log.muted = ["car_engine"]
        XCTAssertEqual(listed([result, result], log: log), [])
    }

    func testSumAtTheBarCountsAndReturnsItsLabels() {
        let result = ["bus": 0.5, "traffic_noise": 0.5, "speech": 0.9]
        let vehicle = VehicleSum.sound(in: result, passed: ["talking"], threshold: 1)
        XCTAssertEqual(vehicle?.soundID, "traffic")
        XCTAssertEqual(vehicle?.labels, ["bus": 0.5, "traffic_noise": 0.5])
    }
}
