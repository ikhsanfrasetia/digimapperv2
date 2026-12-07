import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/services/firebase_service.dart';
import 'core/services/app_restart.dart';
import 'core/theme/app_theme.dart';
import 'features/map/presentation/screens/map_screen.dart';
import 'features/data_hub/presentation/screens/data_hub_screen.dart';
import 'features/gnss/presentation/screens/gnss_dashboard_screen.dart';
import 'features/settings/presentation/screens/settings_screen.dart';
import 'features/auth/domain/services/device_identity_service.dart';
import 'features/splash/presentation/screens/splash_screen.dart';
import 'features/auth/presentation/widgets/trial_access_boundary.dart';
import 'features/tracking/domain/providers/tracking_providers.dart';
import 'features/tracking/domain/services/background_tracking_service.dart';
import 'features/tracking/presentation/widgets/tracking_permission_checklist_sheet.dart';
import 'package:geolocator/geolocator.dart';

final navigationTabIndexProvider = StateProvider<int>((ref) => 0);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseService.initialize();
  await BackgroundTrackingService.initialize();
  await DeviceIdentityService.initialize();
  // A new ProviderScope (fresh state) is created when another account signs
  // in, see AppRestart / UserWorkspaceGate.
  runApp(
    ValueListenableBuilder<int>(
      valueListenable: AppRestart.epoch,
      builder: (context, epoch, _) => ProviderScope(
        key: ValueKey('app_$epoch'),
        child: const DigiMapperApp(),
      ),
    ),
  );
}

class DigiMapperApp extends StatelessWidget {
  const DigiMapperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DigiMapper',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      builder: (context, child) => TrialAccessBoundary(child: child!),
      home: const DigiMapperSplashScreen(),
    );
  }
}

class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen>
    with WidgetsBindingObserver {
  StreamSubscription<ServiceStatus>? _gpsStatusSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPermissions();
      _startGpsStatusListener();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gpsStatusSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Background tracking continues independently in the foreground service.
    // UI lifecycle detachment does NOT stop the tracking recording.
  }

  void _startGpsStatusListener() {
    _gpsStatusSubscription = Geolocator.getServiceStatusStream().listen((
      status,
    ) {
      if (!mounted) return;
      if (status == ServiceStatus.disabled) {
        _showGpsSnackBar();
      } else {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }
    });
  }

  void _showGpsSnackBar() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'GPS nonaktif. Harap aktifkan GPS untuk akurasi posisi & tracking.',
        ),
        backgroundColor: Colors.redAccent,
        duration: const Duration(days: 1),
        action: SnackBarAction(
          label: 'Aktifkan',
          textColor: Colors.white,
          onPressed: Geolocator.openLocationSettings,
        ),
      ),
    );
  }

  Future<void> _checkPermissions() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        _showGpsSnackBar();
      }
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Izin akses lokasi ditolak.')),
          );
        }
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Izin lokasi diblokir permanen. Harap izinkan melalui Pengaturan aplikasi.',
            ),
            action: SnackBarAction(
              label: 'Pengaturan',
              onPressed: Geolocator.openAppSettings,
            ),
          ),
        );
      }
      return;
    }

    if (permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse) {
      ref.invalidate(currentLocationProvider);
    }

    if (Platform.isAndroid &&
        mounted &&
        !ref.read(hasShownStartupChecklistProvider)) {
      const adapter = DeviceTrackingPermissionAdapter();
      final snap = await adapter.checkSnapshot();
      if (!mounted) return;
      if (!snap.locationAlways || !snap.ignoreBatteryOptimizations) {
        ref.read(hasShownStartupChecklistProvider.notifier).state = true;
        final outcome = await TrackingPermissionChecklistSheet.show(
          context,
          isStartFlow: false,
          adapter: adapter,
        );
        if (outcome.snapshot != null && !outcome.snapshot!.recommendedGranted) {
          ref.read(hasSkippedRecommendedPermissionsProvider.notifier).state =
              true;
        }
      }
    }
  }

  static const List<Widget> _screens = [
    MapScreen(),
    DataHubScreen(),
    GnssDashboardScreen(),
    SettingsScreen(),
  ];

  void _onItemTapped(int index) {
    ref.read(navigationTabIndexProvider.notifier).state = index;
    if (index == 1) {
      ref.invalidate(tracksProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = ref.watch(navigationTabIndexProvider);

    return Scaffold(
      body: IndexedStack(index: selectedIndex, children: _screens),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
        ),
        child: NavigationBar(
          height: 64,
          selectedIndex: selectedIndex,
          onDestinationSelected: _onItemTapped,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map),
              label: 'Peta',
            ),
            NavigationDestination(
              icon: Icon(Icons.folder_outlined),
              selectedIcon: Icon(Icons.folder),
              label: 'Data',
            ),
            NavigationDestination(
              icon: Icon(Icons.satellite_alt_outlined),
              selectedIcon: Icon(Icons.satellite_alt),
              label: 'GNSS',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Pengaturan',
            ),
          ],
        ),
      ),
    );
  }
}
