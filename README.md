# DPDFNet

Streaming speech noise suppression for macOS 14 and later. Add this repository as a Swift package dependency and link the DPDFNet library product. The package includes the baseline model and its initialization data. Inference runs locally with Accelerate and ONNX Runtime.

```swift
import DPDFNet

func denoise(_ frames: [[Float]]) throws -> [Float] {
    let stream = try DenoisingStream()
    var audio: [Float] = []
    for input in frames {
        if let frame = try stream.append(input) {
            audio.append(contentsOf: frame.samples)
        }
    }
    for frame in try stream.finish() {
        audio.append(contentsOf: frame.samples)
    }
    return audio
}
```

Submit 480 mono Float samples at 48 kHz per call. Each output carries 160 samples at 16 kHz and a time offset relative to the first input. The lookahead is 60 ms. Finish once to receive all pending audio. Start a fresh stream per recording. Serialize access on the caller's executor.

See the [stream contract](SPEC.md) and [model provenance and license](Sources/DPDFNet/Resources/DPDFNet/NOTICE.txt). Run `swift test --filter DenoisingStreamTests` to check waveform parity, noise attenuation and stream boundaries.

The pinned ONNX Runtime distribution uses the [SEAMS mirror](https://github.com/seamsai/onnxruntime-swift-package-manager/tree/01a995342900e7b399fa600ce4ef0d28cc471cbb) of Microsoft 1.24.2. The bindings are unchanged. Both repacked binary archives were checked file-by-file against the Microsoft archives whose SHA-256 hashes are recorded in the upstream manifest.
