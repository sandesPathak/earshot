import XCTest
@testable import WhistleCounter

/// The whistle veto on its own: when a held whistle counts and when the recognizer overrules it.
final class WhistleVetoTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)
    private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    func testWhistleIsHeldUntilTwoCleanAnswers() {
        var veto = WhistleVeto()
        XCTAssertEqual(veto.whistleHeard(at: at(0)), [])
        XCTAssertEqual(veto.answerArrived(["music": 0.3], at: at(0.5)), [])
        XCTAssertEqual(veto.answerArrived(["speech": 0.4], at: at(1.25)), [.count(heardAt: at(0))])
        XCTAssertNil(veto.nextDeadline)
    }

    func testSureBabyCryIgnoresTheWhistle() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        XCTAssertEqual(veto.answerArrived(["baby_crying": 0.93, "crying_sobbing": 0.92], at: at(0.4)),
                       [.ignore(heardAt: at(0), because: "baby crying")])
    }

    func testSmokeAlarmAndHarmonicaAreNamed() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        XCTAssertEqual(veto.answerArrived(["smoke_detector": 0.95, "beep": 0.24], at: at(0.3)),
                       [.ignore(heardAt: at(0), because: "smoke alarm")])
        _ = veto.whistleHeard(at: at(5))
        XCTAssertEqual(veto.answerArrived(["harmonica": 0.93, "music": 0.93], at: at(5.1)),
                       [.ignore(heardAt: at(5), because: "harmonica")])
    }

    func testSecondAnswerCanStillVeto() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        XCTAssertEqual(veto.answerArrived([:], at: at(0.5)), [])
        XCTAssertEqual(veto.answerArrived(["smoke_detector": 0.9], at: at(1.25)),
                       [.ignore(heardAt: at(0), because: "smoke alarm")])
    }

    func testVetoNeedsSixtyPercent() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        _ = veto.answerArrived(["baby_crying": 0.59], at: at(0.5))
        XCTAssertEqual(veto.answerArrived(["baby_crying": 0.59], at: at(1.25)), [.count(heardAt: at(0))])

        _ = veto.whistleHeard(at: at(5))
        XCTAssertEqual(veto.answerArrived(["baby_crying": 0.6], at: at(5.5)),
                       [.ignore(heardAt: at(5), because: "baby crying")])
    }

    /// Kitchens have talk, radio and TV going, and real cooker whistles come back as "whistling".
    func testSpeechMusicSingingAndWhistlingNeverVeto() {
        for label in ["speech", "music", "singing", "whistling", "theremin", "flute", "television", "kettle"] {
            var veto = WhistleVeto()
            _ = veto.whistleHeard(at: at(0))
            let verdicts = veto.answerArrived([label: 0.99], at: at(0.5)) + veto.answerArrived([label: 0.99], at: at(1.25))
            XCTAssertEqual(verdicts, [.count(heardAt: at(0))], label)
        }
    }

    func testCookerSignKeepsTheWhistleEvenWithACryingBaby() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        XCTAssertEqual(veto.answerArrived(["baby_crying": 0.9, "snake_hiss": 0.35], at: at(0.5)),
                       [.count(heardAt: at(0))])
    }

    func testCookerSignCountsAtOnce() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        XCTAssertEqual(veto.answerArrived(["whistling": 0.67], at: at(0.25)), [.count(heardAt: at(0))])
    }

    func testCookerSignJustBeforeTheWhistleCountsItWithoutWaiting() {
        var veto = WhistleVeto()
        _ = veto.answerArrived(["whistling": 0.5], at: at(0))
        XCTAssertEqual(veto.whistleHeard(at: at(0.6)), [.count(heardAt: at(0.6))])
    }

    func testStaleCookerSignDoesNotCount() {
        var veto = WhistleVeto()
        _ = veto.answerArrived(["whistling": 0.5], at: at(0))
        XCTAssertEqual(veto.whistleHeard(at: at(1.5)), [])
    }

    func testCookerSignBelowThirtyPercentIsNotEnough() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        XCTAssertEqual(veto.answerArrived(["smoke_detector": 0.9, "train": 0.29], at: at(0.5)),
                       [.ignore(heardAt: at(0), because: "smoke alarm")])
    }

    /// With the recognizer slow or restarting, the whistle still counts within 1.5 s.
    func testWhistleCountsWhenNoAnswerComesInTime() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        XCTAssertEqual(veto.nextDeadline, at(1.5))
        XCTAssertEqual(veto.timeUp(at: at(1.4)), [])
        XCTAssertEqual(veto.timeUp(at: at(1.5)), [.count(heardAt: at(0))])
        XCTAssertEqual(veto.timeUp(at: at(3)), [], "counts once")
    }

    func testLateAnswerCannotVetoAWhistleAlreadyDue() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        XCTAssertEqual(veto.answerArrived(["smoke_detector": 0.99], at: at(2)), [.count(heardAt: at(0))])
    }

    func testEachHeldWhistleGetsOneVerdict() {
        var veto = WhistleVeto()
        _ = veto.whistleHeard(at: at(0))
        _ = veto.answerArrived([:], at: at(0.5))
        _ = veto.whistleHeard(at: at(1))
        XCTAssertEqual(veto.answerArrived([:], at: at(1.25)), [.count(heardAt: at(0))])
        XCTAssertEqual(veto.answerArrived([:], at: at(2)), [.count(heardAt: at(1))])
    }

    func testResetDropsHeldWhistles() {
        var veto = WhistleVeto()
        _ = veto.answerArrived(["whistling": 0.9], at: at(0))
        veto.reset()
        XCTAssertEqual(veto.whistleHeard(at: at(0.5)), [], "the old answer is forgotten")
        veto.reset()
        XCTAssertEqual(veto.timeUp(at: .distantFuture), [])
    }

    /// The two label lists must never overlap, or a cooker sign could also veto.
    func testCookerLabelsAreNeverVetoLabels() {
        XCTAssertTrue(WhistleVeto.cookerLike.isDisjoint(with: WhistleVeto.notACooker.keys))
        let known = Set(AudioPipeline.knownSoundLabels())
        for label in WhistleVeto.cookerLike.union(WhistleVeto.notACooker.keys) {
            XCTAssertTrue(known.contains(label), "\(label) isn't a recognizer label")
        }
    }
}
