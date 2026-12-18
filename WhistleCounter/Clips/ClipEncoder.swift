import AVFoundation

/// Writes mono float samples to a small AAC (.m4a) file.
enum ClipEncoder {
    /// Plenty to tell crying from sneezing. A 10 s clip is about 40 KB of audio, plus about
    /// 60 KB that AVAudioFile reserves in the file header, so roughly 100 KB on disk.
    static let bitRate = 32_000

    static func write(_ samples: [Float], sampleRate: Double, to url: URL) throws {
        guard !samples.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else {
            throw CocoaError(.fileWriteUnknown)
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: bitRate,
        ]
        // The file is finished and closed when `file` goes out of scope.
        let file = try AVAudioFile(forWriting: url, settings: settings,
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
