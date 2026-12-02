import 'package:flutter/material.dart';
import '../shared/app_version_label.dart';

/// Shared by the first Flutter frame and register initialization.
class PosSplashScreen extends StatelessWidget {
  const PosSplashScreen({super.key, this.error});

  static const backgroundColor = Color(0xFFF5F5F5);
  static const logoAsset = 'assets/branding/pos_logo.png';

  final Widget? error;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: backgroundColor,
    body: Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF5F5F5), Color(0xFFE5E7E9)],
              ),
            ),
          ),
        ),
        const Positioned(
          top: -230,
          right: -190,
          child: _SplashAccent(
            size: 480,
            colors: [Color(0xFF17191C), Color(0xFF555B63)],
          ),
        ),
        const Positioned(
          bottom: -270,
          left: -180,
          child: _SplashAccent(
            size: 560,
            colors: [Color(0xFFBEC2C7), Color(0xFFE4E6E8)],
          ),
        ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Container(
                width: 360,
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 40,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAFAFA),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: Colors.white),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 48,
                      offset: Offset(0, 20),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(30),
                      child: Image.asset(
                        logoAsset,
                        width: 152,
                        height: 152,
                        semanticLabel: 'ePOS',
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'ePOS',
                      style: TextStyle(
                        color: Color(0xFF202328),
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const AppVersionLabel(),
                    const SizedBox(height: 28),
                    if (error case final error?)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: error,
                        ),
                      )
                    else
                      const SizedBox(
                        width: 112,
                        height: 3,
                        child: LinearProgressIndicator(
                          color: Color(0xFF393E45),
                          backgroundColor: Color(0xFFE0E2E5),
                          borderRadius: BorderRadius.all(Radius.circular(3)),
                          semanticsLabel: 'Starting ePOS',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _SplashAccent extends StatelessWidget {
  const _SplashAccent({required this.size, required this.colors});

  final double size;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ),
    ),
  );
}

class PosSplashApp extends StatelessWidget {
  const PosSplashApp({super.key, this.error});

  final Widget? error;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ePOS',
    debugShowCheckedModeBanner: false,
    home: PosSplashScreen(error: error),
  );
}
