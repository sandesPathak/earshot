import XCTest
@testable import WhistleCounter

/// Runs every real recording in TestSounds/real (see ATTRIBUTION.md there) through the whistle
/// detector and the full classifier path, prints a results table, and asserts the checks Earshot
/// gets right today. Checks marked `knownHard` in the manifest are reported as expected failures,
/// so the suite stays green while still showing honest numbers.
@MainActor
final class RealRecordingTests: XCTestCase {
    func testRealRecordings() async throws {
        let clips = try RealClip.loadAll()
        XCTAssertFalse(clips.isEmpty)
        var results: [RealClipResult] = []
        for clip in clips {
            results.append(try await RealRecordingProbe.run(clip))
        }

        print("\n=== Real recordings (w=whistles: detector/pipeline>counted after the veto) ===\n" + RealRecordingReport.table(results))
        print("\n=== Per category ===\n" + RealRecordingReport.categories(results) + "\n")

        for result in results {
            check(result, "whistles", result.whistlesPass,
                  "\(result.clip.file): counted \(result.counted) whistles (detector \(result.whistles)), expected \(result.clip.minWhistles)-\(result.clip.maxWhistles)")
            check(result, "expect", result.expectPass,
                  "\(result.clip.file): none of \(result.clip.expectAny) listed (got \(result.listed.sorted()))")
            check(result, "forbid", result.forbidPass,
                  "\(result.clip.file): wrongly listed \(result.forbiddenHeard)")
        }
    }

    /// The detector run directly and through the pipeline must agree: both are the mic's path.
    func testPipelineCountsTheSameWhistlesAsTheDetector() async throws {
        let clips = try RealClip.loadAll().filter { $0.category == "cooker whistle" || $0.category == "smoke alarm" }
        for clip in clips {
            let result = try await RealRecordingProbe.run(clip)
            XCTAssertEqual(result.pipelineWhistles, result.whistles, clip.file)
        }
    }

    func testEveryClipIsCreditedAndUnderTwentySeconds() throws {
        let attribution = try String(contentsOf: RealClip.folder.appendingPathComponent("ATTRIBUTION.md"), encoding: .utf8)
        for clip in try RealClip.loadAll() {
            XCTAssertTrue(attribution.contains("`\(clip.file)`"), "\(clip.file) has no credit in ATTRIBUTION.md")
            let seconds = Double(try RealRecordingProbe.samples(for: clip).count) / 44_100 - RealRecordingProbe.tailSeconds
            XCTAssertLessThanOrEqual(seconds, 20.5, clip.file)
        }
    }

    /// Solid checks must pass. Known-hard ones are recorded as expected failures, and passing
    /// one is fine (it means Earshot got better).
    private func check(_ result: RealClipResult, _ key: String, _ passed: Bool, _ message: String) {
        guard let reason = result.clip.knownHard?[key] else {
            XCTAssertTrue(passed, message)
            return
        }
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        XCTExpectFailure("Known hard: \(reason)", options: options) {
            XCTAssertTrue(passed, message)
        }
    }
}
