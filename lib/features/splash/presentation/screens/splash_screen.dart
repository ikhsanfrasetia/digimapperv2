import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../auth/presentation/screens/app_gate_screen.dart';

/// Plantation Field GIS Animated Splash Screen for DigiMapper.
/// Features high-resolution oil palm plantation background,
/// approved DigiMapper branding, animated bouncing location pin,
/// and smooth progress bar indicator.
class DigiMapperSplashScreen extends ConsumerStatefulWidget {
  const DigiMapperSplashScreen({super.key});

  @override
  ConsumerState<DigiMapperSplashScreen> createState() => _DigiMapperSplashScreenState();
}

class _DigiMapperSplashScreenState extends ConsumerState<DigiMapperSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _pinController;
  late final Animation<double> _bounceAnimation;

  late final AnimationController _progressController;
  late final Animation<double> _progressAnimation;

  @override
  void initState() {
    super.initState();

    // 1. Subtle location pin bounce (UP -> DOWN -> UP -> DOWN)
    _pinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );

    _bounceAnimation = Tween<double>(begin: 0.0, end: 8.0).animate(
      CurvedAnimation(
        parent: _pinController,
        curve: Curves.easeInOutCubic,
      ),
    );

    _pinController.repeat(reverse: true);

    // 2. Smooth loading progress indicator animation
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    _progressAnimation = Tween<double>(begin: 0.15, end: 0.95).animate(
      CurvedAnimation(
        parent: _progressController,
        curve: Curves.easeInOut,
      ),
    );

    _progressController.forward();

    // 3. Application initialization
    _initializeApp();
  }

  @override
  void dispose() {
    _pinController.dispose();
    _progressController.dispose();
    super.dispose();
  }

  Future<void> _initializeApp() async {
    // Enforce smooth minimum display duration (1.5s) while app initializes
    final minDuration = Future.delayed(const Duration(milliseconds: 1500));

    await minDuration;

    if (!mounted) return;

    // Smooth fade transition to AppGateScreen
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (context, animation, secondaryAnimation) => const AppGateScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: animation,
            child: child,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final brandWidth = (screenSize.width * 0.58).clamp(200.0, 260.0);
    final brandHeight = brandWidth; // 1:1 aspect ratio container

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1. High-Resolution Plantation Field Background
            Image.asset(
              'assets/branding/digimapper_splash_background.png',
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (context, error, stackTrace) => Container(
                color: const Color(0xFF116834),
              ),
            ),

            // 2. Foreground Branding & Content Area
            SafeArea(
              child: Column(
                children: [
                  const Spacer(flex: 2),

                  // Upper-Middle Logo & Animated Pin Area
                  Center(
                    child: SizedBox(
                      width: brandWidth,
                      height: brandHeight,
                      child: AnimatedBuilder(
                        animation: _bounceAnimation,
                        builder: (context, child) {
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              // Static D Map Logo Base + Wordmark + Tagline
                              Image.asset(
                                'assets/branding/digimapper_base.png',
                                width: brandWidth,
                                height: brandHeight,
                                fit: BoxFit.contain,
                              ),

                              // Animated Location Pin (Subtle vertical jump)
                              Positioned(
                                left: (389.0 / 1024.0) * brandWidth,
                                top: (242.0 / 1024.0) * brandWidth - _bounceAnimation.value,
                                width: (256.0 / 1024.0) * brandWidth,
                                height: (256.0 / 1024.0) * brandWidth,
                                child: Image.asset(
                                  'assets/branding/digimapper_pin.png',
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),

                  const Spacer(flex: 5),

                  // Bottom Loading Progress Bar & Status Text
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 48.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Rounded Horizontal Progress Bar
                        Container(
                          width: (screenSize.width * 0.72).clamp(240.0, 300.0),
                          height: 9.0,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(10.0),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.2),
                                blurRadius: 6.0,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: AnimatedBuilder(
                            animation: _progressAnimation,
                            builder: (context, child) {
                              return FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: _progressAnimation.value,
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10.0),
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF10B981), // DigiMapper Teal
                                        Color(0xFF84CC16), // DigiMapper Lime
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),

                        const SizedBox(height: 12.0),

                        // Loading Status Caption
                        const Text(
                          'Memuat aplikasi...',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                            shadows: [
                              Shadow(
                                color: Colors.black54,
                                blurRadius: 6.0,
                                offset: Offset(0, 1.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(flex: 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
