import 'package:flutter/material.dart';

/// The Emerald Summit logo: the round dragon badge (assets/branding/logo.png),
/// the same mark as the app icon and the sign-in screen. Every branded spot
/// in the app uses this; there is no other Summit mark.
class SummitLogo extends StatelessWidget {
  const SummitLogo({super.key, this.size = 96});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .18),
              blurRadius: size * .12,
              offset: Offset(0, size * .04),
            ),
          ],
        ),
        child: ClipOval(
          child: Image.asset(
            'assets/branding/logo.png',
            fit: BoxFit.cover,
            // Decode near the shown size, not the 1024px master.
            cacheWidth: (size * 3).round(),
            semanticLabel: 'Emerald Summit logo',
          ),
        ),
      ),
    );
  }
}
