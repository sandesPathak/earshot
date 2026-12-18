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
    /// What the app's whistle veto made of the detector's whistles.
    let verdicts: [WhistleVerdict]
    /// Sound IDs SurroundingsLog listed from the classifier's results.
    let listed: Set<String>
    /// The classifier's three surest labels over the whole clip, for reading failures.
    let topLabels: [(label: String, confidence: Double)]

    /// Whistles the app counts: the detector's, less the ones the recognizer vetoed.
    var counted: Int { verdicts.filter { if case .count = $0 { true } else { false } }.count }
    var ignoredBecause: [String] {
        verdicts.compactMap { if case let .ignore(_, because) = $0 { because } else { nil } }
    }
    var whistlesPass: Bool { (clip.minWhistles...clip.maxWhistles).contains(counted) }
    var expectPass: Bool { clip.expectAny.isEmpty || !listed.isDisjoint(with: clip.expectAny) }
    var forbiddenHeard: [String] { clip.forbid.filter(listed.contains).sorted() }
    var forbidPass: Bool { forbiddenHeard.isEmpty }
    var passes: Bool { whistlesPass && expectPass && forbidPass }
}

/// Anchor class for finding the test bundle.
final class RealRecordingProbe {
    static let sampleRate = 44_100.0

    /// Quiet added after every clip: on the phone listening carries on after a sound stops, so a
    /// short doorbell still lands in several of the classifier's overlapping 3 s windows.
    static let tailSeconds = 2.25

    /// Mono float samples with any requested quiet in front and the listening tail after.
    static func samples(for clip: RealClip) throws -> [Float] {
        let loaded = try samples(at: RealClip.folder.appendingPathComponent(clip.file), padStart: clip.padStartSeconds ?? 0)
        precondition(loaded.rate == sampleRate, "\(clip.file): expected 44.1 kHz")
        return loaded.audio
    }

    /// Any mono clip, at its own sample rate, with quiet in front and the listening tail after.
    static func samples(at url: URL, padStart: Double = 0) throws -> (audio: [Float], rate: Double) {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let audio = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        return (roomQuiet(seconds: padStart, rate: rate) + audio + roomQuiet(seconds: tailSeconds, rate: rate), rate)
    }

    /// Very low noise rather than digital silence, like a quiet room. Seeded so runs repeat exactly.
    private static func roomQuiet(seconds: Double, rate: Double) -> [Float] {
        var state: UInt32 = 12345
        return (0..<Int(seconds * rate)).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return (Float(state >> 8) / Float(1 << 24) - 0.5) * 0.001
        }
    }

    /// The same path WhistleDetectorTests use: 2048-point FFT, 1024-sample hop. Returns the
    /// audio time (seconds) at which each whistle was confirmed.
    static func whistleTimes(_ audio: [Float], rate: Double = sampleRate) -> [Double] {
        let analyzer = SpectrumAnalyzer(fftSize: 2048)
        let detector = WhistleDetector()
        let hop = 1024
        let dt = Double(hop) / rate
        var times: [Double] = []
        var start = 0
        while start + 2048 <= audio.count {
            let frame = analyzer.analyze(audio[start..<start + 2048], sampleRate: rate, band: AudioPipeline.whistleBand)
            if detector.process(frame, dt: dt) { times.append(Double(start + 2048) / rate) }
            start += hop
        }
        return times
    }

    /// Collects what the pipeline reports. A class, because the callbacks and the waiting loop share it.
    @MainActor
    private final class Collector {
        var results: [[String: Double]] = []
        var whistles = 0
    }

    /// What the pipeline reported for one stretch of audio.
    struct Streamed {
        /// Every classifier result in order. Result `i` covers audio from `0.75 i` to `0.75 i + 3` s.
        let results: [[String: Double]]
        /// Whistles AudioPipeline reported (the mic's path).
        let pipelineWhistles: Int

        /// The audio time at which result `i` has been heard in full: the end of its window.
        static func resultTime(_ index: Int) -> Double { Double(index) * 0.75 + 3 }
    }

    /// Streams audio through AudioPipeline in tap-sized buffers, like StreamingClassifierTests.
    @MainActor
    static func stream(_ audio: [Float], rate: Double = sampleRate) async throws -> Streamed {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let pipeline = AudioPipeline()
        let collector = Collector()
        pipeline.onWhistle = { collector.whistles += 1 }
        pipeline.onSounds = { collector.results.append($0) }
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
            pipeline.ingest(buffer, at: AVAudioTime(sampleTime: AVAudioFramePosition(position), atRate: rate))
            position += count
        }
        await waitForResults(collector, seconds: Double(audio.count) / rate)
        return Streamed(results: collector.results, pipelineWhistles: collector.whistles)
    }

    /// Runs a clip through the detector and the pipeline, and feeds every classifier result to a
    /// SurroundingsLog, as the engine does.
    @MainActor
    static func run(_ clip: RealClip) async throws -> RealClipResult {
        let audio = try samples(for: clip)
        let streamed = try await stream(audio)
        let start = Date(timeIntervalSince1970: 2_000_000)
        var log = SurroundingsLog()
        var peaks: [String: Double] = [:]
        for (index, confidences) in streamed.results.enumerated() {
            log.feed(confidences, source: .unknown, at: start.addingTimeInterval(Streamed.resultTime(index)))
            peaks.merge(confidences, uniquingKeysWith: max)
        }
        let top = peaks.sorted { $0.value > $1.value }.prefix(3).map { (label: $0.key, confidence: $0.value) }
        let whistleTimes = whistleTimes(audio)
        return RealClipResult(clip: clip, whistles: whistleTimes.count, pipelineWhistles: streamed.pipelineWhistles,
                              verdicts: verdicts(whistleTimes: whistleTimes, results: streamed.results),
                              listed: Set(log.entries.map(\.soundID)), topLabels: Array(top))
    }

    /// Replays the whistles and the recognizer's answers in the order the app gets them, through
    /// the app's WhistleVeto. Answer `i` arrives once its window has been heard.
    static func verdicts(whistleTimes: [Double], results: [[String: Double]]) -> [WhistleVerdict] {
        let start = Date(timeIntervalSince1970: 2_000_000)
        let whistles = whistleTimes.map { (time: $0, answer: nil as [String: Double]?) }
        let answers = results.enumerated().map { (time: Streamed.resultTime($0.offset), answer: Optional($0.element)) }
        // A whistle and an answer at the same moment: the answer is the next one, not the last.
        let events = (whistles + answers).sorted { $0.time != $1.time ? $0.time < $1.time : $0.answer == nil }
        var veto = WhistleVeto()
        var verdicts: [WhistleVerdict] = []
        for event in events {
            let now = start.addingTimeInterval(event.time)
            verdicts += veto.timeUp(at: now)
            if let answer = event.answer {
                verdicts += veto.answerArrived(answer, at: now)
            } else {
                verdicts += veto.whistleHeard(at: now)
            }
        }
        return verdicts + veto.timeUp(at: .distantFuture)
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
            steadyTicks = collector.results.count == last ? steadyTicks + 1 : 0
            last = collector.results.count
            if collector.results.count >= expected - 1 && steadyTicks >= 6 { return }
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
            let got = "w=\(result.whistles)/\(result.pipelineWhistles)>\(result.counted) [\(listed)]"
            lines.append(pad(clip.file.replacingOccurrences(of: ".wav", with: ""), 34) + pad(expected, 30)
                         + pad(got, 44) + verdict(result))
        }
        return lines.joined(separator: "\n")
    }

    static func verdict(_ result: RealClipResult) -> String {
        let vetoed = result.ignoredBecause.isEmpty ? "" : "  (ignored a whistle: \(result.ignoredBecause.joined(separator: ", ")))"
        if result.passes { return "PASS" + vetoed }
        var problems: [String] = []
        let hard = result.clip.knownHard ?? [:]
        if !result.whistlesPass { problems.append("whistles" + (hard["whistles"] != nil ? "(known)" : "")) }
        if !result.expectPass { problems.append("missed" + (hard["expect"] != nil ? "(known)" : "")) }
        if !result.forbidPass {
            problems.append("false " + result.forbiddenHeard.joined(separator: ",") + (hard["forbid"] != nil ? "(known)" : ""))
        }
        let top = result.topLabels.map { "\($0.label) \(Int($0.confidence * 100))" }.joined(separator: ", ")
        return "FAIL: " + problems.joined(separator: "; ") + "  (top: \(top))" + vetoed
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
