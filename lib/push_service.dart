import 'dart:async';
import 'dart:io' show Platform;

// getToken, onTokenRefresh and deleteToken are deprecated in firebase_messaging
// 17 in favor of register() and Installation IDs, which need a separate opt-in
// and a different send target. The token calls still work and match the
// token target send-push uses, so they stay until that move is made.
// ignore_for_file: deprecated_member_use

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_navigation.dart';
import 'backend/service_locator.dart';
import 'firebase_options.dart';
import 'widgets/in_app_banner.dart';

/// Push notifications through Firebase Cloud Messaging (APNs on iPhone).
///
/// The backend sends one push per new note in the bell (see
/// supabase/push_notifications.sql and the send-push Edge Function). This side:
///
/// * asks the phone for permission once, the first time the app opens signed
///   in, and never again (after a no, the Notifications row in Profile opens
///   the phone's own settings);
/// * saves this phone's token for the signed-in account, and removes it on
///   sign-out;
/// * opens the post's tab or the bell when a push is tapped, like the in-app
///   banner does;
/// * while the app is open, shows the in-app banner instead of a system
///   notification. Posts and personal notices already get that banner from
///   Realtime (they have an announcement), so only reminders and messages from
///   Send a notification get one here, and nothing shows twice.
///
/// Live backend on iOS and Android only. Demo mode, web and tests never touch
/// Firebase.
class PushService {
  static const _askedKey = 'push_permission_asked';

  bool _listening = false;
  bool _signedIn = false;
  String? _savedToken;
  String? _savedFor;
  RemoteMessage? _pendingTap;
  final _subs = <StreamSubscription<Object?>>[];

  bool get _supported =>
      backendInfo.isLive && !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  String get _platform => Platform.isIOS ? 'ios' : 'android';

  /// Called when the signed-in app opens ([RootNav]). Safe to call again.
  Future<void> start() async {
    if (!_supported) return;
    _signedIn = true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      final messaging = FirebaseMessaging.instance;
      if (!_listening) {
        _listening = true;
        _subs
          ..add(FirebaseMessaging.onMessage.listen(_onForeground))
          ..add(FirebaseMessaging.onMessageOpenedApp.listen(_onTap))
          ..add(messaging.onTokenRefresh.listen(_save));
        // The push that launched the app from closed, if any.
        final initial = await messaging.getInitialMessage();
        if (initial != null) _onTap(initial);
      }
      await _askOnce(messaging);
      // Saved even if they said no: the phone drops pushes that are turned
      // off, and turning them on later in Settings then just works.
      final token = await _token(messaging);
      if (token != null) await _save(token);
    } catch (e) {
      if (kDebugMode) debugPrint('Push setup failed: $e');
    }
  }

  /// Called just before sign-out, while still signed in: removes this phone's
  /// token from the account and resets it, so the next person on this phone
  /// gets a fresh one. Never throws.
  Future<void> stop() async {
    _signedIn = false;
    _pendingTap = null;
    if (!_supported || Firebase.apps.isEmpty) return;
    final token = _savedToken;
    _savedToken = null;
    try {
      // Sign-out never waits on this for long.
      await () async {
        if (token != null) await deviceTokensRepository.unregister(token);
        // Even if the call above failed (offline), the old token stops
        // working, and the backend drops it the next time it's used.
        await FirebaseMessaging.instance.deleteToken();
      }().timeout(const Duration(seconds: 5));
    } catch (e) {
      if (kDebugMode) debugPrint('Push sign-out failed: $e');
    }
  }

  /// Whether the phone lets the app show notifications. Asks first if it
  /// never has (Android 13 and up, before the first prompt). True where push
  /// doesn't apply (demo mode, web), so nothing nags there.
  Future<bool> phoneAllows() async {
    if (!_supported || Firebase.apps.isEmpty) return true;
    try {
      final messaging = FirebaseMessaging.instance;
      var settings = await messaging.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.notDetermined) {
        settings = await messaging.requestPermission();
      }
      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return true;
    }
  }

  /// A tap that arrived before the bell could open (the app was launched by
  /// it). [RootNav] calls this once it's on screen.
  void openPendingTap() {
    final m = _pendingTap;
    _pendingTap = null;
    if (m != null) _onTap(m);
  }

  Future<void> _askOnce(FirebaseMessaging messaging) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) ?? false) return;
    await prefs.setBool(_askedKey, true);
    await messaging.requestPermission();
  }

  /// The FCM token. On iPhone it needs the APNs token first, which can take a
  /// moment after launch.
  Future<String?> _token(FirebaseMessaging messaging) async {
    if (Platform.isIOS) {
      for (var i = 0; i < 10; i++) {
        if (await messaging.getAPNSToken() != null) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (await messaging.getAPNSToken() == null) return null;
    }
    return messaging.getToken();
  }

  /// Saved again for each account: a sign-in that expired never ran [stop], so
  /// the phone would otherwise stay with whoever used it before.
  Future<void> _save(String token) async {
    final user = authService.currentUser?.id;
    if (!_signedIn || (token == _savedToken && user == _savedFor)) return;
    // Not saved (offline): the next time the app comes back tries again.
    if (!await deviceTokensRepository.register(token, _platform)) return;
    _savedToken = token;
    _savedFor = user;
  }

  void _onForeground(RemoteMessage m) {
    if (!needsForegroundBanner(m.data)) return;
    final n = m.notification;
    if (n == null) return;
    inAppBanner.show(
      BannerMessage(
        title: n.title ?? '',
        body: n.body ?? '',
        onTap: () => openNotifications?.call(),
      ),
    );
  }

  /// Whether Realtime won't banner this push itself.
  @visibleForTesting
  static bool needsForegroundBanner(Map<String, dynamic> data) =>
      data['announcement_id'] == null;

  /// A post opens News; anything else (a personal notice, a reminder) opens
  /// the bell's list, which opens the session or post from there.
  void _onTap(RemoteMessage m) {
    if (!_signedIn) return;
    final open = m.data['kind'] == 'announcement'
        ? openNews
        : openNotifications;
    if (open == null) {
      _pendingTap = m;
      return;
    }
    // After the current frame, so this also works while RootNav is building.
    WidgetsBinding.instance.addPostFrameCallback((_) => open());
    WidgetsBinding.instance.scheduleFrame();
  }
}

final pushService = PushService();
