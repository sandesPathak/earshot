import Accelerate

/// Log-mel band energies from the pipeline's FFT power spectrum. Mel bands are spaced the way
/// hearing is, narrow at low pitches and wide at high ones, so the two notes of a chime land
/// in different bands while broadband noise spreads evenly across all of them.
struct MelFilterbank {
    /// 64 bands: fine enough at doorbell pitches to tell notes a semitone apart.
    static let defaultBandCount = 64
    static let defaultRange: ClosedRange<Double> = 100...8000

    let fftSize: Int
    let sampleRate: Double
    let bandCount: Int
    /// Per band: the first FFT bin it covers and the triangle's weight for each bin from there.
    private let filters: [(start: Int, weights: [Float])]

    init(fftSize: Int, sampleRate: Double, bandCount: Int = defaultBandCount,
         range: ClosedRange<Double> = defaultRange) {
        self.fftSize = fftSize
        self.sampleRate = sampleRate
        self.bandCount = bandCount
        let binHz = sampleRate / Double(fftSize)
        let lastBin = fftSize / 2 - 1
        let top = min(range.upperBound, Double(lastBin) * binHz)
        let melLow = Self.mel(range.lowerBound), melHigh = Self.mel(top)
        let edges = (0...bandCount + 1).map {
            Self.hz(melLow + (melHigh - melLow) * Double($0) / Double(bandCount + 1))
        }
        filters = (0..<bandCount).map { band in
            let left = edges[band], centre = edges[band + 1], right = edges[band + 2]
            let first = max(1, Int(ceil(left / binHz)))
            let last = min(lastBin, Int(floor(right / binHz)))
            // The lowest bands can be narrower than one FFT bin; they take the nearest bin whole.
            guard first <= last else { return (min(lastBin, max(1, Int((centre / binHz).rounded()))), [1]) }
            let weights = (first...last).map { bin -> Float in
                let hz = Double(bin) * binHz
                let rising = (hz - left) / (centre - left)
                let falling = (right - hz) / (right - centre)
                return Float(max(0, min(rising, falling)))
            }
            return (first, weights)
        }
    }

    /// Band energies in dB, and the overall level in dB across all bands.
    /// `power` is the FFT's squared magnitudes (half the FFT size); the scale matches SpectrumAnalyzer.
    func bands(power: [Float]) -> (db: [Float], levelDb: Float) {
        precondition(power.count == fftSize / 2, "power must hold fftSize / 2 bins")
        let scale = Float(fftSize * fftSize)
        var energies = [Float](repeating: 0, count: bandCount)
        power.withUnsafeBufferPointer { bins in
            for (band, filter) in filters.enumerated() {
                var sum: Float = 0
                filter.weights.withUnsafeBufferPointer { weights in
                    vDSP_dotpr(bins.baseAddress! + filter.start, 1, weights.baseAddress!, 1,
                               &sum, vDSP_Length(weights.count))
                }
                energies[band] = sum / scale
            }
        }
        let total = vDSP.sum(energies)
        return (energies.map { 10 * log10($0 + 1e-12) }, 10 * log10(total + 1e-12))
    }

    /// Centre frequency of each band, in Hz.
    var centresHz: [Double] {
        let binHz = sampleRate / Double(fftSize)
        return filters.map { filter in
            let peak = filter.weights.indices.max { filter.weights[$0] < filter.weights[$1] } ?? 0
            return Double(filter.start + peak) * binHz
        }
    }

    static func mel(_ hz: Double) -> Double { 2595 * log10(1 + hz / 700) }
    static func hz(_ mel: Double) -> Double { 700 * (pow(10, mel / 2595) - 1) }
}

/// The shape of a spectrum with its loudness taken out, so the same doorbell matches whether
/// it is near or far: dB values limited to a fixed range below the loudest band, centred on
/// zero and scaled to unit length. The dot product of two shapes is their cosine similarity.
enum SpectralShape {
    /// Bands more than this far below the loudest are treated as equally quiet, so the hiss in
    /// empty bands can't outweigh the bands that carry the sound.
    static let dynamicRangeDb: Float = 50

    static func normalized(_ db: [Float]) -> [Float] {
        guard let top = db.max() else { return [] }
        var shape = db.map { max($0, top - dynamicRangeDb) }
        shape = vDSP.add(-vDSP.mean(shape), shape)
        let length = sqrt(vDSP.sumOfSquares(shape))
        guard length > 1e-6 else { return [Float](repeating: 0, count: db.count) }
        return vDSP.divide(shape, length)
    }
}
