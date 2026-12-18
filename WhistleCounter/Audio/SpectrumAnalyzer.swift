import Accelerate

/// What one slice of audio looks like in the frequency band we care about.
struct SpectrumFrame {
    /// Power inside the whistle band, in dB (relative scale, only compared against itself).
    let bandDb: Float
    /// Share of the frame's total power that sits inside the band (0...1).
    let bandRatio: Float
    /// Loudest frequency inside the band, in Hz.
    let peakHz: Float
    /// Power across the whole spectrum, in dB on the same scale as `bandDb`.
    var totalDb: Float = -120
    /// Bass (60–250 Hz) relative to mids (250–4000 Hz), in dB. Small speakers can't make bass,
    /// so sound replayed through a phone or laptop scores much lower than the real thing.
    var bassToMidDb: Float = 0
}

/// Turns raw samples into a SpectrumFrame using a windowed real FFT.
final class SpectrumAnalyzer {
    let fftSize: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private let window: [Float]
    private var real: [Float]
    private var imag: [Float]
    /// The latest frame's power spectrum, read by TeachTap for taught sounds.
    private(set) var power: [Float]

    init(fftSize: Int = 2048) {
        precondition(fftSize > 0 && fftSize & (fftSize - 1) == 0, "fftSize must be a power of two")
        self.fftSize = fftSize
        log2n = vDSP_Length(log2(Double(fftSize)))
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized,
                             count: fftSize, isHalfWindow: false)
        real = [Float](repeating: 0, count: fftSize / 2)
        imag = [Float](repeating: 0, count: fftSize / 2)
        power = [Float](repeating: 0, count: fftSize / 2)
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    /// `samples` must hold exactly `fftSize` values.
    func analyze(_ samples: ArraySlice<Float>, sampleRate: Double, band: ClosedRange<Double>) -> SpectrumFrame {
        precondition(samples.count == fftSize)
        let windowed = vDSP.multiply(samples, window)
        let half = fftSize / 2

        real.withUnsafeMutableBufferPointer { realPtr in
            imag.withUnsafeMutableBufferPointer { imagPtr in
                var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                windowed.withUnsafeBufferPointer { input in
                    input.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(half))
            }
        }
        // Bin 0 holds DC packed with Nyquist; neither is useful here.
        power[0] = 0

        let binHz = sampleRate / Double(fftSize)
        let low = max(1, Int(band.lowerBound / binHz))
        let high = min(half - 1, Int(band.upperBound / binHz))
        let bandSlice = power[low...high]

        let bandPower = vDSP.sum(bandSlice)
        let totalPower = vDSP.sum(power)
        let bassPower = power(in: 60...250, binHz: binHz)
        let midPower = power(in: 250...4000, binHz: binHz)
        let peakIndex = low + Int(vDSP.indexOfMaximum(bandSlice).0)

        // Normalise by FFT size so the numbers stay in a readable range.
        let scale = Float(fftSize * fftSize)
        return SpectrumFrame(
            bandDb: 10 * log10(bandPower / scale + 1e-12),
            bandRatio: totalPower > 0 ? bandPower / totalPower : 0,
            peakHz: Float(Double(peakIndex) * binHz),
            totalDb: 10 * log10(totalPower / scale + 1e-12),
            bassToMidDb: 10 * log10((bassPower + 1e-12) / (midPower + 1e-12))
        )
    }

    private func power(in range: ClosedRange<Double>, binHz: Double) -> Float {
        let low = max(1, Int(range.lowerBound / binHz))
        let high = min(power.count - 1, Int(range.upperBound / binHz))
        return low <= high ? vDSP.sum(power[low...high]) : 0
    }
}
