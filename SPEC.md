# Streaming speech enhancement

A stream belongs to one serial caller for one continuous recording. The package owns its model, coefficients and inference state. Its client owns the capture device, echo cancellation, speech admission and recognition.

| Operation | Contract |
| --- | --- |
| Initialize | Load the bundled, licensed FP32 baseline and allocate independent state. Propagate resource and inference failures. |
| Append | Accept 480 finite mono Float samples at 48 kHz. Return at most one 160-sample, 16 kHz frame with its original zero-based hop index. Invalid input leaves the stream usable. |
| Finish | Emit the remaining zero to six frames in order and close the stream. Each accepted input owns exactly one output. |
| Failure | Cancellation or a processing failure closes the stream. A closed stream rejects further input. Returned PCM is owned by the caller. |

The bounded frame-accounting model in Verification checks ordering and drain across stop. Numerical verification compares every output sample, including the tail, against the original graph and an independent whole-signal FIR/FFT. Stationary noise, invalid inputs and separate stream lifetimes have executable tests.
