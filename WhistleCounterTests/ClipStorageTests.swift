import AVFoundation
import XCTest
@testable import WhistleCounter

final class ClipPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private let day: TimeInterval = 86_400

    private func clip(_ age: TimeInterval, bytes: Int = 1_000) -> ClipInfo {
        ClipInfo(id: UUID(), soundID: "dog", happeningID: nil, at: now.addingTimeInterval(-age), bytes: bytes)
    }

    func testOneClipPerSoundPerMinute() {
        let policy = ClipPolicy()
        XCTAssertTrue(policy.shouldCapture("dog", at: now, lastCaptured: [:]))
        let last = ["dog": now.addingTimeInterval(-59)]
        XCTAssertFalse(policy.shouldCapture("dog", at: now, lastCaptured: last))
        XCTAssertTrue(policy.shouldCapture("baby", at: now, lastCaptured: last), "other sounds aren't limited")
        XCTAssertTrue(policy.shouldCapture("dog", at: now, lastCaptured: ["dog": now.addingTimeInterval(-60)]))
    }

    func testDeletesClipsOlderThanTheRetention() {
        let fresh = clip(6 * day), justIn = clip(7 * day), old = clip(7 * day + 1)
        let doomed = ClipPolicy().clipsToDelete([fresh, justIn, old], now: now, retentionDays: 7)
        XCTAssertEqual(doomed, [old])
        XCTAssertEqual(ClipPolicy().clipsToDelete([fresh, old], now: now, retentionDays: 1), [fresh, old])
        XCTAssertEqual(ClipPolicy().clipsToDelete([fresh, old], now: now, retentionDays: 30), [])
    }

    func testCountCapDropsTheOldest() {
        var policy = ClipPolicy()
        policy.maxClips = 3
        let clips = (0..<5).map { clip(Double($0) * 60) }   // clips[4] is oldest
        XCTAssertEqual(policy.clipsToDelete(Array(clips.prefix(3)), now: now, retentionDays: 7), [], "at the cap")
        XCTAssertEqual(Set(policy.clipsToDelete(clips, now: now, retentionDays: 7).map(\.id)), [clips[3].id, clips[4].id])
    }

    func testSizeCapDropsTheOldest() {
        var policy = ClipPolicy()
        policy.maxBytes = 2_500
        let clips = (0..<3).map { clip(Double($0) * 60, bytes: 1_000) }
        XCTAssertEqual(policy.clipsToDelete(clips, now: now, retentionDays: 7), [clips[2]])
    }

    func testNothingToDeleteForNoClips() {
        XCTAssertEqual(ClipPolicy().clipsToDelete([], now: now, retentionDays: 7), [])
    }
}

@MainActor
final class ClipLibraryTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private let suite = "ClipLibraryTests"

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }

    private func library() -> ClipLibrary { ClipLibrary(directory: directory, defaults: defaults) }

    /// A clip with a real (dummy) file, as if just recorded.
    private func addClip(to library: ClipLibrary, at date: Date, soundID: String = "dog",
                         happening: UUID? = nil) -> ClipInfo {
        let clip = ClipInfo(id: UUID(), soundID: soundID, happeningID: happening, at: date, bytes: 100)
        FileManager.default.createFile(atPath: library.url(for: clip).path, contents: Data(count: 100))
        library.add(clip)
        return clip
    }

    func testOffByDefaultAndKeptForSevenDays() {
        let library = library()
        XCTAssertFalse(library.isEnabled)
        XCTAssertEqual(library.retentionDays, 7)
        XCTAssertFalse(library.reserveCapture(of: "dog", at: Date()), "nothing is captured while off")
        XCTAssertEqual(library.storageLine, "No clips saved")
    }

    func testSettingsAreRemembered() {
        let first = library()
        first.isEnabled = true
        first.retentionDays = 30
        let second = library()
        XCTAssertTrue(second.isEnabled)
        XCTAssertEqual(second.retentionDays, 30)
    }

    func testReserveCaptureLimitsEachSoundToOncePerMinute() {
        let library = library()
        library.isEnabled = true
        let now = Date()
        XCTAssertTrue(library.reserveCapture(of: "dog", at: now))
        XCTAssertFalse(library.reserveCapture(of: "dog", at: now.addingTimeInterval(30)))
        XCTAssertTrue(library.reserveCapture(of: "baby", at: now.addingTimeInterval(30)))
        XCTAssertTrue(library.reserveCapture(of: "dog", at: now.addingTimeInterval(61)))
    }

    func testCleanUpDeletesExpiredFilesAndKeepsTheRest() {
        let library = library()
        let old = addClip(to: library, at: Date().addingTimeInterval(-8 * 86_400))
        let recent = addClip(to: library, at: Date())
        // add() already cleaned up: the 8-day-old clip is gone from the list and the disk.
        XCTAssertEqual(library.clips.map(\.id), [recent.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.url(for: old).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.url(for: recent).path))

        library.cleanUp(now: Date().addingTimeInterval(8 * 86_400))
        XCTAssertTrue(library.clips.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.url(for: recent).path))
    }

    func testShorterRetentionDeletesStraightAway() {
        let library = library()
        _ = addClip(to: library, at: Date().addingTimeInterval(-3 * 86_400))
        XCTAssertEqual(library.clips.count, 1)
        library.retentionDays = 1
        XCTAssertTrue(library.clips.isEmpty)
    }

    func testDeleteAllRemovesEveryFile() {
        let library = library()
        for _ in 0..<3 { _ = addClip(to: library, at: Date()) }
        XCTAssertEqual(library.storageLine.hasPrefix("3 clips"), true)
        library.deleteAll()
        XCTAssertTrue(library.clips.isEmpty)
        let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(files?.filter { $0.hasSuffix(".m4a") }, [])
    }

    func testIndexSurvivesARelaunchAndDropsMissingFiles() {
        let first = library()
        let kept = addClip(to: first, at: Date())
        let lost = addClip(to: first, at: Date())
        try? FileManager.default.removeItem(at: first.url(for: lost))
        let stray = directory.appendingPathComponent("\(UUID().uuidString).m4a")
        FileManager.default.createFile(atPath: stray.path, contents: Data(count: 10))

        let second = library()
        XCTAssertEqual(second.clips.map(\.id), [kept.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stray.path), "files not in the index are removed at launch")
    }

    func testAddIgnoresAClipWhoseFileIsGone() {
        let library = library()
        library.add(ClipInfo(id: UUID(), soundID: "dog", happeningID: nil, at: Date(), bytes: 10))
        XCTAssertTrue(library.clips.isEmpty)
    }

    func testClipsAreFoundByTheirTimelineRow() {
        let library = library()
        let row = UUID()
        let first = addClip(to: library, at: Date().addingTimeInterval(-120), happening: row)
        _ = addClip(to: library, at: Date(), happening: row)
        XCTAssertEqual(library.clip(forHappening: row)?.id, first.id, "a row's first clip")
        XCTAssertEqual(library.clipIDsByHappening, [row: first.id])
        XCTAssertNil(library.clip(id: UUID()))
    }

    func testClipsAreLeftOutOfBackups() throws {
        _ = library()
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testEncoderWritesAPlayableAACFile() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let rate = 48_000.0
        let samples = (0..<Int(rate * 2)).map { Float(sin(2 * .pi * 440 * Double($0) / rate)) * 0.5 }
        let clip = ClipLibrary.encode(samples, sampleRate: rate, soundID: "dog", happeningID: nil,
                                      at: Date(), into: directory)
        let saved = try XCTUnwrap(clip)
        let url = directory.appendingPathComponent(saved.fileName)
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(Double(file.length) / file.fileFormat.sampleRate, 2, accuracy: 0.1)
        XCTAssertEqual(file.fileFormat.channelCount, 1)
        XCTAssertGreaterThan(saved.bytes, 1_000)
        // About 8 KB of audio at 32 kbps, plus the ~60 KB AVAudioFile leaves free in the header.
        XCTAssertLessThan(saved.bytes, 90_000)
        XCTAssertNotNil(try? AVAudioPlayer(contentsOf: url))
    }

    func testEncoderRefusesNoAudio() {
        XCTAssertNil(ClipLibrary.encode([], sampleRate: 48_000, soundID: "dog", happeningID: nil,
                                        at: Date(), into: directory))
    }
}
