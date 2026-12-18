import XCTest
@testable import WhistleCounter

final class CookerPhrasesTests: XCTestCase {
    private func say(_ count: Int, of target: Int, timer: Int = 0, _ language: CookerLanguage) -> String {
        CookerPhrases.count(count, target: target, lowFlameMinutes: timer, in: language)
    }

    func testEnglish() {
        XCTAssertEqual(say(1, of: 3, .english), "One whistle. Two more to go.")
        XCTAssertEqual(say(2, of: 4, .english), "Two whistles. Two more to go.")
        XCTAssertEqual(say(3, of: 4, .english), "Three whistles. One more to go.")
        XCTAssertEqual(say(4, of: 4, .english), "Four whistles. That's the last one. Turn off the stove.")
        XCTAssertEqual(say(6, of: 6, timer: 10, .english),
                       "Six whistles. That's the last one. Lower the flame for 10 minutes.")
        XCTAssertEqual(say(5, of: 4, .english), "Five whistles. It's still whistling. Check the stove.")
        XCTAssertEqual(say(12, of: 14, .english), "12 whistles. Two more to go.")
        XCTAssertEqual(CookerPhrases.timerDone(in: .english), "Timer done. Turn off the stove.")
    }

    func testHindi() {
        XCTAssertEqual(say(1, of: 3, .hindi), "एक सीटी हो गई। दो और बाकी।")
        XCTAssertEqual(say(2, of: 4, .hindi), "दो सीटियाँ हो गईं। दो और बाकी।")
        XCTAssertEqual(say(4, of: 4, .hindi), "चार सीटियाँ हो गईं। यह आखिरी सीटी है। गैस बंद कर दीजिए।")
        XCTAssertEqual(say(6, of: 6, timer: 10, .hindi),
                       "छह सीटियाँ हो गईं। यह आखिरी सीटी है। आँच धीमी करके 10 मिनट पकाइए।")
        XCTAssertEqual(say(5, of: 4, .hindi), "पाँच सीटियाँ हो गईं। अभी भी सीटी बज रही है। गैस देखिए।")
        XCTAssertEqual(CookerPhrases.timerDone(in: .hindi), "टाइमर पूरा हुआ। गैस बंद कर दीजिए।")
    }

    func testNepali() {
        XCTAssertEqual(say(1, of: 3, .nepali), "एक सिटी लाग्यो। अझै दुई वटा बाँकी छ।")
        XCTAssertEqual(say(3, of: 4, .nepali), "तीन सिटी लाग्यो। अझै एक वटा बाँकी छ।")
        XCTAssertEqual(say(4, of: 4, .nepali), "चार सिटी लाग्यो। यो अन्तिम सिटी हो। चुलो बन्द गर्नुहोस्।")
        XCTAssertEqual(say(7, of: 7, timer: 15, .nepali),
                       "सात सिटी लाग्यो। यो अन्तिम सिटी हो। आगो कम गरेर 15 मिनेट पकाउनुहोस्।")
        XCTAssertEqual(say(8, of: 7, .nepali), "आठ सिटी लाग्यो। अझै सिटी लागिरहेको छ। चुलो हेर्नुहोस्।")
        XCTAssertEqual(CookerPhrases.timerDone(in: .nepali), "टाइमर सकियो। चुलो बन्द गर्नुहोस्।")
    }

    func testEveryLanguageHasASample() {
        for language in CookerLanguage.allCases {
            XCTAssertFalse(CookerPhrases.sample(in: language).isEmpty)
        }
    }
}
