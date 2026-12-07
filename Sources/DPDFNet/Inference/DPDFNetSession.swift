import Foundation
import OnnxRuntimeBindings

/// Single-stream FP32 inference. The owning stream confines mutable tensors to its caller.
final class DPDFNetSession {
    private static let binCount = 161
    private let session: ORTSession
    private let spectrumIn: NSMutableData
    private let spectrumOut: NSMutableData
    private let inputs: [[String: ORTValue]]
    private let outputs: [[String: ORTValue]]
    private var bank = 0

    init(resources: URL) throws {
        let normalization = try JSONDecoder().decode([Float].self, from: Data(contentsOf:
            resources.appending(path: "initial-normalization.json")))
        guard normalization.count == 128, normalization.allSatisfy(\.isFinite) else {
            throw DenoisingError.invalidNoiseModel
        }
        let environment = try ORTEnv(loggingLevel: .warning)
        let options = try ORTSessionOptions()
        try options.setIntraOpNumThreads(1)
        try options.setGraphOptimizationLevel(.all)
        let model = resources.appending(path: "fast-baseline-fp32.onnx")
        session = try ORTSession(env: environment, modelPath: model.path, sessionOptions: options)
        let bytes = Self.binCount * 2 * MemoryLayout<Float>.stride
        let stateCount = 38_256
        guard let spectrumIn = NSMutableData(length: bytes), let spectrumOut = NSMutableData(length: bytes),
              let first = NSMutableData(length: stateCount * MemoryLayout<Float>.stride),
              let second = NSMutableData(length: first.length) else { throw DenoisingError.invalidNoiseModel }
        self.spectrumIn = spectrumIn
        self.spectrumOut = spectrumOut
        normalization.withUnsafeBytes { initial in
            first.replaceBytes(in: NSRange(location: 0, length: initial.count), withBytes: initial.baseAddress!)
        }
        let shape: [NSNumber] = [1, 1, 161, 2]
        let input = try ORTValue(tensorData: spectrumIn, elementType: .float, shape: shape)
        let output = try ORTValue(tensorData: spectrumOut, elementType: .float, shape: shape)
        let a = try ORTValue(tensorData: first, elementType: .float, shape: [NSNumber(value: stateCount)])
        let b = try ORTValue(tensorData: second, elementType: .float, shape: [NSNumber(value: stateCount)])
        inputs = [["spec": input, "state_in": a], ["spec": input, "state_in": b]]
        outputs = [["spec_e": output, "state_out": b], ["spec_e": output, "state_out": a]]
    }

    func enhance(_ bins: inout [Float]) throws {
        guard bins.count == Self.binCount * 2 else { throw DenoisingError.invalidAudio }
        // The binding retains its fixed storage. Only the small spectrum is copied
        // across this synchronous boundary; the recurrent tensors alternate in place.
        // ORT borrows the original pointer until the tensor is released. Write
        // into its fixed byte range without invoking a storage-changing Data API.
        bins.withUnsafeBytes { source in
            let destination = UnsafeMutableRawBufferPointer(start: spectrumIn.mutableBytes, count: spectrumIn.length)
            destination.copyMemory(from: source)
        }
        try autoreleasepool {
            try session.run(withInputs: inputs[bank], outputs: outputs[bank], runOptions: nil)
        }
        bank = 1 - bank
        bins.withUnsafeMutableBytes { dst in spectrumOut.getBytes(dst.baseAddress!, length: dst.count) }
    }
}
