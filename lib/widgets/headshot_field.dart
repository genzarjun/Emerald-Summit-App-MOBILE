import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../backend/auth_service.dart';
import '../backend/service_locator.dart';
import '../screens/team_profile_screen.dart' show pickShrunkPhoto;

/// An expert's headshot: from the camera roll, or the photo on their LinkedIn
/// (which connects first when it isn't yet). Used at sign-up, in Change role
/// and in Edit profile; the website's is `src/components/ExpertPhotoInput.tsx`.
class HeadshotField extends StatefulWidget {
  const HeadshotField({
    super.key,
    required this.url,
    this.photo,
    required this.onPhoto,
    required this.onBusy,
    required this.onError,
    this.enabled = true,
    this.signingUp = false,
  });

  /// The one saved or just uploaded.
  final String? url;

  /// The same photo when it was picked here, to show it without a download.
  final Uint8List? photo;
  final void Function(String url, Uint8List photo) onPhoto;
  final ValueChanged<bool> onBusy;

  /// A message to show, or null to clear the last one.
  final ValueChanged<String?> onError;
  final bool enabled;

  /// On its own sign-up screen: bigger, and it can be skipped.
  final bool signingUp;

  @override
  State<HeadshotField> createState() => _HeadshotFieldState();
}

class _HeadshotFieldState extends State<HeadshotField> {
  /// Shown while it uploads.
  Uint8List? _uploading;

  /// LinkedIn is open in the browser, for its photo.
  bool _connecting = false;
  late final StreamSubscription<void> _auth;

  @override
  void initState() {
    super.initState();
    _auth = authService.authStateChanges.listen(
      (_) => _linkedInBack(),
      onError: (Object e) {
        if (!_connecting || !mounted) return;
        setState(() => _connecting = false);
        widget.onError(
          e is AuthFailure ? e.message : "Couldn't connect LinkedIn.",
        );
      },
    );
  }

  @override
  void dispose() {
    _auth.cancel();
    super.dispose();
  }

  Future<void> _pick() async {
    final bytes = await pickShrunkPhoto();
    if (bytes != null) await _upload(bytes);
  }

  LinkedInPhoto? get _linkedIn {
    final auth = authService;
    return auth is LinkedInPhoto && auth.supportsLinkedIn ? auth : null;
  }

  Future<void> _useLinkedIn() async {
    final linkedIn = _linkedIn!;
    if (linkedIn.hasLinkedIn) return _copyLinkedInPhoto();
    setState(() => _connecting = true);
    widget.onError(null);
    try {
      await linkedIn.connectLinkedIn();
    } on AuthFailure catch (e) {
      if (!mounted) return;
      setState(() => _connecting = false);
      widget.onError(e.message);
    }
  }

  /// Back from LinkedIn, signed in as before and with LinkedIn connected.
  void _linkedInBack() {
    if (!_connecting || !mounted || !(_linkedIn?.hasLinkedIn ?? false)) return;
    setState(() => _connecting = false);
    _copyLinkedInPhoto();
  }

  Future<void> _copyLinkedInPhoto() async {
    final linkedIn = _linkedIn!;
    if (!linkedIn.hasLinkedInPhoto) {
      widget.onError('Your LinkedIn has no photo to use. Choose one instead.');
      return;
    }
    widget.onError(null);
    widget.onBusy(true);
    Uint8List? bytes;
    String? error;
    try {
      bytes = await linkedIn.fetchLinkedInPhoto();
    } on AuthFailure catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    widget.onBusy(false);
    widget.onError(error);
    if (bytes != null) await _upload(bytes);
  }

  Future<void> _upload(Uint8List bytes) async {
    final uid = authService.currentUser?.id ?? appState.profile?.id;
    if (uid == null || !mounted) return;
    widget.onError(null);
    widget.onBusy(true);
    setState(() => _uploading = bytes);
    String? url;
    try {
      url = await peopleRepository.uploadPhoto('expert_photos', uid, bytes);
    } catch (_) {
      // Said below.
    }
    if (!mounted) return;
    setState(() => _uploading = null);
    widget.onBusy(false);
    if (url == null) {
      widget.onError(
        widget.signingUp
            ? "Couldn't upload that photo. Try again, or skip for now."
            : "Couldn't upload that photo. Try again.",
      );
    } else {
      HapticFeedback.mediumImpact();
      widget.onPhoto(url, bytes);
    }
  }

  Widget _picture(ColorScheme scheme, double size) {
    final bytes = _uploading ?? widget.photo;
    final url = widget.url ?? '';
    final Widget empty = Icon(
      widget.signingUp ? Icons.add_a_photo_outlined : Icons.person_outline,
      size: size * .28,
      color: scheme.primary,
    );
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .2),
        color: scheme.primary.withValues(alpha: .1),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .2),
        border: Border.all(
          color: scheme.primary.withValues(alpha: .4),
          width: widget.signingUp ? 2 : 1,
        ),
      ),
      child: bytes != null
          ? Image.memory(bytes, fit: BoxFit.cover, semanticLabel: 'Your photo')
          : url.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => empty,
            )
          : empty,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final has = widget.photo != null || (widget.url ?? '').isNotEmpty;
    final onPick = widget.enabled ? _pick : null;
    final linkedIn = _linkedIn == null
        ? null
        : TextButton.icon(
            onPressed: widget.enabled ? _useLinkedIn : null,
            icon: const _LinkedInMark(),
            label: const Text('Use my LinkedIn photo'),
          );
    if (widget.signingUp) {
      return Column(
        children: [
          GestureDetector(
            excludeFromSemantics: true,
            onTap: onPick,
            child: _picture(scheme, 160),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onPick,
            child: Text(has ? 'Change photo' : 'Choose a photo'),
          ),
          ?linkedIn,
        ],
      );
    }
    return Row(
      children: [
        _picture(scheme, 72),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton.icon(
                onPressed: onPick,
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(has ? 'Change headshot' : 'Add a headshot'),
              ),
              ?linkedIn,
            ],
          ),
        ),
      ],
    );
  }
}

/// LinkedIn's "in", drawn small beside the words.
class _LinkedInMark extends StatelessWidget {
  const _LinkedInMark();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF0A66C2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        'in',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontSize: 13,
          height: 1,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}
