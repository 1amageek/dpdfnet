/// A single owner submits consecutive mono PCM frames and finishes once per recording.
public protocol AudioDenoising: AnyObject {
    func append(_ frame: [Float]) throws -> DenoisedFrame?
    func finish() throws -> [DenoisedFrame]
}
