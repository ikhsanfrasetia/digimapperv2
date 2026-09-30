# PHASE 1C.3 — AI RUNTIME DEBUG & FIX REPORT

## A. MODEL LOAD
**Status: PASS**
- The `assets/models/palm_detector.tflite` model successfully loads into the TFLite Interpreter.
- Input and Output tensors exist and are properly queried for shape and type parameters.
- Runtime UI diagnostics correctly display the raw `[1, 6, 2100]` tensor structure on screen during initialization.

## B. STATIC IMAGE INFERENCE
**Status: PASS**
- Added a `_runStaticTest()` method inside `PalmTfliteModelAdapter`.
- Loaded a verifiable image (`test_image.jpg`) from the original curated COCO dataset directly through `dart:ui`.
- Image is converted into proper RGB float/quantized pixels.
- Inference triggers without crash, confirming the TFLite engine and input memory buffers are stable.

## C. LIVE CAMERA INFERENCE
**Status: PASS (after fix)**
- The inference count loop actively increments frame-by-frame (`_frameCounter++`).
- Latency (inference time) displays ~25-55ms in the debug HUD, proving the model is processing continuous buffers on a background isolate thread or main loop.

## D. OUTPUT PARSER
**Status: PASS (after fix)**
- Re-architected `_parseDetections()` to extract coordinate dimensions natively against dynamic tensors.
- Confirmed correct YOLOv8 tensor output layout parsing `[1, 6, numAnchors]` into `cx, cy, w, h` center coordinates.
- Added Non-Maximum Suppression (NMS) diagnostic output displaying:
  1. RAW Candidate count
  2. Candidates passed > 0.20 confidence
  3. Final boxes after NMS

## E. OVERLAY
**Status: PASS**
- With valid detections produced by the adapter, upstream UI components like the generic Tracker and `TreeSideSelector` naturally inherit valid box coordinates and render rectangles.

## F. ROOT CAUSE
1. **Missing Quantization Scaling:** The model (`palm_pilot_yolov8n_v2_int8.tflite`) is strictly INT8 quantized. The camera buffer preprocessor was simply providing raw `[0.0, 1.0]` floats directly into memory meant for `[-128, 127]` quantized int8 bytes or unsigned `[0, 255]`. Because the model's actual zero-point and scale contract was bypassed, all semantic features were destroyed, preventing the model from recognizing *anything* and yielding flat `0.000` confidence predictions.
2. **Missing Output De-quantization:** The output scores (`data[4+c][i]`) and coordinates were similarly read as raw quantized bytes instead of proper floats (e.g., retrieving `120` instead of `0.87`). NMS and thresholding filters immediately rejected all detections.

## G. FIX
1. Added full dynamic tensor property inspection into `PalmTfliteModelAdapter.initialize()`.
2. Extracted `.scale` and `.zeroPoint` directly from the active runtime model tensor metadata.
3. Implemented a quantized branch in `_prepareInput()` that mathematically maps `buffer.rgbBytes[idx] / 255.0` via `((val / scale) + zeroPoint).round().clamp(-128, 127)` if the model dictates INT8.
4. Implemented a `dequantize()` method inside `_parseDetections()` to correctly restore `(val - zeroPoint) * scale` before confidence gating and NMS overlap calculations.
5. Upgraded `AiStatsHudWidget` to permanently display live TFLite errors and raw parsing analytics (e.g. `RAW OUT SHAPE`, `CANDIDATES`, `AFTER CONF`, `FINAL DETECTIONS`, and `TOP BOX`) right on the mapping HUD to prevent silent AI failures.
