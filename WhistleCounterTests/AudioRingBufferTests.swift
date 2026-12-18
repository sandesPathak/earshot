import AVFoundation
import XCTest
@testable import WhistleCounter

final class AudioRingBufferTests: XCTestCase {
    private func ramp(_ range: Range<Int>) -> [Float] { range.map(Float.init) }

    func testEmptyBufferReturnsNothing() {
        let ring = AudioRingBuffer(capacity: 10)
        XCTAssertEqual(ring.written, 0)
        XCTAssertEqual(ring.samples(from: 0, to: 5), [])
    }

    func testPartlyFilledReturnsWhatWasWritten() {
        var ring = AudioRingBuffer(capacity: 10)
        ring.append(ramp(0..<4))
        XCTAssertEqual(ring.samples(from: 0, to: 4), ramp(0..<4))
        XCTAssertEqual(ring.samples(from: 1, to: 3), [1, 2])
    }

    func testWrapsAroundAndKeepsTheNewest() {
        var ring = AudioRingBuffer(capacity: 10)
        ring.append(ramp(0..<7))
        ring.append(ramp(7..<15))   // wraps: holds 5...14
        XCTAssertEqual(ring.written, 15)
        XCTAssertEqual(ring.oldestAvailable, 5)
        XCTAssertEqual(ring.samples(from: 5, to: 15), ramp(5..<15))
    }

    func testRangeIsTrimmedToWhatIsHeld() {
        var ring = AudioRingBuffer(capacity: 10)
        ring.append(ramp(0..<15))
        // Asked for 2...19: 2-4 were overwritten and 15-19 haven't happened yet.
        XCTAssertEqual(ring.samples(from: 2, to: 20), ramp(5..<15))
        XCTAssertEqual(ring.samples(from: 0, to: 3), [], "entirely overwritten")
        XCTAssertEqual(ring.samples(from: 20, to: 30), [], "entirely in the future")
        XCTAssertEqual(ring.samples(from: 8, to: 8), [], "empty range")
    }

    func testOneWriteLongerThanCapacityKeepsItsTail() {
        var ring = AudioRingBuffer(capacity: 4)
        ring.append(ramp(0..<11))
        XCTAssertEqual(ring.written, 11)
        XCTAssertEqual(ring.samples(from: 0, to: 11), ramp(7..<11))
    }

    func testExactlyFullBufferHoldsEverySample() {
        var ring = AudioRingBuffer(capacity: 8)
        ring.append(ramp(0..<8))
        XCTAssertEqual(ring.samples(from: 0, to: 8), ramp(0..<8))
        ring.append([8])
        XCTAssertEqual(ring.samples(from: 0, to: 9), ramp(1..<9))
    }

    /// The clip window: 4 s before the mark to 6 s after, from a 12 s buffer.
    func testClipWindowAroundAMark() {
        let rate = 10   // samples per second, to keep the numbers small
        var ring = AudioRingBuffer(capacity: 12 * rate)
        ring.append(ramp(0..<(20 * rate)))      // 20 s in
        let mark = ring.written                 // the sound is recognised now
        ring.append(ramp((20 * rate)..<(26 * rate)))   // 6 s later
        let clip = ring.samples(from: mark - Int64(4 * rate), to: mark + Int64(6 * rate))
        XCTAssertEqual(clip.count, 10 * rate)
        XCTAssertEqual(clip.first, Float(16 * rate))
        XCTAssertEqual(clip.last, Float(26 * rate - 1))
    }

    // MARK: ClipTap

    private func buffer(_ samples: [Float], rate: Double) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (i, sample) in samples.enumerated() { buffer.floatChannelData![0][i] = sample }
        return buffer
    }

    func testTapHoldsNothingWhileOff() {
        let tap = ClipTap()
        tap.append(buffer(ramp(0..<100), rate: 100))
        let done = expectation(description: "capture")
        tap.capture(before: 0.5, after: 0) { samples, _ in
            XCTAssertTrue(samples.isEmpty)
            done.fulfill()
        }
        wait(for: [done], timeout: 1)
    }

    func testTapCapturesAudioBeforeAndAfterTheMark() {
        let tap = ClipTap()
        tap.setEnabled(true)
        tap.append(buffer(ramp(0..<100), rate: 100))   // 1 s before the mark
        let done = expectation(description: "capture")
        tap.capture(before: 0.5, after: 0.2) { samples, rate in
            XCTAssertEqual(rate, 100)
            XCTAssertEqual(samples, self.ramp(50..<120))
            done.fulfill()
        }
        tap.append(buffer(ramp(100..<150), rate: 100))  // arrives during the wait
        wait(for: [done], timeout: 2)
    }

    func testTurningTheTapOffDropsTheAudio() {
        let tap = ClipTap()
        tap.setEnabled(true)
        tap.append(buffer(ramp(0..<100), rate: 100))
        tap.setEnabled(false)
        tap.setEnabled(true)
        let done = expectation(description: "capture")
        tap.capture(before: 1, after: 0) { samples, _ in
            XCTAssertTrue(samples.isEmpty, "a fresh ring after turning clips off and on")
            done.fulfill()
        }
        wait(for: [done], timeout: 1)
    }
}
