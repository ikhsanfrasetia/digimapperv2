# PHASE 1C.3.4 — INTERPRETER FIX & COMPACT DEBUG HUD REPORT

## 1. ASSET BYTE VERIFICATION
- **File:** `assets/models/palm_pilot_yolov8n_v2_int8.tflite`
- **Size:** 2,200,004 bytes
- **Header hex:** `54 46 4C 33 08 08 12 07 70 79 74 6F 72 63 68 1A`
- **ASCII Signature:** `TFL3` ✓ (valid TFLite FlatBuffer)
- **Note:** `palm_detector.tflite` is byte-identical (same file, duplicate name)

## 2. APK ASSET VERIFICATION
- `pubspec.yaml` declares `assets/models/` which includes both `.tflite` files
- `rootBundle.load('assets/models/palm_pilot_yolov8n_v2_int8.tflite')` confirmed working at runtime (bytes load successfully)

## 3. TFLITE RUNTIME VERSION
- **Package:** `tflite_flutter 0.12.1`
- **API:** Uses `Interpreter.fromAsset()` → `rootBundle.load()` → `Interpreter.fromBuffer()` → native `Model.fromBuffer()`
- The error `Invalid argument(s): Unable to create model from buffer` originates from the native C TFLite runtime rejecting the model buffer

## 4. INTERPRETER CREATION RESULT
- **Previous behavior:** `Interpreter.fromAsset()` threw exception, caught by `catch`, `_isReady` set to `false`
- **Bug:** Provider marked `engineStatus: 'READY'` BEFORE checking `detectorService.isReady`
- **Fix:** Provider now checks `detectorService.isReady` after `initialize()` and sets `MODEL_ERROR` state if false

## 5. ROOT CAUSE ANALYSIS
**TWO DISTINCT BUGS:**

### Bug A: False Telemetry
The `TreeDetectorNotifier` set `engineStatus: 'READY'` immediately after `await detectorService.initialize()` returned without throwing — but `initialize()` catches its own exceptions internally and sets `_isReady = false`. The provider never checked `isReady`. Then the camera callback incremented `_inferenceSuccessCount` after `detectObjects()` returned `[]` (which happens when `_isReady == false`) — counting an early-return as "success".

### Bug B: Interpreter Creation
`Interpreter.fromAsset()` → `Interpreter.fromBuffer()` fails with "Unable to create model from buffer". This is a native TFLite C API rejection. The model has valid `TFL3` signature but may contain operators or metadata that `tflite_flutter 0.12.1`'s bundled native library doesn't support.

**Fix implemented:** Dual-path creation (try `fromBuffer` first, fallback to `fromAsset`), with explicit byte verification (length, signature) before attempting interpreter creation. If both fail, exact errors from both paths are captured and displayed.

## 6. INPUT/OUTPUT TENSORS
Will be populated at runtime once interpreter creation succeeds. The adapter now logs:
```
IN: [shape] [type]
Q_IN: S=scale, ZP=zeroPoint
OUT: [shape] [type]
Q_OUT: S=scale, ZP=zeroPoint
```

## 7. TELEMETRY FIX
- `inferenceSuccessCount` now ONLY increments when `detectObjects()` completes AND `lastError` is empty
- `inferenceAttemptCount` increments BEFORE inference
- Camera callback skips inference entirely when `!detectorService.isReady`
- `cameraFrameCount` still increments regardless (for camera health monitoring)

## 8. MODEL READY STATE MACHINE
```
UNINITIALIZED → LOADING → LOADING_ASSET → ASSET_LOADED → CREATING_INTERPRETER → INTERPRETER_CREATED → READY
                                                                                                    ↘ ERROR
```
`engineStatus` is only `READY` when interpreter is confirmed non-null.
`engineStatus` is only `RUNNING` when inference actually executes.

## 9. STATIC TEST
- Now blocked with `STATIC TEST: BLOCKED - MODEL NOT READY` if interpreter is null
- Uses same `PalmTfliteModelAdapter` and same interpreter instance

## 10. COMPACT DEBUG HUD
- **Default view:** Single-line compact pill: `● AI RUNNING | 19 FPS | 52 ms | 0 OBJ | DEBUG`
- **Tap DEBUG:** Opens `DraggableScrollableSheet` bottom panel with full diagnostics
- Camera is no longer obscured by a large panel

## 11. STATUS
**INTERPRETER STATUS: PENDING RUNTIME VERIFICATION**

The model's `TFL3` signature is valid. The native TFLite runtime rejection needs device-level investigation. If the interpreter still fails after this fix, the next step is to check:
1. Whether `tflite_flutter 0.12.1` native libs support the YOLOv8n INT8 ops
2. Whether an XNNPack delegate or GPU delegate is needed
3. Whether the model needs re-export with compatible op set
