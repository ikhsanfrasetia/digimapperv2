import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../domain/services/camera_stream_service.dart';

enum CameraStreamStatus {
  uninitialized,
  permissionDenied,
  initializing,
  ready,
  streaming,
  error,
}

class CameraStreamState {
  final CameraStreamStatus status;
  final String? errorMessage;
  final double fps;

  const CameraStreamState({
    this.status = CameraStreamStatus.uninitialized,
    this.errorMessage,
    this.fps = 0.0,
  });

  CameraStreamState copyWith({
    CameraStreamStatus? status,
    String? errorMessage,
    double? fps,
  }) {
    return CameraStreamState(
      status: status ?? this.status,
      errorMessage: errorMessage,
      fps: fps ?? this.fps,
    );
  }
}

final cameraStreamServiceProvider = Provider<CameraStreamService>((ref) {
  final service = CameraStreamService();
  ref.onDispose(() {
    service.dispose();
  });
  return service;
});

final cameraStreamProvider = StateNotifierProvider.autoDispose<CameraStreamNotifier, CameraStreamState>((ref) {
  final service = ref.watch(cameraStreamServiceProvider);
  return CameraStreamNotifier(service);
});

class CameraStreamNotifier extends StateNotifier<CameraStreamState> {
  final CameraStreamService _service;

  CameraStreamNotifier(this._service) : super(const CameraStreamState());

  Future<bool> initializeCamera() async {
    state = state.copyWith(status: CameraStreamStatus.initializing, errorMessage: null);

    // 1. Check camera permission
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      state = state.copyWith(
        status: CameraStreamStatus.permissionDenied,
        errorMessage: 'Camera permission denied by user',
      );
      return false;
    }

    // 2. Initialize camera sensor
    try {
      await _service.initialize();
      state = state.copyWith(
        status: CameraStreamStatus.ready,
        fps: _service.currentCameraFps,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        status: CameraStreamStatus.error,
        errorMessage: e.toString(),
      );
      return false;
    }
  }

  void updateFps(double fps) {
    state = state.copyWith(fps: fps);
  }
}
