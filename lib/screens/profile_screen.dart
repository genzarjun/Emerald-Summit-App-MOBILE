import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../push_service.dart';
import '../backend/service_locator.dart';
import '../theme_setting.dart';
import '../widgets/change_role_sheet.dart';
import '../widgets/checkin_pass_card.dart';
import '../widgets/delete_account_dialog.dart';
import '../models/people.dart';
import '../widgets/agreement_popup.dart';
import 'archie_insights_screen.dart';
import 'edit_profile_screen.dart';
import 'expert_approvals_screen.dart';
import 'metrics_screen.dart';
import 'photo_permission_screen.dart';
import 'report_screen.dart';
import 'team_editor_screen.dart';
import 'team_profile_screen.dart';
import 'front_desk_screen.dart';
import 'my_assignments_screen.dart';
import 'rooms_manager_screen.dart';
import 'send_notification_screen.dart';
import 'summit_followup_screen.dart';
import 'volunteer_hours_screen.dart';
import 'volunteer_hub_screen.dart';

/// "Profile" tab — the user's contact card, role, and settings, with
/// role-gated shortcuts (volunteer hours, volunteer hub, front desk…) under
/// Settings (spec section 04 — Profiles & contact cards).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    // Opening Profile clears the red count on the Home avatar. The count beside
    // Expert approvals stays while anyone is waiting.
    appState.markExpertQueueSeen();
  }

  @override
  Widget build(BuildContext context) {
    // Each card wraps its own body in a ListenableBuilder, so a role/settings
    // change repaints it. (A single outer ListenableBuilder with const children
    // wouldn't — Flutter skips rebuilding identical const widgets, which is why
    // the role badge didn't update after "Change role".)
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          _ContactCard(),
          _PassSection(),
          SizedBox(height: 16),
          _VisibilityCard(),
        ],
      ),
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final theme = Theme.of(context);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Text(
                    appState.userName
                        .split(' ')
                        .map((w) => w[0])
                        .take(2)
                        .join(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        appState.userName,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          appState.userRole,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      if (appState.volunteerSubtypeLabel != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          appState.volunteerSubtypeLabel!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (appState.volunteerScopeLabel != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Manages ${appState.volunteerScopeLabel}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (appState.profile != null)
                  IconButton(
                    tooltip: 'Edit profile',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _openEditProfile(context),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Every signed-in user's front-desk QR pass. Hidden in sample mode, where
/// nobody is signed in and there's no id to encode.
class _PassSection extends StatelessWidget {
  const _PassSection();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final id = appState.profile?.id;
        if (id == null || id.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: CheckinPassCard(key: ValueKey(id), userId: id),
        );
      },
    );
  }
}

/// Saves the Push notifications switch. Turning it on while the phone itself
/// blocks notifications for the app offers the phone's Settings, since the
/// switch alone can't get past that.
Future<void> _setPush(BuildContext context, bool on) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await appState.setPushEnabled(on);
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't save that. Try again.")),
    );
    return;
  }
  if (!on || await pushService.phoneAllows()) return;
  messenger.showSnackBar(
    SnackBar(
      content: const Text(
        "Your phone has notifications off for Emerald Summit.",
      ),
      action: SnackBarAction(
        label: 'Settings',
        onPressed: () => AppSettings.openAppSettings(
          type: AppSettingsType.notification,
        ),
      ),
    ),
  );
}

Future<void> _setEmailUpdates(BuildContext context, bool on) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await appState.setEmailUpdates(on);
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't save that. Try again.")),
    );
  }
}

void _openEditProfile(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const EditProfileScreen()));

class _VisibilityCard extends StatelessWidget {
  const _VisibilityCard();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final theme = Theme.of(context);
        return Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Settings', style: theme.textTheme.titleMedium),
                  ),
                ),
                // Saved on the account, so it covers every phone they sign
                // in on. The bell and the in-app banner don't change.
                SwitchListTile(
                  secondary: Icon(
                    Icons.notifications_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  title: const Text('Push notifications'),
                  subtitle: const Text(
                    'On your phone, even when the app is closed',
                  ),
                  value: appState.pushEnabled,
                  onChanged: appState.profile == null
                      ? null
                      : (on) => _setPush(context, on),
                ),
                SwitchListTile(
                  secondary: Icon(
                    Icons.mail_outline,
                    color: theme.colorScheme.primary,
                  ),
                  title: const Text('Email updates'),
                  subtitle: const Text(
                    'General emails to everyone. Summit announcements and '
                    'emails about your account and tracks always arrive.',
                  ),
                  value: appState.emailUpdates,
                  onChanged: appState.profile == null
                      ? null
                      : (on) => _setEmailUpdates(context, on),
                ),
                const _AppearanceTile(),
                if (appState.profile != null)
                  ListTile(
                    leading: Icon(
                      Icons.edit_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Edit profile'),
                    subtitle: const Text('Your name and sign-up details'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openEditProfile(context),
                  ),
                const TeamProfileTile(),
                if (appState.isVolunteer)
                  ListTile(
                    leading: Icon(
                      Icons.event_available_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text("Tracks I'm managing"),
                    subtitle: const Text('Take attendance for tracks you run'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MyAssignmentsScreen(),
                      ),
                    ),
                  ),
                if (appState.summitStatus.feedbackOpen && appState.isExpert)
                  ListTile(
                    leading: Icon(
                      Icons.rate_review_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Summit feedback'),
                    subtitle: Text(
                      appState.myFeedback.isEmpty
                          ? 'Tell us how the Summit went'
                          : 'Sent. Tap to change it',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openSummitFollowUp(context),
                  ),
                if (appState.summitStatus.feedbackOpen &&
                    (appState.isVolunteer || appState.isAdmin))
                  ListTile(
                    leading: Icon(
                      Icons.volunteer_activism_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Volunteer for EAF again?'),
                    subtitle: Text(switch (appState.myEafInterest) {
                      null => 'Let us know',
                      true => 'You said yes. Tap to change',
                      false => 'You said no. Tap to change',
                    }),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openSummitFollowUp(context),
                  ),
                if (appState.isVolunteer || appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.timer_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Track volunteer hours'),
                    subtitle: const Text(
                      'Your logged hours and Summit-day hours',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const VolunteerHoursScreen(),
                      ),
                    ),
                  ),
                if (appState.isVolunteer || appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.groups_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Volunteer hub'),
                    subtitle: const Text(
                      'Volunteers, organizers, and how to reach them',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const VolunteerHubScreen(),
                      ),
                    ),
                  ),
                if (appState.canCheckInFrontDesk)
                  ListTile(
                    leading: Icon(
                      Icons.how_to_reg_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Front desk check-in'),
                    subtitle: const Text(
                      'Mark attendees arrived at the Summit',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FrontDeskScreen(),
                      ),
                    ),
                  ),
                if (appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.campaign_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Send a notification'),
                    subtitle: const Text('Email everyone in the app'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SendNotificationScreen(),
                      ),
                    ),
                  ),
                if (appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.bar_chart_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Metrics'),
                    subtitle: const Text(
                      'Sign-ups by school, grade, and discipline',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MetricsScreen(),
                      ),
                    ),
                  ),
                if (appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.no_photography_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Photo permission'),
                    subtitle: const Text('Who did not allow photos'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PhotoPermissionScreen(),
                      ),
                    ),
                  ),
                if (appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.verified_user_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Expert verification'),
                    subtitle: const Text(
                      'Verify experts, track BeAMentor clearance, '
                      'edit experts and their tracks',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (appState.pendingExpertCount > 0)
                          Badge(
                            label: Text('${appState.pendingExpertCount}'),
                            largeSize: 22,
                            textStyle: theme.textTheme.labelMedium,
                          ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ExpertApprovalsScreen(),
                      ),
                    ),
                  ),
                if (appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.groups_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Team page'),
                    subtitle: const Text('Add people, photos and bios'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TeamEditorScreen(),
                      ),
                    ),
                  ),
                if (appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.meeting_room_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Manage rooms'),
                    subtitle: const Text('The rooms tracks can be held in'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RoomsManagerScreen(),
                      ),
                    ),
                  ),
                if (appState.isAdmin)
                  ListTile(
                    leading: Icon(
                      Icons.insights_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Archie insights'),
                    subtitle: const Text('What people ask Archie (anonymous)'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ArchieInsightsScreen(),
                      ),
                    ),
                  ),
                if (kPrivacyPolicyPublished)
                  ListTile(
                    leading: Icon(
                      Icons.privacy_tip_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Privacy Policy'),
                    trailing: const Icon(Icons.open_in_new, size: 20),
                    onTap: () => openPrivacyPolicy(context),
                  ),
                ListTile(
                  leading: Icon(
                    Icons.bug_report_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  title: const Text('Report a bug/send feedback'),
                  subtitle: const Text(
                    'Something broken, an idea, or '
                    'something confusing? Tell us, with screenshots',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ReportScreen(),
                    ),
                  ),
                ),
                if (backendInfo.isLive)
                  ListTile(
                    leading: Icon(
                      Icons.badge_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Change role'),
                    subtitle: Text('Currently ${appState.userRole}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showChangeRoleSheet(context),
                  ),
                if (backendInfo.isLive)
                  ListTile(
                    leading: Icon(Icons.logout, color: theme.colorScheme.error),
                    title: Text(
                      'Sign out',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    onTap: () => _confirmSignOut(context),
                  ),
                if (backendInfo.isLive)
                  ListTile(
                    leading: Icon(
                      Icons.delete_forever_outlined,
                      color: theme.colorScheme.error,
                    ),
                    title: Text(
                      'Delete account',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    onTap: () => confirmDeleteAccount(context),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    // Capture before any await so we don't use context across an async gap.
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          "You'll need to enter a fresh email code to sign back in. Your "
          'data stays safe in your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await appState.signOut();
      // Pop the pushed Profile (and any screens above it) so the auth gate's
      // now-signed-out state shows the sign-in screen — otherwise this stale
      // Profile route lingers on top showing demo defaults ("Alex Rivera").
      navigator.popUntil((route) => route.isFirst);
    }
  }
}

/// Light / Dark / System picker. Saved on this device ([themeSetting]).
class _AppearanceTile extends StatelessWidget {
  const _AppearanceTile();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeSetting,
      builder: (context, mode, _) => ListTile(
        title: const Text('Appearance'),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Equal-width segments get narrow on small phones with large
              // text. When a segment can't hold icon + "System" on one line,
              // drop the icons so all three labels stay the same size.
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final showIcons = constraints.maxWidth / 3 >= 44 + 46 * scale;
              return SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  // Trim padding so labels fit; _SegmentLabel keeps them on one
                  // line (shrinking as a last resort) instead of wrapping.
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: showIcons
                          ? const Icon(Icons.light_mode_outlined)
                          : null,
                      label: const _SegmentLabel('Light'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: showIcons
                          ? const Icon(Icons.dark_mode_outlined)
                          : null,
                      label: const _SegmentLabel('Dark'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: showIcons
                          ? const Icon(Icons.brightness_auto_outlined)
                          : null,
                      label: const _SegmentLabel('System'),
                    ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => themeSetting.set(s.first),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Single-line segment label that scales down rather than wrapping.
class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, maxLines: 1, softWrap: false),
    );
  }
}
