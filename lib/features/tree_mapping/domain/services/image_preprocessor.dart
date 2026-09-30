import 'dart:typed_data';
import 'package:camera/camera.dart';

class TensorImageBuffer {
  final Uint8List rgbBytes;
  final int width;
  final int height;
  final int channels; // 3 for RGB

  const TensorImageBuffer({
    required this.rgbBytes,
    required this.width,
    required this.height,
    this.channels = 3,
  });
}

/// Abstract contract for camera frame image preprocessing.
abstract class ImagePreprocessor {
  Future<TensorImageBuffer> process({
    required CameraImage cameraImage,
    required int targetWidth,
    required int targetHeight,
    int rotationDegrees = 90,
  });

  void dispose();
}

/// High-performance pure-Dart implementation for YUV420 to RGB tensor downsampling
/// with upright portrait rotation (90° clockwise) and zero-allocation per frame.
class DefaultImagePreprocessor implements ImagePreprocessor {
  Uint8List? _reusableBuffer;

  // Cached coordinate mapping tables
  int _lastSrcWidth = 0;
  int _lastSrcHeight = 0;
  int _lastTargetWidth = 0;
  int _lastTargetHeight = 0;
  Int32List? _syTable;
  Int32List? _sxTable;

  @override
  Future<TensorImageBuffer> process({
    required CameraImage cameraImage,
    required int targetWidth,
    required int targetHeight,
    int rotationDegrees = 90,
  }) async {
    final int bufferSize = targetWidth * targetHeight * 3;
    if (_reusableBuffer == null || _reusableBuffer!.length != bufferSize) {
      _reusableBuffer = Uint8List(bufferSize);
    }

    final out = _reusableBuffer!;
    final int srcWidth = cameraImage.width;
    final int srcHeight = cameraImage.height;

    final yPlane = cameraImage.planes[0].bytes;
    final uPlane = cameraImage.planes.length > 1 ? cameraImage.planes[1].bytes : null;
    final vPlane = cameraImage.planes.length > 2 ? cameraImage.planes[2].bytes : null;

    final int yRowStride = cameraImage.planes[0].bytesPerRow;
    final int uvRowStride = cameraImage.planes.length > 1 ? cameraImage.planes[1].bytesPerRow : srcWidth;
    final int uvPixelStride = cameraImage.planes.length > 1 ? (cameraImage.planes[1].bytesPerPixel ?? 1) : 1;

    // Cache/recalculate coordinate mapping tables
    if (_syTable == null ||
        _lastSrcWidth != srcWidth ||
        _lastSrcHeight != srcHeight ||
        _lastTargetWidth != targetWidth ||
        _lastTargetHeight != targetHeight) {
      _lastSrcWidth = srcWidth;
      _lastSrcHeight = srcHeight;
      _lastTargetWidth = targetWidth;
      _lastTargetHeight = targetHeight;

      _syTable = Int32List(targetWidth);
      for (int tx = 0; tx < targetWidth; tx++) {
        _syTable![tx] = ((tx * srcHeight) ~/ targetWidth).clamp(0, srcHeight - 1);
      }

      _sxTable = Int32List(targetHeight);
      for (int ty = 0; ty < targetHeight; ty++) {
        _sxTable![ty] = (srcWidth - 1 - ((ty * srcWidth) ~/ targetHeight)).clamp(0, srcWidth - 1);
      }
    }

    final syTable = _syTable!;
    final sxTable = _sxTable!;
    int outIdx = 0;

    if (rotationDegrees == 90) {
      // 90° Clockwise Rotation:
      // Phone is Portrait, Camera Sensor is Landscape (e.g. 640x480).
      // Portrait X (0..targetWidth-1) maps along Sensor Height (sy = 0..srcHeight-1)
      // Portrait Y (0..targetHeight-1) maps along Sensor Width (sx = srcWidth-1..0)
      for (int ty = 0; ty < targetHeight; ty++) {
        final int sx = sxTable[ty];
        final int sxHalf = sx >> 1;
        final int uvPixelOffset = sxHalf * uvPixelStride;

        for (int tx = 0; tx < targetWidth; tx++) {
          final int sy = syTable[tx];
          final int yRowOffset = sy * yRowStride;
          final int yVal = yPlane[yRowOffset + sx];

          int uVal = 128;
          int vVal = 128;
          if (uPlane != null && vPlane != null) {
            final int uvOffset = (sy >> 1) * uvRowStride + uvPixelOffset;
            if (uvOffset < uPlane.length && uvOffset < vPlane.length) {
              uVal = uPlane[uvOffset];
              vVal = vPlane[uvOffset];
            }
          }

          // Fast Integer BT.601 YUV -> RGB
          final int c = yVal - 16;
          final int d = uVal - 128;
          final int e = vVal - 128;

          out[outIdx++] = ((298 * c + 409 * e + 128) >> 8).clamp(0, 255);
          out[outIdx++] = ((298 * c - 100 * d - 208 * e + 128) >> 8).clamp(0, 255);
          out[outIdx++] = ((298 * c + 516 * d + 128) >> 8).clamp(0, 255);
        }
      }
    } else {
      // 0° Unrotated direct sampling
      for (int ty = 0; ty < targetHeight; ty++) {
        final int sy = ((ty * srcHeight) ~/ targetHeight).clamp(0, srcHeight - 1);
        final int yRowOffset = sy * yRowStride;

        for (int tx = 0; tx < targetWidth; tx++) {
          final int sx = ((tx * srcWidth) ~/ targetWidth).clamp(0, srcWidth - 1);
          final int yVal = yPlane[yRowOffset + sx];

          int uVal = 128;
          int vVal = 128;
          if (uPlane != null && vPlane != null) {
            final int uvOffset = (sy >> 1) * uvRowStride + (sx >> 1) * uvPixelStride;
            if (uvOffset < uPlane.length && uvOffset < vPlane.length) {
              uVal = uPlane[uvOffset];
              vVal = vPlane[uvOffset];
            }
          }

          final int c = yVal - 16;
          final int d = uVal - 128;
          final int e = vVal - 128;

          out[outIdx++] = ((298 * c + 409 * e + 128) >> 8).clamp(0, 255);
          out[outIdx++] = ((298 * c - 100 * d - 208 * e + 128) >> 8).clamp(0, 255);
          out[outIdx++] = ((298 * c + 516 * d + 128) >> 8).clamp(0, 255);
        }
      }
    }

    return TensorImageBuffer(
      rgbBytes: out,
      width: targetWidth,
      height: targetHeight,
      channels: 3,
    );
  }

  @override
  void dispose() {
    _reusableBuffer = null;
    _syTable = null;
    _sxTable = null;
  }
}

