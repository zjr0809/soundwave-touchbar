import Accelerate
import CoreMedia
import Foundation

final class SpectrumAnalyzer {
    static let bandCount = 48

    private let fftSize = 2048
    private let sampleRate: Float
    private let halfSize: Int
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup
    private var window: [Float]
    private var pending: [Float] = []

    init(sampleRate: Float = 48_000) {
        self.sampleRate = sampleRate
        halfSize = fftSize / 2
        log2n = vDSP_Length(log2(Float(fftSize)))
        fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_DENORM))
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    func append(samples: [Float]) -> SpectrumFrame? {
        guard !samples.isEmpty else { return nil }
        pending.append(contentsOf: samples)
        guard pending.count >= fftSize else { return nil }

        let block = Array(pending.suffix(fftSize))
        pending.removeAll(keepingCapacity: true)
        return analyze(block)
    }

    private func analyze(_ samples: [Float]) -> SpectrumFrame {
        var windowed = [Float](repeating: 0, count: fftSize)
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))

        var real = [Float](repeating: 0, count: halfSize)
        var imaginary = [Float](repeating: 0, count: halfSize)
        var magnitudes = [Float](repeating: 0, count: halfSize)

        real.withUnsafeMutableBufferPointer { realPointer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryPointer in
                var split = DSPSplitComplex(
                    realp: realPointer.baseAddress!,
                    imagp: imaginaryPointer.baseAddress!
                )
                windowed.withUnsafeBytes { rawPointer in
                    let complexPointer = rawPointer
                        .bindMemory(to: DSPComplex.self)
                        .baseAddress!
                    vDSP_ctoz(complexPointer, 2, &split, 1, vDSP_Length(halfSize))
                }
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(halfSize))
            }
        }

        var levels = [Float](repeating: 0, count: Self.bandCount)
        let minFrequency: Float = 38
        let maxFrequency = min(sampleRate * 0.46, 18_000)
        let edges = (0...Self.bandCount).map { index -> Float in
            minFrequency * pow(maxFrequency / minFrequency, Float(index) / Float(Self.bandCount))
        }

        for band in 0..<Self.bandCount {
            let lowBin = max(1, Int(edges[band] / sampleRate * Float(fftSize)))
            let highBin = min(halfSize - 1, max(lowBin, Int(edges[band + 1] / sampleRate * Float(fftSize))))
            var peak: Float = 0
            for bin in lowBin...highBin {
                peak = max(peak, magnitudes[bin])
            }

            let amplitude = sqrt(peak) / Float(fftSize)
            let db = 20 * log10(max(amplitude, 0.000_001))
            // 将常见的 -72 dB…-8 dB 映射到 0…1，并给低频与高频做视觉补偿。
            let normalized = (db + 72) / 64
            let bandCenter = (edges[band] + edges[band + 1]) * 0.5
            let tilt = 0.88 + 0.15 * log10(max(bandCenter, 40) / 40)
            levels[band] = min(max(normalized * tilt, 0), 1)
        }

        let rms = sqrt(samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count))
        let rmsLevel = min(max((20 * log10(max(rms, 0.000_001)) + 60) / 54, 0), 1)
        let bass = average(levels, range: 0..<8)
        let mid = average(levels, range: 8..<26)
        let treble = average(levels, range: 26..<Self.bandCount)

        return SpectrumFrame(
            levels: levels,
            rms: rmsLevel,
            bass: bass,
            mid: mid,
            treble: treble,
            isActive: rms > 0.000_02
        )
    }

    private func average(_ values: [Float], range: Range<Int>) -> Float {
        guard !range.isEmpty else { return 0 }
        return values[range].reduce(0, +) / Float(range.count)
    }
}
