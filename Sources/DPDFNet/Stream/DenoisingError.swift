import Foundation

public enum DenoisingError: LocalizedError {
    case invalidAudio
    case invalidNoiseModel
    case closed

    public var errorDescription: String? {
        switch self {
        case .invalidAudio: "Invalid audio frame."
        case .invalidNoiseModel: "The noise suppression model is missing or invalid."
        case .closed: "The denoising stream is closed."
        }
    }
}
