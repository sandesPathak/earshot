import AVFoundation
import XCTest
@testable import WhistleCounter

/// Streams a clip through AudioPipeline in tap-sized buffers, the same path the microphone
/// uses on the phone, and checks the classifier keeps reporting the whole way through.
@MainActor
final class StreamingClassifierTests: XCTestCase {
    func testClassifierKeepsRunningAndHearsThePhone() async throws {
        let url = Bundle(for: Self.self).url(forResource: "TestSounds", withExtension: nil)!
            .appendingPathComponent("phone_ring.wav")
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let pipeline = AudioPipeline()
        var results = 0
        var bestPhone = 0.0
        pipeline.onSounds = { confidences in
            results += 1
            bestPhone = max(bestPhone, confidences["telephone_bell_ringing"] ?? 0, confidences["telephone"] ?? 0)
        }
        try pipeline.prepare(format: format)

        // 4800-frame buffers like the phone's tap; the same buffer object is reused,
        // just as AVAudioEngine does.
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        var position: AVAudioFramePosition = 0
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: 4800)
            pipeline.ingest(buffer, at: AVAudioTime(sampleTime: position, atRate: format.sampleRate))
            position += AVAudioFramePosition(buffer.frameLength)
        }
        let seconds = Double(file.length) / format.sampleRate
        // A 3 s window that moves 0.75 s at a time: the first answer after 3 s, then one every 0.75 s.
        let expected = (seconds - 3) / 0.75 + 1
        // Results arrive on the main actor; give them time to land.
        for _ in 0..<50 where Double(results) < expected - 1 { try await Task.sleep(for: .milliseconds(100)) }

        XCTAssertGreaterThanOrEqual(Double(results), expected - 1, "classifier should report every 0.75 s")
        XCTAssertGreaterThan(bestPhone, 0.6, "should recognise the phone ringing")
    }
}
