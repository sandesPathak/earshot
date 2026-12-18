import XCTest
@testable import WhistleCounter

final class CookerPlanTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "CookerPlanTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: Presets

    func testStandardPresets() {
        let plan = CookerPlan()
        XCTAssertEqual(plan.presets.map(\.dish), CookerPreset.Dish.allCases)
        XCTAssertEqual(plan.preset(.rice).whistles, 3)
        XCTAssertEqual(plan.preset(.dal).whistles, 4)
        XCTAssertEqual(plan.preset(.rajmaChole).whistles, 6)
        XCTAssertEqual(plan.preset(.rajmaChole).lowFlameMinutes, 10)
        XCTAssertEqual(plan.preset(.potatoes).whistles, 3)
        XCTAssertEqual(plan.preset(.mutton).whistles, 7)
        XCTAssertEqual(plan.preset(.mutton).lowFlameMinutes, 15)
        XCTAssertEqual(plan.preset(.rice).lowFlameMinutes, 0)
        XCTAssertNil(plan.dish)
        XCTAssertEqual(plan.title, "Cooker")
    }

    func testChoosingADishSetsTargetAndTimer() {
        var plan = CookerPlan()
        XCTAssertEqual(plan.choose(.mutton), 7)
        XCTAssertEqual(plan.dish, .mutton)
        XCTAssertEqual(plan.lowFlameMinutes, 15)
        XCTAssertEqual(plan.title, "Mutton")
        // A dish without a timer clears the previous one.
        XCTAssertEqual(plan.choose(.rice), 3)
        XCTAssertEqual(plan.lowFlameMinutes, 0)
    }

    func testEditingTheCurrentDishMovesTheTarget() {
        var plan = CookerPlan()
        plan.choose(.dal)
        XCTAssertEqual(plan.edit(.dal, whistles: 3), 3)
        XCTAssertEqual(plan.edit(.dal, lowFlameMinutes: 5), 3)
        XCTAssertEqual(plan.lowFlameMinutes, 5)
        XCTAssertEqual(plan.choose(.dal), 3, "the edit is remembered")
    }

    func testEditingAnotherDishLeavesTheCurrentOneAlone() {
        var plan = CookerPlan()
        plan.choose(.dal)
        XCTAssertNil(plan.edit(.mutton, whistles: 8, lowFlameMinutes: 20))
        XCTAssertEqual(plan.lowFlameMinutes, 0)
        XCTAssertEqual(plan.preset(.mutton).whistles, 8)
        XCTAssertEqual(plan.preset(.mutton).lowFlameMinutes, 20)
    }

    func testEditsAreClampedToSensibleValues() {
        var plan = CookerPlan()
        plan.edit(.custom, whistles: 0, lowFlameMinutes: -5)
        XCTAssertEqual(plan.preset(.custom).whistles, 1)
        XCTAssertEqual(plan.preset(.custom).lowFlameMinutes, 0)
        plan.edit(.custom, whistles: 31, lowFlameMinutes: 91)
        XCTAssertEqual(plan.preset(.custom).whistles, 30)
        XCTAssertEqual(plan.preset(.custom).lowFlameMinutes, 90)
    }

    // MARK: Persistence

    func testPlanRoundTrips() {
        var plan = CookerPlan()
        plan.choose(.rajmaChole)
        plan.edit(.rice, whistles: 2)
        plan.firstWhistleAlert = false
        plan.noWhistleMinutes = 20
        plan.ringAgain = false
        plan.speakCounts = true
        plan.language = .nepali
        plan.useSystemAlarm = false
        CookerPlanStore.save(plan, to: defaults)
        XCTAssertEqual(CookerPlanStore.load(from: defaults), plan)
    }

    func testNothingSavedGivesDefaults() {
        XCTAssertEqual(CookerPlanStore.load(from: defaults), CookerPlan())
    }

    func testUnreadableDataGivesDefaults() {
        defaults.set(Data("not json".utf8), forKey: CookerPlanStore.key)
        XCTAssertEqual(CookerPlanStore.load(from: defaults), CookerPlan())
    }

    func testOlderOrPartialDataKeepsWhatItHas() throws {
        let json = #"{"speakCounts": true, "dish": "biryani", "language": "fr", "presets": [{"dish": "rice", "whistles": 2, "lowFlameMinutes": 0}]}"#
        let plan = try JSONDecoder().decode(CookerPlan.self, from: Data(json.utf8))
        XCTAssertTrue(plan.speakCounts)
        XCTAssertNil(plan.dish, "an unknown dish is dropped, not fatal")
        XCTAssertEqual(plan.language, .english)
        XCTAssertEqual(plan.preset(.rice).whistles, 2)
        XCTAssertEqual(plan.presets.count, CookerPreset.Dish.allCases.count, "missing dishes are filled in")
        XCTAssertEqual(plan.noWhistleMinutes, 15)
        XCTAssertTrue(plan.ringAgain)
        XCTAssertTrue(plan.firstWhistleAlert)
    }

    @MainActor
    func testControllerSavesPlanChanges() {
        let controller = CookerController(defaults: defaults)
        controller.plan.choose(.potatoes)
        XCTAssertEqual(CookerPlanStore.load(from: defaults).dish, .potatoes)
        XCTAssertEqual(CookerController(defaults: defaults).plan.dish, .potatoes)
    }

    // MARK: Voices

    func testLanguageFallsBackToEnglishWithoutAVoice() {
        XCTAssertEqual(CookerLanguage.hindi.effective(installed: ["hi-IN", "en-US"]), .hindi)
        XCTAssertEqual(CookerLanguage.nepali.effective(installed: ["hi-IN", "en-US"]), .english)
        XCTAssertEqual(CookerLanguage.nepali.effective(installed: ["ne-NP"]), .nepali)
        XCTAssertEqual(CookerLanguage.english.effective(installed: []), .english)
    }
}
