import 'dart:async';

import 'package:flutter/material.dart';

/// A whole-screen wait: a plain spinner. After 15 seconds it says it's slow
/// and, given [onRetry], offers Try again.
class SummitLoading extends StatefulWidget {
  const SummitLoading({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  State<SummitLoading> createState() => _SummitLoadingState();
}

class _SummitLoadingState extends State<SummitLoading> {
  Timer? _slow;
  bool _isSlow = false;

  @override
  void initState() {
    super.initState();
    _slow = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _isSlow = true);
    });
  }

  @override
  void dispose() {
    _slow?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox.square(
                dimension: 32,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  semanticsLabel: 'Loading',
                ),
              ),
              if (_isSlow) ...[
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
    );
  }
}
