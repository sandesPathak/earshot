import AVFoundation

/// Loops a loud beep-beep alarm until stopped. The tone is generated in code (880 Hz,
/// below the whistle band, so the app never counts its own alarm as a whistle).
final class AlarmPlayer {
    private var player: AVAudioPlayer?

    func start() {
        if player == nil {
            player = try? AVAudioPlayer(data: Self.makeBeepWav())
            player?.numberOfLoops = -1
            player?.volume = 1
        }
        player?.currentTime = 0
        player?.play()
    }

    func stop() {
        player?.stop()
    }

    /// 16-bit mono WAV: three 0.15 s beeps, then a pause. Loops cleanly.
    private static func makeBeepWav() -> Data {
        let sampleRate = 44_100
        let pattern: [(on: Bool, seconds: Double)] = [
            (true, 0.15), (false, 0.08), (true, 0.15), (false, 0.08), (true, 0.15), (false, 0.5),
        ]
        var samples: [Int16] = []
        var phase = 0.0
        for segment in pattern {
            let count = Int(segment.seconds * Double(sampleRate))
            for _ in 0..<count {
                let value = segment.on ? sin(phase) * 0.9 : 0
                samples.append(Int16(value * Double(Int16.max)))
                phase += 2 * .pi * 880 / Double(sampleRate)
            }
        }

        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let dataSize = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36) + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16))
        append(UInt16(1)); append(UInt16(1))                        // PCM, mono
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2))  // byte rate
        append(UInt16(2)); append(UInt16(16))                       // block align, bits
        data.append(contentsOf: Array("data".utf8)); append(dataSize)
        samples.forEach { append($0) }
        return data
    }
}
