import XCTest
@testable import WhistleCounter

/// The veto must never drop a real cooker whistle. The generated clips in TestSounds/ (whistles,
/// a three-whistle session, voices, a smoke alarm) go through the detector, the recognizer and
/// the veto, as on the phone, and must still count what manifest.json says.
@MainActor
final class WhistleVetoRecordingTests: XCTestCase {
    private struct Clip: Decodable {
        let file: String
        let whistles: Int
    }

    func testGeneratedClipsCountTheSameAfterTheVeto() async throws {
        let folder = Bundle(for: Self.self).url(forResource: "TestSounds", withExtension: nil)!
        let clips = try JSONDecoder().decode([Clip].self, from: Data(contentsOf: folder.appendingPathComponent("manifest.json")))
        XCTAssertFalse(clips.isEmpty)
        for clip in clips {
            let (audio, rate) = try RealRecordingProbe.samples(at: folder.appendingPathComponent(clip.file))
            let times = RealRecordingProbe.whistleTimes(audio, rate: rate)
            guard !times.isEmpty else {
                XCTAssertEqual(clip.whistles, 0, clip.file)
                continue
            }
            let streamed = try await RealRecordingProbe.stream(audio, rate: rate)
            let verdicts = RealRecordingProbe.verdicts(whistleTimes: times, results: streamed.results)
            XCTAssertEqual(verdicts.count, times.count, "\(clip.file): one verdict per whistle")
            XCTAssertEqual(verdicts.filter { if case .count = $0 { true } else { false } }.count, clip.whistles,
                           "\(clip.file): \(verdicts)")
        }
    }

    /// Real cooker clips keep every whistle the detector found.
    func testRealCookerWhistlesAreNeverVetoed() async throws {
        for clip in try RealClip.loadAll() where clip.category.hasPrefix("cooker") {
            let result = try await RealRecordingProbe.run(clip)
            XCTAssertEqual(result.ignoredBecause, [], clip.file)
            XCTAssertEqual(result.counted, result.whistles, clip.file)
        }
    }
}
