import XCTest
@testable import TouchBarAudioVisualizer

final class SpectrumAnalyzerTests: XCTestCase {
    func testOneKilohertzToneLandsInExpectedLogBand() throws {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let samples = (0..<2048).map { index in
            Float(0.35 * sin(2 * Double.pi * 1_000 * Double(index) / 48_000))
        }

        let frame = try XCTUnwrap(analyzer.append(samples: samples))
        let peakBand = try XCTUnwrap(
            frame.levels.indices.max(by: { frame.levels[$0] < frame.levels[$1] })
        )

        XCTAssertTrue((22...29).contains(peakBand), "1000 Hz 落在了错误的频段：\(peakBand)")
        XCTAssertGreaterThan(frame.levels[peakBand], 0.35)
        XCTAssertGreaterThan(frame.rms, 0.18)
        XCTAssertTrue(frame.isActive)
        XCTAssertEqual(frame.levels.count, SpectrumAnalyzer.bandCount)
    }

    func testSilenceProducesNoVisibleEnergy() throws {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let frame = try XCTUnwrap(analyzer.append(samples: [Float](repeating: 0, count: 2048)))

        XCTAssertEqual(frame.rms, 0)
        XCTAssertFalse(frame.isActive)
        XCTAssertEqual(frame.levels.max() ?? 1, 0, accuracy: 0.000_001)
    }

    func testAudioIsBufferedUntilACompleteFFTWindowExists() {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        XCTAssertNil(analyzer.append(samples: [Float](repeating: 0.1, count: 1_000)))
        XCTAssertNotNil(analyzer.append(samples: [Float](repeating: 0.1, count: 1_048)))
    }
}
