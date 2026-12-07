/// One 10 ms output hop. Samples remain valid after the next call to the stream.
public struct DenoisedFrame: Sendable {
    public let samples: [Float]
    public let index: Int64

    /// Time of the first sample relative to the first input frame.
    public var timeOffset: Double {
        Double(index) * Double(DenoisingStream.outputFrameSize) / DenoisingStream.outputSampleRate
    }
}
