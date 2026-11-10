import 'package:flutter/foundation.dart';

/// Rebuilds the whole app with a fresh Riverpod container.
///
/// Used when another account signs in, so no provider keeps data of the
/// previous user in memory.
class AppRestart {
  AppRestart._();

  static final ValueNotifier<int> epoch = ValueNotifier<int>(0);

  static void restart() => epoch.value++;
}
