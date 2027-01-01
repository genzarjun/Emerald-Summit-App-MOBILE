import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../backend/service_locator.dart';
import '../models/people.dart';
import 'team_profile_screen.dart' show pickShrunkPhoto;

/// Organizers: the Team page's people. Add someone, or change a name, role,
/// section, photo (from the camera roll) or bio. Website:
/// `src/pages/TeamProfilesPage.tsx`. Links to tracks and linking an account
/// stay on the website for now.
class TeamEditorScreen extends StatefulWidget {
  const TeamEditorScreen({super.key});

  @override
  State<TeamEditorScreen> createState() => _TeamEditorScreenState();
}

class _TeamEditorScreenState extends State<TeamEditorScreen> {
  List<AdminTeamMember>? _team;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await peopleRepository.adminTeam();
      if (mounted) {
        setState(() {
          _team = list;
          _error = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  Future<void> _open([AdminTeamMember? member]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => TeamMemberForm(member: member)),
    );
    if (changed == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final team = _team;
    return Scaffold(
      appBar: AppBar(title: const Text('Team')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(),
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Add a person'),
      ),
      body: _error
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text("Couldn't load the Team."),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            )
          : team == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  if (team.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No one is on the Team page yet.'),
                    ),
                  for (final section in TeamSection.values) ...[
                    if (team.any((m) => m.profile.section == section))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                        child: Text(
                          section.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    for (final m in [
                      ...team.where(
                        (m) =>
                            m.profile.section == section &&
                            m.profile.leadsSection,
                      ),
                      ...team.where(
                        (m) =>
                            m.profile.section == section &&
                            !m.profile.leadsSection,
                      ),
                    ])
                      ListTile(
                        leading: _Photo(url: m.profile.photoUrl, size: 44),
                        title: Text(m.profile.name),
                        subtitle: Text(
                          [
                            if (m.profile.role.isNotEmpty) m.profile.role,
                            if (m.profile.leadsSection) 'Leads the section',
                            if (m.accountEmail != null)
                              'Linked to ${m.accountEmail}',
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(m),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.url, required this.size, this.bytes});

  final String? url;
  final Uint8List? bytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final picked = bytes;
    final link = url;
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: picked != null
            ? Image.memory(picked, fit: BoxFit.cover)
            : link != null && link.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: link,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => _blank(scheme),
              )
            : _blank(scheme),
      ),
    );
  }

  Widget _blank(ColorScheme scheme) => ColoredBox(
    color: scheme.surfaceContainerHighest,
    child: Icon(Icons.person_outline, color: scheme.onSurfaceVariant),
  );
}

/// Adds or edits one Team profile.
class TeamMemberForm extends StatefulWidget {
  const TeamMemberForm({super.key, this.member});

  /// Null to add someone new.
  final AdminTeamMember? member;

  @override
  State<TeamMemberForm> createState() => _TeamMemberFormState();
}

class _TeamMemberFormState extends State<TeamMemberForm> {
  late final TeamProfile? _old = widget.member?.profile;
  late final _name = TextEditingController(text: _old?.name ?? '');
  late final _role = TextEditingController(text: _old?.role ?? '');
  late final _bio = TextEditingController(text: _old?.bio ?? '');
  late TeamSection _section = _old?.section ?? TeamSection.ambassadors;
  late bool _leads = _old?.leadsSection ?? false;
  late String? _photoUrl = _old?.photoUrl;

  /// New people's photos wait in a folder named for when the form opened,
  /// like the website (`team_photos/members/<id>/`).
  late final String _folder =
      'members/${_old?.id ?? 'new-${DateTime.now().millisecondsSinceEpoch}'}';
  Uint8List? _preview;
  bool _uploading = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final bytes = await pickShrunkPhoto();
    if (bytes == null || !mounted) return;
    setState(() {
      _preview = bytes;
      _uploading = true;
      _error = null;
    });
    try {
      final url = await peopleRepository.uploadPhoto(
        'team_photos',
        _folder,
        bytes,
      );
      if (mounted) setState(() => _photoUrl = url);
    } catch (_) {
      if (mounted) {
        setState(() {
          _preview = null;
          _error = "Couldn't upload that photo. Try again.";
        });
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Add their name.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await peopleRepository.saveTeamMember(
        _old?.id,
        name: name,
        role: _role.text.trim(),
        section: _section,
        leadsSection: _leads,
        photoUrl: _photoUrl,
        bio: _bio.text.trim(),
      );
      if (id == null) {
        messenger.showSnackBar(
          SnackBar(content: Text('${_old?.name} was removed meanwhile.')),
        );
      } else {
        if (_photoUrl != _old?.photoUrl) {
          // Old uploads in this person's folder aren't needed any more.
          peopleRepository.removeOtherPhotos('team_photos', _folder, _photoUrl);
        }
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              _old == null ? 'Added $name to the Team.' : 'Saved $name.',
            ),
          ),
        );
      }
      // Closed while it saved: there is nothing of ours left to pop.
      if (mounted) navigator.pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = "Couldn't save. Check your connection and try again.";
      });
    }
  }

  Future<void> _delete() async {
    final old = _old;
    if (old == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${old.name}?'),
        content: const Text(
          "They come off the Team page. This can't be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await peopleRepository.deleteTeamMember(old.id);
      messenger.showSnackBar(
        SnackBar(content: Text('Removed ${old.name} from the Team.')),
      );
      if (mounted) navigator.pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = "Couldn't remove them. Try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _saving || _uploading;
    final hasPhoto = _preview != null || (_photoUrl ?? '').isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(_old == null ? 'Add a person' : 'Edit ${_old.name}'),
        actions: [
          if (_old != null)
            IconButton(
              tooltip: 'Remove from the Team',
              onPressed: busy ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _Photo(url: _photoUrl, bytes: _preview, size: 112),
                  if (_uploading) const CircularProgressIndicator(),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: busy ? null : _pickPhoto,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(
                    hasPhoto ? 'Change photo' : 'Choose from camera roll',
                  ),
                ),
                if (hasPhoto)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            _preview = null;
                            _photoUrl = null;
                          }),
                    child: const Text('Remove photo'),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _name,
              enabled: !busy,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _role,
              enabled: !busy,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Role',
                hintText: 'e.g. TechVerse Lead',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<TeamSection>(
              initialValue: _section,
              decoration: const InputDecoration(
                labelText: 'Section',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final s in TeamSection.values)
                  DropdownMenuItem(value: s, child: Text(s.title)),
              ],
              onChanged: busy
                  ? null
                  : (v) => setState(() => _section = v ?? _section),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _leads,
              onChanged: busy ? null : (v) => setState(() => _leads = v),
              title: const Text('Leads this section'),
              subtitle: const Text('Shown first in the section'),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _bio,
              enabled: !busy,
              minLines: 3,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Bio',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.member?.accountEmail != null) ...[
              const SizedBox(height: 10),
              Text(
                'Linked to ${widget.member!.accountEmail}. They can change '
                'their own bio and photo too.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy ? null : _save,
              child: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_old == null ? 'Add to the Team' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
