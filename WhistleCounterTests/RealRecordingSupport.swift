import AVFoundation
import XCTest
@testable import WhistleCounter

/// One clip from TestSounds/real/manifest.json and what Earshot should make of it.
struct RealClip: Decodable {
    let file: String
    let category: String
    let note: String
    let minWhistles: Int
    let maxWhistles: Int
    /// At least one of these Earshot sound IDs should be listed. Empty: nothing in particular.
    let expectAny: [String]
    /// None of these sound IDs may be listed.
    let forbid: [String]
    /// Quiet added before the clip, for clips cut mid-sound: the phone would already have been
    /// listening when the sound started.
    var padStartSeconds: Double?
    /// Checks that real data shows are beyond Earshot today, with the reason. Keys: "whistles",
    /// "expect", "forbid". They are reported but don't fail the suite.
    var knownHard: [String: String]?

    static func loadAll() throws -> [RealClip] {
        let data = try Data(contentsOf: RealClip.folder.appendingPathComponent("manifest.json"))
        return try JSONDecoder().decode([RealClip].self, from: data)
    }

    static var folder: URL {
        Bundle(for: RealRecordingProbe.self).url(forResource: "TestSounds", withExtension: nil)!
            .appendingPathComponent("real")
    }
}

/// What Earshot made of one clip.
struct RealClipResult {
    let clip: RealClip
    /// Whistles counted by WhistleDetector fed directly, frame by frame.
    let whistles: Int
    /// Whistles AudioPipeline reported while streaming (the same detector, the mic's path).
    let pipelineWhistles: Int
    /// Sound IDs SurroundingsLog listed from the classifier's results.
    let listed: Set<String>
    /// The classifier's three surest labels over the whole clip, for reading failures.
    let topLabels: [(label: String, confidence: Double)]

    var whistlesPass: Bool { (clip.minWhistles...clip.maxWhistles).contains(whistles) }
    var expectPass: Bool { clip.expectAny.isEmpty || !listed.isDisjoint(with: clip.expectAny) }
    var forbiddenHeard: [String] { clip.forbid.filter(listed.contains).sorted() }
    var forbidPass: Bool { forbiddenHeard.isEmpty }
    var passes: Bool { whistlesPass && expectPass && forbidPass }
}

/// Anchor class for finding the test bundle.
final class RealRecordingProbe {
    private static let sampleRate = 44_100.0

    /// Quiet added after every clip: on the phone listening carries on after a sound stops, so a
    /// short doorbell still lands in several of the classifier's overlapping 3 s windows.
    static let tailSeconds = 2.25

    /// Mono float samples with any requested quiet in front and the listening tail after.
    static func samples(for clip: RealClip) throws -> [Float] {
        let file = try AVAudioFile(forReading: RealClip.folder.appendingPathComponent(clip.file))
        precondition(file.processingFormat.sampleRate == sampleRate, "\(clip.file): expected 44.1 kHz")
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let audio = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        return roomQuiet(seconds: clip.padStartSeconds ?? 0) + audio + roomQuiet(seconds: tailSeconds)
    }

    /// Very low noise rather than digital silence, like a quiet room. Seeded so runs repeat exactly.
    private static func roomQuiet(seconds: Double) -> [Float] {
        var state: UInt32 = 12345
        return (0..<Int(seconds * sampleRate)).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return (Float(state >> 8) / Float(1 << 24) - 0.5) * 0.001
        }
    }

    /// The same path WhistleDetectorTests use: 2048-point FFT, 1024-sample hop.
    static func countWhistles(_ audio: [Float]) -> Int {
        let analyzer = SpectrumAnalyzer(fftSize: 2048)
        let detector = WhistleDetector()
        let hop = 1024
        let dt = Double(hop) / sampleRate
        var count = 0
        var start = 0
        while start + 2048 <= audio.count {
            let frame = analyzer.analyze(audio[start..<start + 2048], sampleRate: sampleRate, band: AudioPipeline.whistleBand)
            if detector.process(frame, dt: dt) { count += 1 }
            start += hop
        }
        return count
    }

    /// Collects what the pipeline reports. A class, because the callbacks and the waiting loop share it.
    @MainActor
    private final class Collector {
        var log = SurroundingsLog()
        var results = 0
        var whistles = 0
        var peaks: [String: Double] = [:]
        private let start = Date(timeIntervalSince1970: 2_000_000)

        func take(_ confidences: [String: Double]) {
            // The engine feeds each result as it lands; results come every 0.75 s of audio.
            log.feed(confidences, source: .unknown, at: start.addingTimeInterval(Double(results) * 0.75))
            results += 1
            peaks.merge(confidences, uniquingKeysWith: max)
        }
    }

    /// Streams the clip through AudioPipeline in tap-sized buffers, like StreamingClassifierTests,
    /// and feeds every classifier result to a SurroundingsLog, as the engine does.
    @MainActor
    static func run(_ clip: RealClip) async throws -> RealClipResult {
        let audio = try samples(for: clip)
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let pipeline = AudioPipeline()
        let collector = Collector()
        pipeline.onWhistle = { collector.whistles += 1 }
        pipeline.onSounds = { collector.take($0) }
        try pipeline.prepare(format: format)

        let chunk = 4800
        var position = 0
        while position < audio.count {
            let count = min(chunk, audio.count - position)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk))!
            buffer.frameLength = AVAudioFrameCount(count)
            audio.withUnsafeBufferPointer { source in
                buffer.floatChannelData![0].update(from: source.baseAddress! + position, count: count)
            }
            pipeline.ingest(buffer, at: AVAudioTime(sampleTime: AVAudioFramePosition(position), atRate: sampleRate))
            position += count
        }
        await waitForResults(collector, seconds: Double(audio.count) / sampleRate)

        let top = collector.peaks.sorted { $0.value > $1.value }.prefix(3).map { (label: $0.key, confidence: $0.value) }
        return RealClipResult(clip: clip, whistles: countWhistles(audio), pipelineWhistles: collector.whistles,
                              listed: Set(collector.log.entries.map(\.soundID)), topLabels: Array(top))
    }

    /// Results land on the main actor after the audio queue drains. Waits until about as many
    /// as the clip length allows have arrived and no more are coming.
    @MainActor
    private static func waitForResults(_ collector: Collector, seconds: Double) async {
        let expected = seconds >= 3 ? Int((seconds - 3) / 0.75) + 1 : 0
        var last = -1
        var steadyTicks = 0
        for _ in 0..<200 {
            try? await Task.sleep(for: .milliseconds(50))
            steadyTicks = collector.results == last ? steadyTicks + 1 : 0
            last = collector.results
            if collector.results >= expected - 1 && steadyTicks >= 6 { return }
        }
    }
}

/// The printed results table and per-category accuracy.
enum RealRecordingReport {
    static func table(_ results: [RealClipResult]) -> String {
        var lines = [pad("file", 34) + pad("expected", 30) + pad("got", 44) + "result"]
        for result in results {
            let clip = result.clip
            let whistleRange = clip.minWhistles == clip.maxWhistles ? "\(clip.minWhistles)" : "\(clip.minWhistles)-\(clip.maxWhistles)"
            let expected = "w=\(whistleRange) " + (clip.expectAny.isEmpty ? "-" : clip.expectAny.joined(separator: "|"))
            let listed = result.listed.sorted().joined(separator: ",")
            let got = "w=\(result.whistles)/\(result.pipelineWhistles) [\(listed)]"
            lines.append(pad(clip.file.replacingOccurrences(of: ".wav", with: ""), 34) + pad(expected, 30)
                         + pad(got, 44) + verdict(result))
        }
        return lines.joined(separator: "\n")
    }

    static func verdict(_ result: RealClipResult) -> String {
        if result.passes { return "PASS" }
        var problems: [String] = []
        let hard = result.clip.knownHard ?? [:]
        if !result.whistlesPass { problems.append("whistles" + (hard["whistles"] != nil ? "(known)" : "")) }
        if !result.expectPass { problems.append("missed" + (hard["expect"] != nil ? "(known)" : "")) }
        if !result.forbidPass {
            problems.append("false " + result.forbiddenHeard.joined(separator: ",") + (hard["forbid"] != nil ? "(known)" : ""))
        }
        let top = result.topLabels.map { "\($0.label) \(Int($0.confidence * 100))" }.joined(separator: ", ")
        return "FAIL: " + problems.joined(separator: "; ") + "  (top: \(top))"
    }

    static func categories(_ results: [RealClipResult]) -> String {
        var order: [String] = []
        var tally: [String: (pass: Int, total: Int)] = [:]
        for result in results {
            if tally[result.clip.category] == nil { order.append(result.clip.category) }
            let current = tally[result.clip.category] ?? (0, 0)
            tally[result.clip.category] = (current.pass + (result.passes ? 1 : 0), current.total + 1)
        }
        let passed = results.filter(\.passes).count
        return order.map { "\(pad($0, 16)) \(tally[$0]!.pass)/\(tally[$0]!.total)" }.joined(separator: "\n")
            + "\n\(pad("all clips", 16)) \(passed)/\(results.count)"
    }

    private static func pad(_ text: String, _ width: Int) -> String {
        text.count >= width ? text + " " : text + String(repeating: " ", count: width - text.count)
    }
}
