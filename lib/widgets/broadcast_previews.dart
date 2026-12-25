import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/broadcast.dart';

/// An email's HTML, drawn by the phone's own browser engine. Scripts don't
/// run and links don't open, as in a mail app's preview.
class EmailHtmlPreview extends StatefulWidget {
  const EmailHtmlPreview({
    super.key,
    required this.html,
    this.scrollsInPage = false,
  });

  /// Already filled in by [renderBroadcastEmail].
  final String html;

  /// Set when the page around it scrolls too, so a drag that starts on the
  /// email scrolls the email.
  final bool scrollsInPage;

  @override
  State<EmailHtmlPreview> createState() => _EmailHtmlPreviewState();
}

class _EmailHtmlPreviewState extends State<EmailHtmlPreview> {
  WebViewController? _controller;

  @override
  void initState() {
    super.initState();
    // No web view in widget tests.
    if (WebViewPlatform.instance == null) return;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              request.url.startsWith('about:') ||
                  request.url.startsWith('data:')
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
        ),
      )
      ..loadHtmlString(_phoneWidth(widget.html));
  }

  /// Mail apps fit an email to the phone. A web view only does with this tag.
  static String _phoneWidth(String html) {
    if (RegExp(
      r'''name\s*=\s*["']?viewport''',
      caseSensitive: false,
    ).hasMatch(html)) {
      return html;
    }
    const tag =
        '<meta name="viewport" content="width=device-width,initial-scale=1">';
    final head = RegExp(
      r'<head(\s[^>]*)?>',
      caseSensitive: false,
    ).firstMatch(html);
    return head == null
        ? '<!doctype html><html><head><meta charset="utf-8">$tag</head>$html</html>'
        : html.replaceRange(head.end, head.end, tag);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return ColoredBox(
      color: Colors.white,
      child: controller == null
          ? const SizedBox.expand()
          : WebViewWidget(
              controller: controller,
              gestureRecognizers: {
                if (widget.scrollsInPage)
                  Factory<OneSequenceGestureRecognizer>(
                    EagerGestureRecognizer.new,
                  ),
              },
            ),
    );
  }
}

/// Roughly how a phone shows a push: app icon, title, message.
class PushPreview extends StatelessWidget {
  const PushPreview({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shownBody = pushPreviewBody(body);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Image.asset(
              'assets/branding/logo.png',
              width: 40,
              height: 40,
              excludeFromSemantics: true,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        title.trim().isEmpty ? 'Title' : title.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'now',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Text(
                  shownBody.isEmpty ? 'Message' : shownBody,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
