import Accelerate
import Foundation

/// Streaming DPDFNet inference for one continuous recording.
public final class DenoisingStream: AudioDenoising {
    public static let inputSampleRate = 48_000.0
    public static let outputSampleRate = 16_000.0
    public static let outputFrameSize = SpectralNoiseSuppressor.hop
    public static let inputFrameSize = 3 * outputFrameSize
    private static let radius = 48
    // A centered Blackman-windowed low-pass removes frequencies above the
    // output Nyquist limit. The following input hop provides its right wing.
    private static let lowPass: [Float] = {
        let taps = (-radius...radius).map { k -> Double in
            let cutoff = 7_500.0 / DenoisingStream.inputSampleRate
            let sinc = k == 0 ? 2 * cutoff : sin(2 * .pi * cutoff * Double(k)) / (.pi * Double(k))
            let angle = Double.pi * Double(k) / Double(radius)
            return sinc * (0.42 + 0.5 * cos(angle) + 0.08 * cos(2 * angle))
        }
        let gain = taps.reduce(0, +)
        return taps.map { Float($0 / gain) }
    }()
    private static var bundledResources: URL {
        get throws {
            guard let url = Bundle.module.url(forResource: "DPDFNet", withExtension: nil) else {
                throw DenoisingError.invalidNoiseModel
            }
            return url
        }
    }

    private let suppressor: SpectralNoiseSuppressor
    private var fir = [Float](repeating: 0, count: inputFrameSize + 2 * radius)
    private var hop = [Float](repeating: 0, count: SpectralNoiseSuppressor.hop)
    private var output = [Float](repeating: 0, count: SpectralNoiseSuppressor.hop)
    private var hasInput = false
    private var emitted: Int64 = 0
    private var warming = SpectralNoiseSuppressor.delay
    private var finished = false

    /// Loads the model and initial recurrent state from the package resource bundle.
    public convenience init() throws {
        let resources = try Self.bundledResources
        try self.init(resources: resources)
    }

    init(resources: URL) throws {
        suppressor = try SpectralNoiseSuppressor(resources: resources)
    }

    /// Returns nil while the six-frame lookahead fills.
    public func append(_ frame: [Float]) throws -> DenoisedFrame? {
        guard !finished else { throw DenoisingError.closed }
        guard frame.count == Self.inputFrameSize, frame.allSatisfy(\.isFinite) else {
            throw DenoisingError.invalidAudio
        }
        do {
            try Task.checkCancellation()
            var result: DenoisedFrame?
            if hasInput {
                fir.replaceSubrange((Self.radius + Self.inputFrameSize)..., with: frame.prefix(Self.radius))
                result = try decimateAndEnhance()
            }
            for index in 0..<Self.radius { fir[index] = fir[Self.inputFrameSize + index] }
            fir.replaceSubrange(Self.radius..<(Self.radius + Self.inputFrameSize), with: frame)
            hasInput = true
            return result
        } catch {
            finished = true
            throw error
        }
    }

    /// Drains the lookahead in chronological order and closes the stream.
    public func finish() throws -> [DenoisedFrame] {
        guard !finished else { throw DenoisingError.closed }
        finished = true
        try Task.checkCancellation()
        guard hasInput else { return [] }
        var tail = [DenoisedFrame]()
        tail.reserveCapacity(SpectralNoiseSuppressor.delay + 1)
        for i in (Self.radius + Self.inputFrameSize)..<fir.count { fir[i] = 0 }
        if let frame = try decimateAndEnhance() { tail.append(frame) }
        for i in hop.indices { hop[i] = 0 }
        for _ in 0..<SpectralNoiseSuppressor.delay {
            if let frame = try enhance() { tail.append(frame) }
        }
        return tail
    }

    private func decimateAndEnhance() throws -> DenoisedFrame? {
        vDSP.downsample(fir, decimationFactor: 3, filter: Self.lowPass, result: &hop)
        return try enhance()
    }

    private func enhance() throws -> DenoisedFrame? {
        try Task.checkCancellation()
        try suppressor.process(hop, into: &output)
        guard warming == 0 else {
            warming -= 1
            return nil
        }
        let frame = DenoisedFrame(samples: output, index: emitted)
        emitted += 1
        return frame
    }
}
