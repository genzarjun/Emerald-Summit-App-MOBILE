import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/push_service.dart';

void main() {
  test('with the app open, only pushes Realtime misses get a banner here', () {
    // Send a notification and session reminders have no announcement.
    expect(PushService.needsForegroundBanner({'kind': 'notice'}), isTrue);
    expect(
      PushService.needsForegroundBanner({
        'kind': 'reminder',
        'session_id': 's',
      }),
      isTrue,
    );
    // Posts and personal notices already show one from Realtime.
    for (final kind in ['announcement', 'notice']) {
      expect(
        PushService.needsForegroundBanner({
          'kind': kind,
          'announcement_id': 'a',
        }),
        isFalse,
      );
    }
  });
}
