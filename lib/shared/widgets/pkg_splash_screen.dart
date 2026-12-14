import 'dart:async';

import 'package:flutter/material.dart';

import 'pkg_logo.dart';

/// Feedback only: the router/auth controller still decides when startup ends.
class PkgSplashScreen extends StatefulWidget {
  const PkgSplashScreen({super.key});

  @override
  State<PkgSplashScreen> createState() => _PkgSplashScreenState();
}

class _PkgSplashScreenState extends State<PkgSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  late final Animation<double> _scale;
  late final Timer _feedbackTimer;
  bool _showFeedback = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _scale = Tween<double>(begin: 0.92, end: 1.04).animate(
      _pulse.drive(CurveTween(curve: Curves.easeInOut)),
    );
    _feedbackTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _showFeedback = true);
    });
  }

  @override
  void dispose() {
    _feedbackTimer.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (MediaQuery.disableAnimationsOf(context))
                  const PkgLogo(size: 132)
                else
                  ScaleTransition(scale: _scale, child: const PkgLogo(size: 132)),
                const SizedBox(height: 28),
                Text(
                  'PKG Panunggangan',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 20),
                const SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(minHeight: 3),
                ),
                if (_showFeedback) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: const Text(
                      'Sedang memeriksa sesi. Jika masih menunggu, periksa koneksi internet Anda.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
