import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/user_profile.dart';

/// Saves like the sample backend, or fails every save.
class _Profiles implements ProfileRepository {
  _Profiles(this._inner, {this.fail = false});
  final ProfileRepository _inner;
  final bool fail;
  final saved = <Map<String, dynamic>>[];

  @override
  Future<void> patch(Map<String, dynamic> fields) async {
    if (fail) throw StateError('offline');
    saved.add(fields);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);

  @override
  Future<UserProfile?> fetchMine() => _inner.fetchMine();
}

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
  });
  tearDown(() => appState.profile = null);

  void useProfiles(_Profiles p) => getIt
    ..unregister<ProfileRepository>()
    ..registerSingleton<ProfileRepository>(p);

  test('push is on by default, from the profile row', () {
    expect(UserProfile.fromMap({'id': 'u1'}).pushEnabled, isTrue);
    expect(
      UserProfile.fromMap({'id': 'u1', 'notifications_enabled': false})
          .pushEnabled,
      isFalse,
    );
    expect(UserProfile(id: 'u1', email: 'a@b.c').toMap(),
        isNot(contains('notifications_enabled')));
  });

  test('turning push off saves it on the account', () async {
    final profiles = _Profiles(getIt<ProfileRepository>());
    useProfiles(profiles);
    appState.profile = UserProfile(id: 'u1', email: 'a@b.c');

    await appState.setPushEnabled(false);

    expect(appState.pushEnabled, isFalse);
    expect(profiles.saved, [
      {'notifications_enabled': false},
    ]);
  });

  test('Email updates is on by default and saves its own column', () async {
    expect(UserProfile.fromMap({'id': 'u1'}).emailUpdates, isTrue);
    expect(
      UserProfile.fromMap({'id': 'u1', 'email_updates': false}).emailUpdates,
      isFalse,
    );
    expect(UserProfile(id: 'u1', email: 'a@b.c').toMap(),
        isNot(contains('email_updates')));

    final profiles = _Profiles(getIt<ProfileRepository>());
    useProfiles(profiles);
    appState.profile = UserProfile(id: 'u1', email: 'a@b.c');
    await appState.setEmailUpdates(false);
    expect(appState.emailUpdates, isFalse);
    expect(appState.pushEnabled, isTrue);
    expect(profiles.saved, [
      {'email_updates': false},
    ]);
  });

  test('a failed save puts the Email updates switch back', () async {
    useProfiles(_Profiles(getIt<ProfileRepository>(), fail: true));
    appState.profile = UserProfile(id: 'u1', email: 'a@b.c');

    await expectLater(appState.setEmailUpdates(false), throwsStateError);
    expect(appState.emailUpdates, isTrue);
  });

  test('a failed save puts the switch back', () async {
    useProfiles(_Profiles(getIt<ProfileRepository>(), fail: true));
    appState.profile = UserProfile(id: 'u1', email: 'a@b.c');

    await expectLater(appState.setPushEnabled(false), throwsStateError);
    expect(appState.pushEnabled, isTrue);
  });
}
