import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_navigation.dart';
import 'discipline_vibe.dart';
import 'summit_logo.dart';

/// The Summit logo and "Emerald Summit ’27", top right of every discipline
/// and track page. Those pages cover the tab bar, so this is the way straight
/// to Home (website `src/components/verse/SummitHomeLink.tsx`).
class SummitHomeLink extends StatelessWidget {
  const SummitHomeLink({super.key, required this.vibe, this.named = true});

  final DisciplineVibe vibe;

  /// False leaves just the logo, where the bar needs the room.
  final bool named;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Emerald Summit ’27, back to home',
    excludeSemantics: true,
    onTap: () => _goHome(context),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _goHome(context),
      child: Container(
        // A 48-point target around a 40-point pill, with the back button's
        // room left free.
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width - 64,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: vibe.surface.withValues(alpha: .7),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SummitLogo(size: 32),
                Flexible(
                  child: AnimatedSize(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.centerLeft,
                    child: !named
                        ? const SizedBox(height: 32)
                        : Padding(
                            padding: const EdgeInsets.only(left: 8, right: 10),
                            child: Text(
                              'Emerald Summit ’27',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.fade,
                              textScaler: MediaQuery.textScalerOf(context)
                                  .clamp(maxScaleFactor: 1.3),
                              style: TextStyle(
                                color: vibe.text,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  void _goHome(BuildContext context) {
    HapticFeedback.selectionClick();
    Navigator.of(context).popUntil((route) => route.isFirst);
    rootTab.value = 0;
  }
}
