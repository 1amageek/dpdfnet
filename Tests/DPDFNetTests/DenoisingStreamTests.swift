import Foundation
import XCTest
@testable import DPDFNet

final class DenoisingStreamTests: XCTestCase {
    func testWaveformMatchesIndependentCevaReferenceIncludingDrain() throws {
        let stream = try DenoisingStream()
        var samples = [Float]()
        func collect(_ frame: DenoisedFrame) {
            XCTAssertEqual(frame.timeOffset, Double(frame.index) / 100, accuracy: 1e-12)
            let hop = frame.samples, index = frame.index
            XCTAssertEqual(Int(index) * 160, samples.count)
            samples.append(contentsOf: hop)
        }
        for frame in 0..<32 {
            let input = ReferenceVowel.samples(count: 480, rate: 48000, offset: Double(frame) / 100)
            if let frame = try stream.append(input) { collect(frame) }
            XCTAssertEqual(samples.count, max(0, frame + 1 - 6) * 160)
        }
        for frame in try stream.finish() { collect(frame) }
        let path = try XCTUnwrap(Bundle.module.url(forResource: "dpdfnet-reference", withExtension: "f32", subdirectory: "Fixtures"))
        let reference = try Data(contentsOf: path)
        XCTAssertEqual(samples.count, 32 * 160)
        XCTAssertEqual(reference.count, samples.count * 4)
        // The oracle uses a centered whole-signal FIR, the original Ceva graph,
        // NumPy FFT and 800 samples of delay compensation, independently of Swift.
        let error = reference.withUnsafeBytes { bytes in
            zip(samples, bytes.bindMemory(to: Float.self)).map { abs($0 - $1) }.max()
        }
        XCTAssertLessThan(try XCTUnwrap(error), 0.0001)
    }

    func testShortAndEmptyRecordingsEmitExactlyTheirInputDuration() throws {
        let silence = [Float](repeating: 0, count: 480)
        for count in [0, 1, 5, 6, 7, 8] {
            let stream = try DenoisingStream()
            var indices = [Int64]()
            func collect(_ frame: DenoisedFrame) {
                let samples = frame.samples, index = frame.index
                XCTAssertEqual(samples.count, 160)
                XCTAssertTrue(samples.allSatisfy { $0 == 0 })
                indices.append(index)
            }
            for _ in 0..<count {
                if let frame = try stream.append(silence) { collect(frame) }
            }
            for frame in try stream.finish() { collect(frame) }
            XCTAssertEqual(indices, (0..<count).map(Int64.init))
            XCTAssertThrowsError(try stream.finish())
            XCTAssertThrowsError(try stream.append(silence))
        }
    }

    func testStationaryNoiseIsAttenuatedAfterWarmup() throws {
        let stream = try DenoisingStream()
        var inputPower = 0.0, outputPower = 0.0
        var seed: UInt32 = 8373
        func collect(_ frame: DenoisedFrame) {
            let samples = frame.samples, index = frame.index
            if index >= 100 {
                outputPower += samples.reduce(0) { $0 + Double($1) * Double($1) }
            }
        }
        for index in 0..<200 {
            var frame = [Float](repeating: 0, count: 480)
            for i in frame.indices {
                seed = seed &* 1664525 &+ 1013904223
                let broadband = Float(Int32(bitPattern: seed)) / Float(Int32.max)
                let hum = sin(2 * Double.pi * 300 * Double(index * 480 + i) / 48000)
                frame[i] = 0.035 * broadband + Float(0.04 * hum)
                if index >= 100 { inputPower += Double(frame[i]) * Double(frame[i]) }
            }
            if let result = try stream.append(frame) { collect(result) }
        }
        for frame in try stream.finish() { collect(frame) }
        XCTAssertLessThan(outputPower, inputPower / 3 * 0.1)
    }

    func testMissingResourcesAndInvalidFramesFailExplicitly() throws {
        XCTAssertThrowsError(try DenoisingStream(resources: URL(fileURLWithPath: "/nonexistent-dpdfnet")))
        let stream = try DenoisingStream()
        for frame in [[Float](repeating: .nan, count: 480), [0]] {
            XCTAssertThrowsError(try stream.append(frame))
        }
        XCTAssertNil(try stream.append([Float](repeating: 0, count: 480)))
        XCTAssertEqual(try stream.finish().map(\.index), [0])
    }

    func testIndependentStreamsAndRetainedOutput() throws {
        let speech: any AudioDenoising = try DenoisingStream()
        let silence: any AudioDenoising = try DenoisingStream()
        let quiet = [Float](repeating: 0, count: DenoisingStream.inputFrameSize)
        var retained = [DenoisedFrame]()
        for index in 0..<32 {
            let input = ReferenceVowel.samples(count: quiet.count, rate: DenoisingStream.inputSampleRate, offset: Double(index) / 100)
            if let frame = try speech.append(input) { retained.append(frame) }
            if let frame = try silence.append(quiet) {
                XCTAssertTrue(frame.samples.allSatisfy { $0 == 0 })
            }
        }
        retained += try speech.finish()
        XCTAssertTrue(try silence.finish().allSatisfy { $0.samples.allSatisfy { $0 == 0 } })
        let path = try XCTUnwrap(Bundle.module.url(forResource: "dpdfnet-reference", withExtension: "f32", subdirectory: "Fixtures"))
        let reference = try Data(contentsOf: path)
        XCTAssertEqual(retained.count, 32)
        reference.withUnsafeBytes { bytes in
            let expected = bytes.bindMemory(to: Float.self)
            for (index, frame) in retained.enumerated() {
                let start = index * DenoisingStream.outputFrameSize
                let actual = zip(frame.samples, expected[start..<(start + frame.samples.count)])
                XCTAssertTrue(actual.allSatisfy { abs($0 - $1) < 0.0001 })
            }
        }
    }

    func testCancellationClosesStream() async throws {
        let task = Task {
            let stream = try DenoisingStream()
            withUnsafeCurrentTask { $0?.cancel() }
            let frame = [Float](repeating: 0, count: 480)
            XCTAssertThrowsError(try stream.append(frame)) { XCTAssertTrue($0 is CancellationError) }
            XCTAssertThrowsError(try stream.finish()) { XCTAssertEqual($0 as? DenoisingError, .closed) }
        }
        try await task.value
    }
}
