import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'discipline_vibe.dart';

/// "Did you know?" facts for whole-screen waits, from the website's
/// src/models/loadingFacts.ts. Every one repeats something the app or site
/// already says.
const summitLoadingFacts = [
  "Emerald Summit '27 is on Saturday, January 23, 2027, at Emerald High "
      'School in Dublin, CA.',
  'The Summit is 100% free to attend.',
  "The Summit is the Tri-Valley's largest student-led conference.",
  'Six disciplines, one day: TechVerse, VentureVerse, BioSphere, NovaSphere, '
      'CivicVerse and ImagineX.',
  'The Summit is STEAM+: science, technology, engineering, arts and math, '
      'plus business and law.',
  'There are 20+ tracks at the Summit, and 30+ visiting experts.',
  'The Summit values collaboration over competition. There are no judges or '
      'winners, just ideas, teamwork and feedback.',
  'Students bring work in progress to the Summit and leave with a clearer '
      'path forward for their ideas.',
  'CivicVerse brings law and civics to the Summit, including Mock Trial.',
  'VentureVerse has an Entrepreneurship Shark Tank track.',
  'The Summit is an initiative of the EHS Academic Foundation (EAF).',
  "The Summit's app was 100% built by Emerald High School students.",
  'The Summit runs from 9 AM to 5 PM, all on one campus: Emerald High.',
];

/// A whole-screen wait, like the website's: the Summit logo with the six
/// disciplines' colors circling it and a fact that changes every 5 seconds.
/// After 15 seconds it says it's slow and, given [onRetry], offers Try again.
class SummitLoading extends StatefulWidget {
  const SummitLoading({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  State<SummitLoading> createState() => _SummitLoadingState();
}

class _SummitLoadingState extends State<SummitLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  )..repeat();
  late int _fact = math.Random().nextInt(summitLoadingFacts.length);
  int _seconds = 0;
  Timer? _timer;

  static const _colors = [
    DisciplineVibe.techVerse,
    DisciplineVibe.ventureVerse,
    DisciplineVibe.bioSphere,
    DisciplineVibe.novaSphere,
    DisciplineVibe.civicVerse,
    DisciplineVibe.imagineX,
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _seconds++;
        if (_seconds % 5 == 0) {
          _fact = (_fact + 1) % summitLoadingFacts.length;
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 132,
                  height: 132,
                  child: AnimatedBuilder(
                    animation: _spin,
                    builder: (context, child) => Stack(
                      alignment: Alignment.center,
                      children: [
                        child!,
                        for (var i = 0; i < _colors.length; i++)
                          Transform.translate(
                            offset: Offset.fromDirection(
                              (still ? 0 : _spin.value) * math.pi * 2 +
                                  i * math.pi / 3,
                              58,
                            ),
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: _colors[i].accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/branding/logo.png',
                      width: 76,
                      height: 76,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Did you know?',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: Text(
                    summitLoadingFacts[_fact],
                    key: ValueKey(_fact),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
                if (_seconds >= 15) ...[
                  const SizedBox(height: 24),
                  Text(
                    'This is taking longer than usual.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (widget.onRetry != null)
                    TextButton(
                      onPressed: widget.onRetry,
                      child: const Text('Try again'),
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
