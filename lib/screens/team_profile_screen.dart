import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app_state.dart';
import '../backend/service_locator.dart';
import '../models/people.dart';
import '../widgets/team_card.dart';

/// Picks a photo, shrunk to at most 1200px on its long side as a JPEG, like
/// the website does before upload. Null when the person cancels.
Future<Uint8List?> pickShrunkPhoto() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1200,
    maxHeight: 1200,
    imageQuality: 85,
  );
  return file?.readAsBytes();
}

/// Profile's "Your Team profile" row, shown only when an organizer linked a
/// Summit Team profile to this account (team_accounts.sql).
class TeamProfileTile extends StatefulWidget {
  const TeamProfileTile({super.key});

  @override
  State<TeamProfileTile> createState() => _TeamProfileTileState();
}

class _TeamProfileTileState extends State<TeamProfileTile> {
  TeamProfile? _mine;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final mine = await peopleRepository.myTeamMember();
      if (mounted) setState(() => _mine = mine);
    } catch (_) {
      // No row: nothing to show.
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = _mine;
    if (mine == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(Icons.groups_outlined, color: scheme.primary),
      title: const Text('Your Team profile'),
      subtitle: Text(mine.role.isEmpty ? 'Summit Team' : mine.role),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        await openTeamProfile(context);
        _load();
      },
    );
  }
}

/// Opens the Team profile editor, or says the account has no Team profile.
/// Also used when the "You're on the Summit Team" notice is tapped.
Future<void> openTeamProfile(BuildContext context) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  TeamProfile? mine;
  try {
    mine = await peopleRepository.myTeamMember();
  } catch (_) {
    mine = null;
  }
  if (mine == null) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Your account is not linked to a Team profile.'),
      ),
    );
    return;
  }
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => TeamProfileScreen(member: mine!)),
  );
}

/// Edit the photo and bio on the Team profile linked to this account. The
/// name and role are set by organizers.
class TeamProfileScreen extends StatefulWidget {
  const TeamProfileScreen({super.key, required this.member});
  final TeamProfile member;

  @override
  State<TeamProfileScreen> createState() => _TeamProfileScreenState();
}

class _TeamProfileScreenState extends State<TeamProfileScreen> {
  late final _bio = TextEditingController(text: widget.member.bio);
  late String? _photoUrl = widget.member.photoUrl;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _bio.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final uid = appState.profile?.id;
    if (uid == null) return;
    final bytes = await pickShrunkPhoto();
    if (bytes == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final url = await peopleRepository.uploadPhoto('team_photos', uid, bytes);
      if (mounted) setState(() => _photoUrl = url);
    } catch (_) {
      if (mounted) {
        setState(() => _error = "Couldn't upload that photo. Try again.");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ok = await peopleRepository.editMyTeamProfile(
        _bio.text.trim(),
        _photoUrl,
      );
      if (!ok) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = 'Your account is no longer linked to this Team profile.';
        });
        return;
      }
      final uid = appState.profile?.id;
      if (uid != null) {
        peopleRepository.removeOtherPhotos('team_photos', uid, _photoUrl);
      }
      messenger.showSnackBar(
        const SnackBar(content: Text('Your Team profile is saved.')),
      );
      navigator.pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = "Couldn't save. Check your connection and try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = widget.member;
    final preview = TeamProfile(
      id: m.id,
      name: m.name,
      role: m.role,
      section: m.section,
      photoUrl: _photoUrl,
      bio: _bio.text,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Your Team profile')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'This is how you show on the Team pages of the app and the '
            'website. Organizers set your name and role.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          TeamCard(
            member: preview,
            accent: theme.colorScheme.primary,
            isPreview: true,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickPhoto,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(_photoUrl == null ? 'Add a photo' : 'Change photo'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _bio,
            minLines: 4,
            maxLines: 10,
            maxLength: 1200,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Bio',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save'),
          ),
        ],
      ),
    );
  }
}
