import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app_navigation.dart';
import '../models/people.dart';
import '../theme_setting.dart';
import '../widgets/discipline_effects.dart';

/// Where the two pages come from. Only a test build changes it, to look at
/// pages that are not on the website yet
/// (`--dart-define=STORY_ORIGIN=http://localhost:5173`).
const _origin = String.fromEnvironment(
  'STORY_ORIGIN',
  defaultValue: websiteUrl,
);

/// The website's two 3D pages that the app shows inside itself, so both
/// products always tell the same story with the same animations.
enum WebStory {
  keynote('/keynote', 'Keynote', Color(0xFF040C2B), Color(0xFFF9C04C)),
  years(
    '/past-summits',
    'EAF over the years',
    Color(0xFF040F0A),
    Color(0xFF66C89B),
  );

  const WebStory(this.path, this.title, this.color, this.accent);

  final String path;
  final String title;

  /// The page's own dark background, and the color on its loading line.
  final Color color;
  final Color accent;

  /// The page's first picture, which the app shows until the page has drawn
  /// its own.
  String opening(StorySky sky) => switch (this) {
    WebStory.keynote => 'assets/images/story/keynote_${sky.name}.jpg',
    WebStory.years => 'assets/images/story/years_open.jpg',
  };
}

/// The sky over the bridge, worked out the way the website does
/// (`src/landing/skyTime.ts`): Light is always morning and Dark always night.
/// System goes by the clock.
enum StorySky { morning, day, evening, night }

StorySky storySky(ThemeMode mode, DateTime now) => switch (mode) {
  ThemeMode.light => StorySky.morning,
  ThemeMode.dark => StorySky.night,
  ThemeMode.system => switch (now.hour) {
    < 7 || >= 19 => StorySky.night,
    < 11 => StorySky.morning,
    < 16 => StorySky.day,
    _ => StorySky.evening,
  },
};

/// The page's address, with what it needs to fit this phone. Nothing about
/// the person is in it.
Uri storyUri(
  WebStory story, {
  required EdgeInsets insets,
  required ThemeMode theme,
}) => Uri.parse('$_origin${story.path}').replace(
  queryParameters: {
    'in-app': '1',
    'top': '${insets.top.round()}',
    'bottom': '${insets.bottom.round()}',
    'theme': theme.name,
  },
);

/// What to do with an address the page wants to go to.
enum StoryLink { stay, openOutside, refuse }

StoryLink storyLink(WebStory story, String address) {
  final uri = Uri.tryParse(address);
  final home = Uri.parse(_origin);
  if (uri == null || uri.userInfo.isNotEmpty) return StoryLink.refuse;
  final ours =
      uri.scheme == home.scheme &&
      uri.host == home.host &&
      uri.port == home.port;
  if (ours && uri.path == story.path) return StoryLink.stay;
  final outside =
      (ours && uri.path == '/keynote/flyer.jpg') ||
      address == 'https://www.openstreetmap.org/copyright';
  return outside ? StoryLink.openOutside : StoryLink.refuse;
}

/// Opens [story] as a circle growing out of the card that was tapped
/// ([from]'s center).
void openWebStory(BuildContext context, WebStory story, {BuildContext? from}) {
  final size = MediaQuery.sizeOf(context);
  final sky = storySky(themeSetting.value, DateTime.now());
  var origin = size.center(Offset.zero);
  final box = from?.findRenderObject();
  if (box is RenderBox && box.hasSize) {
    origin = box.localToGlobal(box.size.center(Offset.zero));
  }
  HapticFeedback.mediumImpact();
  // Decoded before the circle opens, so it never opens onto a flat color.
  unawaited(precacheImage(AssetImage(story.opening(sky)), context));
  Navigator.of(context).push(
    DisciplinePortalRoute<void>(
      origin: origin,
      color: story.color,
      fadeIn: false,
      builder: (_) => WebStoryScreen(story: story, sky: sky),
    ),
  );
}

/// One of the website's 3D pages, full screen. The app adds the opening
/// picture, the close button, haptics and the error screen; the page (website
/// `src/lib/inApp.ts`) leaves out its menu and footer and says what it is
/// doing through the `SummitApp` channel.
class WebStoryScreen extends StatefulWidget {
  const WebStoryScreen({super.key, required this.story, required this.sky});

  final WebStory story;
  final StorySky sky;

  @override
  State<WebStoryScreen> createState() => WebStoryScreenState();
}

@visibleForTesting
class WebStoryScreenState extends State<WebStoryScreen>
    with SingleTickerProviderStateMixin {
  /// How long a page may take before the app says it didn't load.
  static const _patience = Duration(seconds: 25);

  WebViewController? _controller;
  Timer? _giveUp;
  bool _started = false;
  bool _drawn = false;
  bool _open = false;
  bool _failed = false;

  /// A photo is open over the page, with its own close button.
  bool _covered = false;
  double _progress = 0;
  double _swipe = 0;
  DateTime _lastTick = DateTime(0);

  /// The opening picture settling into place. The page takes over only once
  /// it is still, so the two line up.
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _settle.value = 1;
    } else {
      _settle.forward().whenCompleteOrCancel(_openWhenReady);
    }
    // No web view in widget tests.
    if (WebViewPlatform.instance != null) {
      // The page never needs the camera or microphone.
      _controller = WebViewController(onPermissionRequest: (r) => r.deny())
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(widget.story.color)
        ..setVerticalScrollBarEnabled(false)
        ..setOverScrollMode(WebViewOverScrollMode.never)
        ..enableZoom(false)
        ..addJavaScriptChannel(
          'SummitApp',
          onMessageReceived: (m) => onMessage(m.message),
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) => _follow(request.url),
            onUrlChange: (change) => _onUrlChange(change.url),
            onProgress: (p) {
              if (mounted && !_drawn) setState(() => _progress = p / 100);
            },
            onHttpError: (e) {
              if (e.request?.uri.path == widget.story.path) _fail();
            },
            onWebResourceError: (e) {
              if (e.isForMainFrame ?? false) _fail();
            },
          ),
        );
    }
    _load();
  }

  void _load() {
    _giveUp?.cancel();
    _giveUp = Timer(_patience, _fail);
    _controller?.loadRequest(
      storyUri(
        widget.story,
        insets: MediaQuery.viewPaddingOf(context),
        theme: themeSetting.value,
      ),
    );
  }

  void _retry() {
    HapticFeedback.selectionClick();
    setState(() {
      _failed = false;
      _progress = 0;
    });
    _load();
  }

  void _fail() {
    if (!mounted || _failed || _drawn) return;
    _giveUp?.cancel();
    setState(() => _failed = true);
  }

  NavigationDecision _follow(String address) {
    switch (storyLink(widget.story, address)) {
      case StoryLink.stay:
        return NavigationDecision.navigate;
      case StoryLink.openOutside:
        unawaited(
          launchUrl(Uri.parse(address), mode: LaunchMode.inAppBrowserView),
        );
      case StoryLink.refuse:
        break;
    }
    return NavigationDecision.prevent;
  }

  /// The website's own links change the address without asking first.
  void _onUrlChange(String? address) {
    if (!mounted || address == null || address == 'about:blank') return;
    if (storyLink(widget.story, address) != StoryLink.stay) _close();
  }

  /// The six things the page can say; anything else is ignored.
  @visibleForTesting
  void onMessage(String message) {
    if (!mounted) return;
    switch (message) {
      case 'ready':
        if (_drawn || _failed) return;
        _giveUp?.cancel();
        setState(() {
          _drawn = true;
          _progress = 1;
        });
        _openWhenReady();
      case 'failed':
        _fail();
      case 'tick':
        final now = DateTime.now();
        if (now.difference(_lastTick).inMilliseconds < 120) return;
        _lastTick = now;
        HapticFeedback.selectionClick();
      case 'explore':
        HapticFeedback.selectionClick();
        Navigator.of(context).popUntil((route) => route.isFirst);
        rootTab.value = kDiscoverTabIndex;
      case 'covered':
        setState(() => _covered = true);
      case 'uncovered':
        setState(() => _covered = false);
    }
  }

  void _openWhenReady() {
    if (!mounted || _open || !_drawn || !_settle.isCompleted) return;
    setState(() => _open = true);
    HapticFeedback.lightImpact();
    _controller?.runJavaScript('window.summitOpen && window.summitOpen()');
  }

  void _close() => Navigator.of(context).maybePop();

  /// Android's Back puts an open photo away first.
  void _closePhoto() {
    _controller?.runJavaScript(
      "document.dispatchEvent(new KeyboardEvent('keydown', "
      "{key: 'Escape', bubbles: true}))",
    );
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final controller = _controller;
    final still = MediaQuery.disableAnimationsOf(context);
    final safe = MediaQuery.viewPaddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: !_covered,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _closePhoto();
        },
        child: Scaffold(
          backgroundColor: story.color,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (controller != null && !_failed)
                ExcludeSemantics(
                  excluding: !_open,
                  child: WebViewWidget(controller: controller),
                ),
              IgnorePointer(
                ignoring: _open,
                child: AnimatedOpacity(
                  opacity: _open ? 0 : 1,
                  duration: Duration(milliseconds: still ? 200 : 750),
                  curve: Curves.easeInOut,
                  child: _Opening(
                    picture: story.opening(widget.sky),
                    color: story.color,
                    accent: story.accent,
                    settle: _settle,
                    progress: _failed || _drawn ? null : _progress,
                    dim: _failed,
                  ),
                ),
              ),
              if (_failed) _LoadFailed(accent: story.accent, onRetry: _retry),
              // Swipe back from the left edge (the portal route has no
              // built-in back gesture).
              if (!_covered)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 20,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onHorizontalDragStart: (_) => _swipe = 0,
                    onHorizontalDragUpdate: (e) => _swipe += e.delta.dx,
                    onHorizontalDragEnd: (e) {
                      if (_swipe > 70 || (e.primaryVelocity ?? 0) > 500) {
                        _close();
                      }
                    },
                  ),
                ),
              // In the row the website keeps free for it.
              Positioned(
                left: safe.left + 12,
                top: safe.top + 5,
                child: IgnorePointer(
                  ignoring: _covered,
                  child: AnimatedOpacity(
                    opacity: _covered ? 0 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: _CloseButton(color: story.color, onTap: _close),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The page's first picture, settling into place, with a line that fills as
/// the page loads.
class _Opening extends StatelessWidget {
  const _Opening({
    required this.picture,
    required this.color,
    required this.accent,
    required this.settle,
    required this.progress,
    required this.dim,
  });

  final String picture;
  final Color color;
  final Color accent;
  final Animation<double> settle;

  /// Null hides the line.
  final double? progress;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final loaded = progress == null || progress! >= 1;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: color),
        AnimatedBuilder(
          animation: settle,
          builder: (context, child) => Transform.scale(
            scale: 1.12 - .12 * Curves.easeOutCubic.transform(settle.value),
            child: child,
          ),
          child: Image.asset(
            picture,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          ),
        ),
        AnimatedOpacity(
          opacity: dim ? .72 : 0,
          duration: const Duration(milliseconds: 250),
          child: ColoredBox(color: color),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom + 40,
          child: Center(
            child: AnimatedBuilder(
              animation: settle,
              // Only once it is clear the page needs a moment.
              builder: (context, child) => AnimatedOpacity(
                opacity: progress != null && settle.isCompleted ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                child: child,
              ),
              child: Semantics(
                label: progress == null ? null : 'Loading',
                child: SizedBox(
                  width: 112,
                  height: 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: ColoredBox(
                      color: Colors.white.withValues(alpha: .22),
                      child: TweenAnimationBuilder<double>(
                        // The page's files take it half way. Drawing the 3D
                        // scene says nothing until it is done, so from there
                        // it slows down instead of stopping.
                        tween: Tween(
                          end: loaded ? .96 : .06 + .44 * (progress ?? 0),
                        ),
                        duration: Duration(milliseconds: loaded ? 7000 : 400),
                        curve: loaded ? Curves.easeOutQuart : Curves.easeOut,
                        builder: (_, v, _) => FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: v,
                          child: ColoredBox(color: accent),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.accent, required this.onRetry});

  final Color accent;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            "This page didn't load",
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Check your connection and try again.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: .85),
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
              minimumSize: const Size(140, 48),
            ),
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: color.withValues(alpha: .85),
    shape: const CircleBorder(),
    clipBehavior: Clip.antiAlias,
    child: IconButton(
      tooltip: 'Close',
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
      onPressed: onTap,
    ),
  );
}
