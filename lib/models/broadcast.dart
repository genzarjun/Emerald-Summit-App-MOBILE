import 'dart:convert';

/// How a notification to everyone goes out.
enum BroadcastChannel {
  email('Email'),
  push('Push'),
  both('Both');

  const BroadcastChannel(this.label);
  final String label;

  bool get hasEmail => this != push;
  bool get hasPush => this != email;
}

/// A notification to everyone, as the admin wrote it.
class BroadcastDraft {
  const BroadcastDraft({
    required this.channel,
    this.subject = '',
    this.html = '',
    this.pushTitle = '',
    this.pushBody = '',
  });

  final BroadcastChannel channel;
  final String subject;
  final String html;
  final String pushTitle;
  final String pushBody;

  /// What has to be typed out before a send: the subject, or a push's title.
  String get confirmText => channel.hasEmail ? subject : pushTitle;

  /// What the `broadcast` function takes: only the parts being sent.
  Map<String, String> toMap() => {
    if (channel.hasEmail) ...{'subject': subject, 'html': html},
    if (channel.hasPush) ...{'push_title': pushTitle, 'push_body': pushBody},
  };
}

/// One past send, from `broadcast_history` (supabase/broadcasts.sql).
class BroadcastRecord {
  const BroadcastRecord({
    required this.id,
    required this.createdAt,
    this.senderName,
    this.subject,
    this.pushTitle,
    this.pushCount,
    this.sent = 0,
    this.waiting = 0,
    this.unsure = 0,
    this.failed = 0,
  });

  factory BroadcastRecord.fromMap(Map<String, dynamic> m) {
    int count(String key) => (m[key] as num?)?.toInt() ?? 0;
    return BroadcastRecord(
      id: m['id'] as String,
      createdAt: DateTime.parse(m['created_at'] as String).toLocal(),
      senderName: m['sender_name'] as String?,
      subject: m['subject'] as String?,
      pushTitle: m['push_title'] as String?,
      pushCount: (m['push_count'] as num?)?.toInt(),
      sent: count('sent'),
      waiting: count('waiting'),
      unsure: count('unsure'),
      failed: count('failed'),
    );
  }

  final String id;
  final DateTime createdAt;
  final String? senderName;
  final String? subject;
  final String? pushTitle;
  final int? pushCount;
  final int sent;

  /// Not emailed yet; Finish sending picks these up.
  final int waiting;

  /// Handed over with no clear answer, so they may have gone out.
  final int unsure;
  final int failed;

  String get title => subject ?? pushTitle ?? 'Notification';

  /// "Emailed 99 people. 2 failed."
  String get summary => [
    if (subject != null) 'Emailed $sent ${sent == 1 ? 'person' : 'people'}.',
    if (pushTitle != null)
      'Push sent to ${pushCount ?? 0} ${pushCount == 1 ? 'person' : 'people'}.',
    if (waiting > 0) '$waiting still waiting.',
    if (failed > 0) '$failed failed.',
    if (unsure > 0) '$unsure may not have arrived.',
  ].join(' ');
}

/// What the screen needs before anything is sent.
class BroadcastStatus {
  const BroadcastStatus({
    required this.emailCount,
    required this.pushEnabled,
    this.pushCount = 0,
    this.bellCount = 0,
    this.history = const [],
  });

  final int emailCount;
  final bool pushEnabled;

  /// Who gets a push on their phone, and who sees it in the bell.
  final int pushCount;
  final int bellCount;
  final List<BroadcastRecord> history;
}

/// Why a send didn't happen or stopped, worded for the admin.
class BroadcastException implements Exception {
  const BroadcastException(this.message);

  factory BroadcastException.fromCode(String? code, {bool test = false}) =>
      BroadcastException(switch (code) {
        'admins_only' || 'not_signed_in' => 'Only organizers can send this.',
        'test_account' => "Test accounts can't send this. Use your own.",
        'push_off' => 'Push notifications are off for now.',
        'bad_subject' => 'The subject is missing or too long.',
        'bad_html' => "The HTML is missing, too long, or isn't HTML.",
        'bad_push' => 'The push title or message is missing or too long.',
        'email_not_configured' => "Email isn't set up on the server.",
        _ when test => "Couldn't send the test. Try again.",
        _ =>
          "Couldn't confirm that. Check Sent on the previous page before "
              'you try again.',
      });

  final String message;
  @override
  String toString() => message;
}

/// The Summit's email design, for the preview. The same text is in
/// supabase/functions/_shared/email.ts, which every real email uses.
const emailCardOpen = '''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#EEF5F1">
  <div style="font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;color:#16211C;font-size:16px;line-height:1.5;max-width:560px;margin:0 auto;padding:32px 24px;background:#ffffff">
    ''';
const emailCardClose = '''

  </div>
</body></html>''';
const emailCardFooter = '''

    <p style="margin:32px 0 0;color:#5b6b63;font-size:13px">You're getting this email because you have an Emerald Summit '27 account.<br><a href="{unsubscribe}" style="color:#5b6b63;text-decoration:underline">Unsubscribe</a><br>Emerald High School Academic Foundation<br>4101 Dublin Blvd, Ste F323, Dublin, CA 94568</p>''';

/// For pasted HTML with a link of its own but no address (ADDRESS_FOOTER).
const emailCardAddress = '''

    <p style="margin:32px 0 0;color:#5b6b63;font-size:13px">Emerald High School Academic Foundation<br>4101 Dublin Blvd, Ste F323, Dublin, CA 94568</p>''';

/// Added to a whole page that has no {unsubscribe} link. The same text is
/// FOOTER in supabase/functions/broadcast/render.ts, which does the real send.
const broadcastEmailFooter =
    '''<div style="max-width:560px;margin:0 auto;padding:16px 24px 32px;font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:1.5;color:#5b6b63">You're getting this email because you have an Emerald Summit '27 account.<br><a href="{unsubscribe}" style="color:#5b6b63;text-decoration:underline">Unsubscribe</a><br>Emerald High School Academic Foundation<br>4101 Dublin Blvd, Ste F323, Dublin, CA 94568</div>''';

/// Added to a whole page that has its own link but not our address
/// (FOOTER_ADDRESS in the same file).
const broadcastEmailAddress =
    '''<div style="max-width:560px;margin:0 auto;padding:16px 24px 32px;font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:1.5;color:#5b6b63">Emerald High School Academic Foundation<br>4101 Dublin Blvd, Ste F323, Dublin, CA 94568</div>''';

/// Whether pasted HTML is a page of its own, which keeps its own design.
final _wholePage = RegExp(
  r'<(!doctype|html|head|body)[\s>]',
  caseSensitive: false,
);
final _address = RegExp(r'4101\s+dublin\s+bl', caseSensitive: false);
final _unsubscribe = RegExp(r'\{\s*unsubscribe\s*\}', caseSensitive: false);

/// `{first name}` and `{name}`, filled in like the server does. With no name
/// the placeholder goes, along with the space before it.
String fillBroadcastName(String text, String fullName) {
  final full = fullName.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (full.isEmpty) {
    return text.replaceAll(
      RegExp(r'\s*\{\s*(first\s*)?name\s*\}', caseSensitive: false),
      '',
    );
  }
  return text
      .replaceAllMapped(
        RegExp(r'\{\s*first\s*name\s*\}', caseSensitive: false),
        (_) => full.split(' ').first,
      )
      .replaceAllMapped(
        RegExp(r'\{\s*name\s*\}', caseSensitive: false),
        (_) => full,
      );
}

/// Whether [text] was typed out. Capitals, punctuation and emoji don't count;
/// every word does.
bool typedOut(String typed, String text) {
  String words(String v) => v
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
  return words(text).isEmpty
      ? typed.trim() == text.trim()
      : words(typed) == words(text);
}

/// A mistyped placeholder, like "{first name" or "{first_name}", which would go
/// out as it is.
bool hasBrokenPlaceholder(String text) => RegExp(
  r'\{\s*(first|name\b|unsub)',
  caseSensitive: false,
).hasMatch(fillBroadcastName(text, 'A').replaceAll(_unsubscribe, ''));

/// [html] as [fullName] would get it, for the preview: in the Summit's email
/// design, unless it is a whole page.
String renderBroadcastEmail(String html, String fullName) {
  final hasLink = _unsubscribe.hasMatch(html);
  final hasAddress = _address.hasMatch(html);
  var out = html;
  if (!_wholePage.hasMatch(html)) {
    final footer = !hasLink
        ? emailCardFooter
        : hasAddress
        ? ''
        : emailCardAddress;
    out = '$emailCardOpen$html$footer$emailCardClose';
  } else if (!hasLink || !hasAddress) {
    final footer = hasLink ? broadcastEmailAddress : broadcastEmailFooter;
    final end = out.toLowerCase().lastIndexOf('</body>');
    out = end < 0 ? '$out$footer' : out.replaceRange(end, end, footer);
  }
  return fillBroadcastName(
    out,
    const HtmlEscape().convert(fullName),
  ).replaceAll(_unsubscribe, '#');
}

/// The part of a push message a phone shows: the first paragraph, up to 200
/// characters (send-push trims the same way; the bell keeps all of it).
String pushPreviewBody(String body) {
  final first = body
      .split(RegExp(r'\n\s*\n'))
      .map((p) => p.trim())
      .firstWhere((p) => p.isNotEmpty, orElse: () => '');
  // By whole characters, so an emoji is never cut in half.
  final chars = first.runes;
  return chars.length > 200
      ? '${String.fromCharCodes(chars.take(199)).trimRight()}…'
      : first;
}

/// What posting an announcement would do, for the page that comes before it
/// (the announcement-email function): [people] get it in the app, [phones] of
/// them as a push ([pushTitle], [pushBody]) and [emails] by email ([subject],
/// [html]).
class AnnouncementReview {
  const AnnouncementReview({
    required this.people,
    required this.emails,
    this.phones = 0,
    this.subject = '',
    this.html = '',
    this.pushTitle = '',
    this.pushBody = '',
  });

  final int people;
  final int emails;
  final int phones;
  final String subject;
  final String html;
  final String pushTitle;
  final String pushBody;
}
