// Generates the test sound library in TestSounds/.
// Usage: swift Tools/make_test_sounds.swift <TestSounds dir>   (source_speech_*.wav must already exist there)
//
// Every file name says what it is; manifest.json says how many whistles each should count.
import Foundation

let rate = 48_000.0
let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
var rng = SystemRandomNumberGenerator()

// MARK: - DSP helpers

func noise() -> Double { Double.random(in: -1...1, using: &rng) }

/// Band-pass biquad (RBJ cookbook), run over a whole signal.
func bandpass(_ x: [Double], center: Double, q: Double) -> [Double] {
    let w = 2 * .pi * center / rate, alpha = sin(w) / (2 * q)
    let a0 = 1 + alpha
    let b0 = alpha / a0, b2 = -alpha / a0, a1 = -2 * cos(w) / a0, a2 = (1 - alpha) / a0
    var y = [Double](repeating: 0, count: x.count)
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
    for i in x.indices {
        let v = b0 * x[i] + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x[i]; y2 = y1; y1 = v; y[i] = v
    }
    return y
}

/// Pink-ish noise (Paul Kellet's filter): equal energy per octave, like most room/appliance noise.
func pinkNoise(_ n: Int) -> [Double] {
    var b0 = 0.0, b1 = 0.0, b2 = 0.0
    return (0..<n).map { _ in
        let w = noise()
        b0 = 0.99765 * b0 + w * 0.0990460
        b1 = 0.96300 * b1 + w * 0.2965164
        b2 = 0.57000 * b2 + w * 1.0526913
        return (b0 + b1 + b2 + w * 0.1848) * 0.2
    }
}

func silence(_ seconds: Double) -> [Double] { [Double](repeating: 0, count: Int(seconds * rate)) }

func normalize(_ x: [Double], peak: Double) -> [Double] {
    let m = x.map(abs).max() ?? 1
    return m > 0 ? x.map { $0 / m * peak } : x
}

/// Attack/release envelope with optional random flutter (steam is never steady).
func envelope(_ n: Int, attack: Double, release: Double, flutter: Double = 0) -> [Double] {
    let a = Int(attack * rate), r = Int(release * rate)
    var slow = 0.0
    return (0..<n).map { i in
        var e = 1.0
        if i < a { e = Double(i) / Double(a) }
        if i > n - r { e = Double(n - i) / Double(r) }
        slow = 0.9995 * slow + 0.0005 * noise() * 40
        return e * (1 - flutter + flutter * (0.5 + 0.5 * tanh(slow)))
    }
}

/// Pressure cooker whistle: a wobbling tone (plus a harmonic) riding on band-limited steam hiss.
func cookerWhistle(seconds: Double, pitch: Double, toneLevel: Double, hissLevel: Double) -> [Double] {
    let n = Int(seconds * rate)
    let hiss = bandpass(bandpass((0..<n).map { _ in noise() }, center: pitch * 1.3, q: 0.7), center: pitch * 1.3, q: 0.7)
    let env = envelope(n, attack: 0.15, release: 0.25, flutter: 0.35)
    var phase = 0.0, drift = 0.0
    var out = [Double](repeating: 0, count: n)
    for i in 0..<n {
        let t = Double(i) / rate
        drift = 0.999 * drift + 0.001 * noise() * 30
        let f = pitch * (1 + 0.02 * sin(2 * .pi * 6 * t) + 0.01 * drift)
        phase += 2 * .pi * f / rate
        let tone = sin(phase) + 0.25 * sin(2 * phase)
        out[i] = env[i] * (toneLevel * tone + hissLevel * hiss[i] * 6)
    }
    return out
}

/// Struck metal (steel plate / ladle): inharmonic partials with exponential decay.
func clang(partials: [(Double, Double, Double)]) -> [Double] {   // (freq, amp, decay seconds)
    let n = Int(1.8 * rate)
    return (0..<n).map { i in
        let t = Double(i) / rate
        let strike = i < 200 ? noise() * 0.5 : 0
        return strike + partials.reduce(0) { $0 + $1.1 * exp(-t / $1.2) * sin(2 * .pi * $1.0 * t) }
    }
}

func tones(_ freqs: [Double], seconds: Double, decay: Double? = nil) -> [Double] {
    (0..<Int(seconds * rate)).map { i in
        let t = Double(i) / rate
        let e = decay.map { exp(-t / $0) } ?? 1
        return e * freqs.reduce(0) { $0 + sin(2 * .pi * $1 * t) } / Double(freqs.count)
    }
}

func readWav(_ name: String) -> [Double] {
    let data = try! Data(contentsOf: outDir.appendingPathComponent(name))
    let bytes = [UInt8](data)
    var i = 12
    while i + 8 < bytes.count {
        let id = String(bytes: bytes[i..<i + 4], encoding: .ascii)!
        let size = Int(bytes[i + 4]) | Int(bytes[i + 5]) << 8 | Int(bytes[i + 6]) << 16 | Int(bytes[i + 7]) << 24
        if id == "data" {
            return stride(from: i + 8, to: min(i + 8 + size, bytes.count - 1), by: 2).map {
                Double(Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8)) / 32768
            }
        }
        i += 8 + size + (size & 1)
    }
    fatalError("no data chunk in \(name)")
}

func writeWav(_ name: String, _ x: [Double]) {
    var d = Data()
    func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    let size = UInt32(x.count * 2)
    d.append(contentsOf: Array("RIFF".utf8)); put(36 + size); d.append(contentsOf: Array("WAVEfmt ".utf8))
    put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2))
    put(UInt16(2)); put(UInt16(16)); d.append(contentsOf: Array("data".utf8)); put(size)
    for v in x { put(Int16(max(-1, min(1, v)) * 32767)) }
    try! d.write(to: outDir.appendingPathComponent(name))
}

/// Kitchen room tone underneath everything, so the detector always has a realistic background.
func withRoomTone(_ x: [Double], level: Double = 0.01) -> [Double] {
    let room = pinkNoise(x.count)
    return zip(x, room).map { $0 + level * $1 }
}

// MARK: - Clips

var clips: [(name: String, audio: [Double], whistles: Int, note: String)] = []
func add(_ name: String, _ x: [Double], whistles: Int, _ note: String, peak: Double = 0.8) {
    clips.append((name, withRoomTone(silence(1.5) + normalize(x, peak: peak) + silence(2.5)), whistles, note))
}

add("whistle_classic", cookerWhistle(seconds: 3, pitch: 2800, toneLevel: 1, hissLevel: 0.5), whistles: 1,
    "Typical whistle, 2.8 kHz tone with steam hiss")
add("whistle_low", cookerWhistle(seconds: 2.5, pitch: 1900, toneLevel: 1, hissLevel: 0.4), whistles: 1,
    "Lower-pitched cooker, 1.9 kHz")
add("whistle_high", cookerWhistle(seconds: 2, pitch: 4200, toneLevel: 1, hissLevel: 0.4), whistles: 1,
    "Small cooker, 4.2 kHz")
add("whistle_hissy", cookerWhistle(seconds: 3, pitch: 3000, toneLevel: 0.15, hissLevel: 1), whistles: 1,
    "Mostly steam hiss, weak tone")
add("whistle_long", cookerWhistle(seconds: 7, pitch: 2600, toneLevel: 1, hissLevel: 0.5), whistles: 1,
    "One long 7 s whistle must count once")
add("whistle_quiet", cookerWhistle(seconds: 3, pitch: 2800, toneLevel: 1, hissLevel: 0.5), whistles: 1,
    "Cooker in another room (-20 dB)", peak: 0.08)
let sputters = (0..<4).flatMap { _ in cookerWhistle(seconds: 0.2, pitch: 2900, toneLevel: 0.6, hissLevel: 0.8) + silence(0.35) }
add("whistle_after_sputter", sputters + cookerWhistle(seconds: 2.2, pitch: 2900, toneLevel: 1, hissLevel: 0.5), whistles: 1,
    "Short pre-whistle sputters, then the whistle")
add("sputter_only", sputters, whistles: 0, "Steam sputters that never become a whistle")

add("speech_female", readWav("source_speech_female.wav"), whistles: 0, "Someone talking (higher voice)", peak: 0.7)
add("speech_male", readWav("source_speech_male.wav"), whistles: 0, "Someone talking (lower voice)", peak: 0.7)
add("mixer_grinder", {
    let n = Int(5 * rate)
    let motor = tones([310, 620, 930, 1240, 2480], seconds: 5)
    let body = pinkNoise(n)
    return zip(motor, body).map { 0.35 * $0 + $1 }
}(), whistles: 0, "Mixer-grinder running for 5 s")
add("utensil_clang", clang(partials: [(1180, 1, 0.5), (2730, 0.8, 0.35), (4110, 0.6, 0.25), (5920, 0.3, 0.15)])
    + silence(0.6) + clang(partials: [(1420, 1, 0.4), (3150, 0.7, 0.3), (4870, 0.4, 0.2)]),
    whistles: 0, "Steel plate and ladle dropped")
add("tap_water", (0..<Int(5 * rate)).map { _ in noise() }, whistles: 0, "Tap running for 5 s", peak: 0.5)
add("smoke_alarm", (0..<2).flatMap { _ in
    (0..<3).flatMap { _ in tones([3100], seconds: 0.5) + silence(0.5) } + silence(1)
}, whistles: 0, "Smoke alarm, 3.1 kHz beeps (same band as a whistle)", peak: 0.6)
add("doorbell", tones([659, 1318, 1977], seconds: 1.2, decay: 0.5) + tones([523, 1046, 1569], seconds: 1.6, decay: 0.6),
    whistles: 0, "Ding-dong doorbell")
add("phone_ring", (0..<3).flatMap { _ in tones([440, 480], seconds: 2) + silence(1) }, whistles: 0, "Phone ringing")

// MARK: - Scenarios: a compressed cooking session with whistles mixed in among kitchen sounds

func clip(_ name: String) -> [Double] { clips.first { $0.name == name }!.audio }
let session = ["speech_female", "whistle_classic", "utensil_clang", "tap_water", "whistle_after_sputter",
               "mixer_grinder", "speech_male", "doorbell", "whistle_hissy", "smoke_alarm", "phone_ring"]
    .flatMap { clip($0) + silence(1.5) }
clips.append(("session_3_whistles", withRoomTone(session), 3, "Full kitchen scenario: 3 whistles among 8 distractors"))

try! FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
for c in clips { writeWav(c.name + ".wav", c.audio) }
let manifest = clips.map { ["file": $0.name + ".wav", "whistles": $0.whistles, "note": $0.note,
                            "seconds": (Double($0.audio.count) / rate * 10).rounded() / 10] as [String: Any] }
try! JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
    .write(to: outDir.appendingPathComponent("manifest.json"))
print("Wrote \(clips.count) clips to \(outDir.path)")
