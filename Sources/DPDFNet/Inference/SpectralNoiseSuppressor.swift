import Accelerate
import Foundation

/// One 16 kHz analysis hop in, one delayed synthesis hop out.
final class SpectralNoiseSuppressor {
    static let hop = 160
    // Two mask frames, two deep-filter frames and one analysis/synthesis hop.
    static let delay = 5
    private static let size = 2 * hop
    private static let window = (0..<size).map { index -> Float in
        let sine = sin(.pi * (Double(index) + 0.5) / Double(size))
        return Float(sin(.pi * 0.5 * sine * sine))
    }
    private let session: DPDFNetSession
    private let forward, inverse: vDSP.DiscreteFourierTransform<Float>
    private var previous = [Float](repeating: 0, count: hop)
    private var overlap = [Float](repeating: 0, count: hop)
    private let zero = [Float](repeating: 0, count: size)
    private var time = [Float](repeating: 0, count: size)
    private var scratch = [Float](repeating: 0, count: size)
    private var real = [Float](repeating: 0, count: size)
    private var imaginary = [Float](repeating: 0, count: size)
    private var bins = [Float](repeating: 0, count: size + 2)

    init(resources: URL) throws {
        session = try autoreleasepool { try DPDFNetSession(resources: resources) }
        forward = try .init(count: Self.size, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        inverse = try .init(count: Self.size, direction: .inverse, transformType: .complexComplex, ofType: Float.self)
    }

    func process(_ samples: [Float], into result: inout [Float]) throws {
        guard samples.count == Self.hop, result.count == Self.hop, samples.allSatisfy(\.isFinite) else {
            throw DenoisingError.invalidAudio
        }
        for index in samples.indices {
            time[index] = previous[index] * Self.window[index]
            previous[index] = samples[index]
            time[index + Self.hop] = samples[index] * Self.window[index + Self.hop]
        }
        forward.transform(inputReal: time, inputImaginary: zero, outputReal: &real, outputImaginary: &imaginary)
        for bin in 0...Self.hop {
            bins[2 * bin] = real[bin]
            bins[2 * bin + 1] = imaginary[bin]
        }
        try session.enhance(&bins)
        for bin in 0...Self.hop {
            real[bin] = bins[2 * bin]
            imaginary[bin] = bins[2 * bin + 1]
        }
        for bin in 1..<Self.hop {
            real[Self.size - bin] = real[bin]
            imaginary[Self.size - bin] = -imaginary[bin]
        }
        inverse.transform(inputReal: real, inputImaginary: imaginary, outputReal: &time, outputImaginary: &scratch)
        for index in result.indices {
            result[index] = overlap[index] + time[index] * Self.window[index] / Float(Self.size)
            overlap[index] = time[index + Self.hop] * Self.window[index + Self.hop] / Float(Self.size)
        }
        guard result.allSatisfy(\.isFinite) else { throw DenoisingError.invalidAudio }
    }
}
