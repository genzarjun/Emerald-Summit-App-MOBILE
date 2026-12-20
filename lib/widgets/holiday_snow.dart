import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app_navigation.dart';

/// Snow falls on Home through the holidays: all of December and up to
/// January 9. From January 10 it's gone, with no update needed.
bool holidaySnowOn([DateTime? now]) {
  final d = now ?? DateTime.now();
  return d.month == 12 || (d.month == 1 && d.day < 10);
}

/// Home's snow, drawn with three.js (assets/snow/) in a see-through web view.
/// Sits behind Home's content and ignores touches. Nothing shows outside the
/// holidays, under Reduce Motion, or where web views aren't available (tests).
/// It pauses while another tab is open.
class HomeSnow extends StatefulWidget {
  const HomeSnow({super.key, this.now});

  /// For tests.
  final DateTime? now;

  @override
  State<HomeSnow> createState() => _HomeSnowState();
}

class _HomeSnowState extends State<HomeSnow> {
  WebViewController? _web;
  bool _ready = false;
  bool? _dark;

  bool get _wanted =>
      holidaySnowOn(widget.now) && WebViewPlatform.instance != null;

  @override
  void initState() {
    super.initState();
    rootTab.addListener(_onTab);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (!still && _wanted && _web == null) {
      _web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.transparent)
        ..enableZoom(false)
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {
              if (!mounted) return;
              _dark = null;
              _sendTheme();
              _onTab();
              setState(() => _ready = true);
            },
            // Only the bundled page; nothing leaves the app.
            onNavigationRequest: (r) => r.url.startsWith('file:')
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
          ),
        )
        ..loadFlutterAsset('assets/snow/index.html');
    }
    if (_ready) _sendTheme();
  }

  void _sendTheme() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark == _dark) return;
    _dark = dark;
    _web?.runJavaScript('window.snow && window.snow.setDark($dark)');
  }

  void _onTab() {
    if (!_ready) return;
    final call = rootTab.value == kHomeTabIndex ? 'resume' : 'pause';
    _web?.runJavaScript('window.snow && window.snow.$call()');
  }

  @override
  void dispose() {
    rootTab.removeListener(_onTab);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    if (web == null || MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: _ready ? 1 : 0,
          duration: const Duration(milliseconds: 900),
          child: WebViewWidget(controller: web),
        ),
      ),
    );
  }
}
