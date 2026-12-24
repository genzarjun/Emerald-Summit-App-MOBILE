import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'archie_screen.dart';

/// The Archie chat is built but switched off for now. Flip this to true to
/// put [ArchieScreen] back in the Archie tab. The server is off too
/// (`ARCHIE_ENABLED`): follow the README's "Archie chat" steps first.
const bool kArchieChatEnabled = false;

/// The Archie tab: the chat when [kArchieChatEnabled], else a short
/// "Archie is coming" page.
class ArchieTab extends StatelessWidget {
  const ArchieTab({super.key});

  @override
  Widget build(BuildContext context) =>
      kArchieChatEnabled ? const ArchieScreen() : const ArchieComingScreen();
}

class ArchieComingScreen extends StatefulWidget {
  const ArchieComingScreen({super.key});

  @override
  State<ArchieComingScreen> createState() => _ArchieComingScreenState();
}

class _ArchieComingScreenState extends State<ArchieComingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();
  int _boops = 0;

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  void _boop() {
    HapticFeedback.lightImpact();
    setState(() => _boops++);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final background = dark ? Colors.black : const Color(0xFFF3F8F5);
    final glow = dark ? const Color(0xFF0E7A57) : const Color(0xFF8FDDB8);
    return ColoredBox(
      color: background,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: _boop,
                  child: AnimatedBuilder(
                    animation: _float,
                    builder: (context, child) {
                      final a = _float.value * math.pi * 2;
                      return Transform.translate(
                        offset: Offset(0, math.sin(a) * 8),
                        child: Transform.rotate(
                          angle: math.sin(a + 1) * .04,
                          child: child,
                        ),
                      );
                    },
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(_boops),
                      tween: Tween(begin: _boops == 0 ? 1 : .86, end: 1),
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.elasticOut,
                      builder: (context, s, child) =>
                          Transform.scale(scale: s, child: child),
                      child: Container(
                        width: 168,
                        height: 168,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              glow.withValues(alpha: .55),
                              glow.withValues(alpha: 0),
                            ],
                          ),
                        ),
                        padding: const EdgeInsets.all(18),
                        child: Image.asset('assets/branding/archie.png'),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Archie is coming',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  "Archie the aero will answer your Summit questions right "
                  "here. It isn't open yet, so check back closer to the "
                  'Summit.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
