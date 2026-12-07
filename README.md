# DPDFNet for Swift

DPDFNet removes background noise from a live, mono microphone signal on macOS. It takes 48 kHz PCM and returns 16 kHz PCM suitable for a speech recognizer or an audio file. The 8.3 MiB FP32 model ships with the Swift package and runs on device using Accelerate and ONNX Runtime.

```text
48 kHz mono PCM → low-pass filter and decimation → DPDFNet → 16 kHz mono PCM
480 samples per call                                        160 samples per frame
```

## Installation

Use a Swift 6 toolchain and a macOS deployment target of 14 or later. In Xcode, add `https://github.com/1amageek/dpdfnet.git` as a package dependency, select the `main` branch and link the **DPDFNet** product to your target. For a SwiftPM executable, the equivalent manifest is:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpeechClient",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/1amageek/dpdfnet.git", branch: "main")
    ],
    targets: [
        .executableTarget(name: "SpeechClient", dependencies: [
            .product(name: "DPDFNet", package: "dpdfnet")
        ])
    ]
)
```

Check your application's `Package.resolved` into source control to reproduce the tested revision. SwiftPM fetches ONNX Runtime at build time. Keep the SwiftPM resource bundle with the executable when distributing your app so inference can load the bundled model offline.

## Stream audio

Create one `DenoisingStream` per continuous recording. Feed it complete frames in capture order on one serial worker. The callback below receives an owned frame and can pass its samples and timestamp directly to a downstream consumer.

```swift
import DPDFNet

func denoise<Frames: Sequence>(
    _ frames: Frames,
    consume: (DenoisedFrame) throws -> Void
) throws where Frames.Element == [Float] {
    let stream = try DenoisingStream()
    for input in frames {
        if let output = try stream.append(input) {
            try consume(output)
        }
    }
    for output in try stream.finish() {
        try consume(output)
    }
}
```

| At the API boundary | Behavior |
| --- | --- |
| Input | Pass exactly 480 finite, mono `Float` samples per call, normally normalized to −1…1. Buffer variable-size device callbacks into 10 ms frames. |
| Lookahead | The first six calls return `nil`. The seventh returns frame zero. The 60 ms lookahead is independent of the time spent computing each frame. |
| Output | Each frame contains 160 samples. `index` starts at zero and `timeOffset` is the first sample's time in seconds relative to the recording start. |
| End of recording | Call `finish()` once. It returns up to six buffered frames in chronological order. For a partial final input, pad with zeros and trim the resulting audio to the desired duration. |
| Errors | An invalid input frame may be corrected and resubmitted. After cancellation during processing, an inference failure, or a call to `finish()`, create a new stream. |

Model loading and inference are synchronous. Keep them off the audio device's real-time callback. Capture, microphone permissions, speaker-reference echo cancellation and transcription belong to the host application.

## Verification

Run the package tests on macOS:

```sh
swift test --filter DenoisingStreamTests
```

| Check | What it establishes |
| --- | --- |
| Waveform parity | All 5,120 output samples from a deterministic voiced input, including the drained tail, match an independent reference to within 0.0001 absolute error. |
| Noise attenuation | For a seeded broadband-noise-plus-hum fixture, mean output power after warmup is below one tenth of mean input power. |
| Stream lifetime | Tests cover empty and short streams, frame indices, cancellation, invalid input, independent streams and retention of returned PCM. |
| Frame accounting | The bounded TLA+ model checks conservation, the six-frame backlog and completion after stop for sequences of up to 16 inputs. |

The package tests exercise the bundled model. The host integration has also been checked with noisy synthesized Japanese speech passed through to a recognizer. Validation to date covers Apple Silicon. Recognition accuracy across real meetings, Intel hardware and the minimum macOS version still need separate evaluation. See the [stream contract](SPEC.md) and [TLA+ model](Verification/MeetingDenoising.tla).

## License and model provenance

The Swift implementation is licensed under the [Apache License 2.0](LICENSE). The bundled model comes from Ceva's DPDFNet baseline and uses the single-frame graph optimizations from fast-dpdfnet. The model license, upstream revisions, transformation and SHA-256 hashes accompany the model. [Model notice](Sources/DPDFNet/Resources/DPDFNet/NOTICE.txt) · [Model license](Sources/DPDFNet/Resources/DPDFNet/LICENSE.txt).

The package pins a mirror of Microsoft's ONNX Runtime 1.24.2 Swift bindings. The bindings are unchanged and the contents of both repacked binary archives were checked file by file against the original Microsoft archives. [Pinned runtime distribution and license](https://github.com/seamsai/onnxruntime-swift-package-manager/tree/01a995342900e7b399fa600ce4ef0d28cc471cbb).
