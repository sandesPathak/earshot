import UIKit
import XCTest
@testable import WhistleCounter

/// Saving taught sounds to disk, and resolving their "taught:" ids through SoundCatalog.
final class TaughtSoundStoreTests: XCTestCase {
    private var directory: URL!
    private var store: TaughtSoundStore!
    private var previousShared: TaughtSoundStore!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = TaughtSoundStore(directory: directory)
        previousShared = TaughtSoundStore.shared
        TaughtSoundStore.shared = store
    }

    override func tearDown() {
        TaughtSoundStore.shared = previousShared
        try? FileManager.default.removeItem(at: directory)
    }

    private func doorbell() -> TaughtSound {
        TaughtSound(name: "Front doorbell", symbol: "bell.fill", tint: 0x007AFF, threshold: 0.72, exampleCount: 4,
                    recognised: 4, falseMatches: 0)
    }

    private func fingerprint() -> TaughtFingerprint {
        let shapes: [Float] = (0..<80).map { Float($0) / 80 - 0.5 }
        return TaughtFingerprint(templates: [SoundTemplate(shapes: shapes, bandCount: 40),
                                             SoundTemplate(shapes: Array(shapes.reversed()), bandCount: 40)])
    }

    func testRoundTripThroughDisk() throws {
        let sound = doorbell()
        try store.save(sound, fingerprint: fingerprint())

        // A fresh store reads only what's on disk.
        let reopened = TaughtSoundStore(directory: directory)
        XCTAssertEqual(reopened.all(), [sound])
        XCTAssertEqual(reopened.fingerprint(for: sound.uuid), fingerprint())
        let model = try XCTUnwrap(reopened.models().first)
        XCTAssertEqual(model.soundID, sound.id)
        XCTAssertEqual(model.threshold, 0.72)
        XCTAssertEqual(model.templates.count, 2)
        XCTAssertEqual(model.longestTemplate, 2)
    }

    func testRenameKeepsTheFingerprint() throws {
        var sound = doorbell()
        try store.save(sound, fingerprint: fingerprint())
        sound.name = "Back door"
        try store.save(sound)
        let reopened = TaughtSoundStore(directory: directory)
        XCTAssertEqual(reopened.all().first?.name, "Back door")
        XCTAssertEqual(reopened.fingerprint(for: sound.uuid), fingerprint())
    }

    func testDeleteRemovesBothFiles() throws {
        let sound = doorbell()
        try store.save(sound, fingerprint: fingerprint())
        store.delete(sound.uuid)
        XCTAssertTrue(store.all().isEmpty)
        XCTAssertNil(store.fingerprint(for: sound.uuid))
        XCTAssertTrue(TaughtSoundStore(directory: directory).all().isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    func testSoundsWithoutAFingerprintAreNotListenedFor() throws {
        try store.save(doorbell())
        XCTAssertEqual(store.all().count, 1)
        XCTAssertTrue(store.models().isEmpty)
    }

    func testListedOldestFirst() throws {
        var first = doorbell()
        first.createdAt = Date(timeIntervalSince1970: 100)
        var second = doorbell()
        second.uuid = UUID()
        second.name = "Washing machine"
        second.createdAt = Date(timeIntervalSince1970: 200)
        try store.save(second)
        try store.save(first)
        XCTAssertEqual(store.all().map(\.name), ["Front doorbell", "Washing machine"])
    }

    func testEmptyFolderMeansNoSounds() {
        XCTAssertTrue(store.all().isEmpty)
        XCTAssertTrue(store.models().isEmpty)
        XCTAssertNil(store.sound(id: "taught:not-a-uuid"))
        XCTAssertNil(store.sound(id: "doorbell"))
    }

    func testTemplateStoresFloatsExactly() throws {
        let template = SoundTemplate(shapes: [0.1, -0.25, 1e-7, 0.333_333], bandCount: 2)
        let decoded = try JSONDecoder().decode(SoundTemplate.self, from: JSONEncoder().encode(template))
        XCTAssertEqual(decoded, template)
        XCTAssertEqual(decoded.frameCount, 2)
    }

    // MARK: SoundCatalog

    func testCatalogResolvesTaughtIDsToTheUsersNameAndIcon() throws {
        let sound = doorbell()
        try store.save(sound, fingerprint: fingerprint())
        let resolved = SoundCatalog.sound(id: sound.id)
        XCTAssertEqual(resolved.id, sound.id)
        XCTAssertEqual(resolved.name, "Front doorbell")
        XCTAssertEqual(resolved.symbol, "bell.fill")
        XCTAssertEqual(resolved.tint, 0x007AFF)
        XCTAssertTrue(resolved.isTaught)
        XCTAssertFalse(resolved.usesWhistleDetector)
        XCTAssertTrue(resolved.labels.isEmpty, "the classifier must never count it")
        XCTAssertFalse(resolved.suggestable)
    }

    func testDeletedSoundStillResolves() throws {
        let sound = doorbell()
        try store.save(sound, fingerprint: fingerprint())
        store.delete(sound.uuid)
        XCTAssertEqual(SoundCatalog.sound(id: sound.id).name, "Deleted sound")
        XCTAssertEqual(SoundCatalog.sound(id: "taught:garbage").name, "Deleted sound")
    }

    func testTrackerForTaughtSoundUsesItsName() throws {
        let sound = doorbell()
        try store.save(sound, fingerprint: fingerprint())
        let tracker = Tracker(sound: sound.catalogSound)
        XCTAssertEqual(tracker.soundID, sound.id)
        XCTAssertEqual(tracker.sound.name, "Front doorbell")
        XCTAssertEqual(tracker.mode, .everyTime)
    }

    func testOtherIDsAreUnaffected() {
        XCTAssertEqual(SoundCatalog.sound(id: "doorbell").name, "Doorbell")
        XCTAssertEqual(SoundCatalog.sound(id: "label:dog_bark").name, "Dog bark")
        XCTAssertFalse(SoundCatalog.sound(id: "doorbell").isTaught)
    }

    func testIDFormat() {
        let sound = doorbell()
        XCTAssertTrue(sound.id.hasPrefix("taught:"))
        XCTAssertEqual(TaughtSound.uuid(fromSoundID: sound.id), sound.uuid)
        XCTAssertNil(TaughtSound.uuid(fromSoundID: "label:taught"))
    }

    func testEveryColourHasASpokenName() {
        XCTAssertEqual(TaughtSound.tintNames.count, TaughtSound.tints.count)
    }

    func testEveryOfferedIconExists() {
        for symbol in TaughtSound.symbols { XCTAssertNotNil(UIImage(systemName: symbol), symbol) }
    }
}
