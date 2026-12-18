import AVFoundation
import SoundAnalysis
import XCTest
@testable import WhistleCounter

/// Runs every clip in TestSounds/ (see Tools/make_test_sounds.swift) through the same
/// detector and classifier the app uses, and checks the whistle count against manifest.json.
final class SoundLibraryTests: XCTestCase {
    private struct Clip: Decodable {
        let file: String
        let whistles: Int
        let note: String
    }

    private var libraryURL: URL {
        Bundle(for: Self.self).url(forResource: "TestSounds", withExtension: nil)!
    }

    func testEveryClipCountsExpectedWhistles() throws {
        let manifest = try JSONDecoder().decode([Clip].self,
                                                from: Data(contentsOf: libraryURL.appendingPathComponent("manifest.json")))
        var failures: [String] = []
        for clip in manifest {
            let url = libraryURL.appendingPathComponent(clip.file)
            let counted = try countWhistles(in: url)
            let heard = try classify(url)
            let ok = counted == clip.whistles
            print("REPORT|\(ok ? "PASS" : "FAIL")|\(clip.file)|expected \(clip.whistles)|counted \(counted)|heard: \(heard)")
            if !ok { failures.append("\(clip.file): expected \(clip.whistles), counted \(counted)") }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    private func readSamples(_ url: URL) throws -> (samples: [Float], sampleRate: Double) {
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        return (samples, file.processingFormat.sampleRate)
    }

    private func countWhistles(in url: URL) throws -> Int {
        let (samples, sampleRate) = try readSamples(url)
        let analyzer = SpectrumAnalyzer(fftSize: 2048)
        let detector = WhistleDetector()
        let hop = 1024
        var count = 0
        var start = 0
        while start + 2048 <= samples.count {
            let frame = analyzer.analyze(samples[start..<start + 2048], sampleRate: sampleRate,
                                         band: AudioPipeline.whistleBand)
            if detector.process(frame, dt: Double(hop) / sampleRate) { count += 1 }
            start += hop
        }
        return count
    }

    /// Apple's classifier over the whole clip: each label's best confidence, top 3.
    private func classify(_ url: URL) throws -> String {
        final class Collector: NSObject, SNResultsObserving {
            var best: [String: Double] = [:]
            func request(_ request: SNRequest, didProduce result: SNResult) {
                guard let result = result as? SNClassificationResult else { return }
                for c in result.classifications where c.confidence > (best[c.identifier] ?? 0) {
                    best[c.identifier] = c.confidence
                }
            }
        }
        let collector = Collector()
        let analyzer = try SNAudioFileAnalyzer(url: url)
        try analyzer.add(SNClassifySoundRequest(classifierIdentifier: .version1), withObserver: collector)
        analyzer.analyze()
        return collector.best
            .filter { $0.value >= 0.3 }
            .sorted { $0.value > $1.value }
            .prefix(3)
            .map { "\($0.key) \(Int($0.value * 100))%" }
            .joined(separator: ", ")
    }
}
