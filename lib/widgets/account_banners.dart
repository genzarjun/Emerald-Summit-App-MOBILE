import 'package:flutter/material.dart';

import '../app_navigation.dart';
import '../app_state.dart';
import '../backend/service_locator.dart';
import '../models/people.dart';

/// The banners an expert sees at the top of Home, like the website's
/// `BeamentorBanner` and `ExpertNoTrackBanner`: BeAMentor waiting for an
/// organizer, and no track picked yet. Each X is saved on the account (auth
/// user metadata), so it stays closed on every device and on the website.
///
/// The account is read again when Home opens and each time the app comes
/// back to the front, so a banner closed on the website goes away here too.
class AccountBanners extends StatefulWidget {
  const AccountBanners({super.key});

  @override
  State<AccountBanners> createState() => _AccountBannersState();
}

class _AccountBannersState extends State<AccountBanners>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  /// Only experts see these banners, so only they need the extra read.
  Future<void> _refresh() async {
    if (!appState.isExpert) return;
    try {
      await peopleRepository.refreshAuthMetadata();
    } catch (_) {
      return; // Offline: keep what the session already had.
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final p = appState.profile;
        if (p == null || !appState.isExpert) return const SizedBox.shrink();
        final showBeamentor =
            p.awaitingBeamentorVerification &&
            !appState.bannerDismissed(beamentorBannerDismissedKey);
        final showNoTrack =
            !appState.needsExpertApproval &&
            appState.scheduleLoaded &&
            !appState.hasExpertRegistration &&
            !appState.bannerDismissed(expertNoTrackBannerDismissedKey);
        if (!showBeamentor && !showNoTrack) return const SizedBox.shrink();
        return Column(
          children: [
            if (showNoTrack)
              _Banner(
                icon: Icons.event_available_outlined,
                text: expertNoTrackBannerText,
                amber: false,
                action: 'Explore tracks',
                onAction: () => rootTab.value = kDiscoverTabIndex,
                onClose: () =>
                    appState.dismissBanner(expertNoTrackBannerDismissedKey),
              ),
            if (showBeamentor)
              _Banner(
                icon: Icons.schedule,
                text:
                    '$beamentorBannerText You will get a notification once '
                    'it is verified.',
                amber: true,
                onClose: () =>
                    appState.dismissBanner(beamentorBannerDismissedKey),
              ),
          ],
        );
      },
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.text,
    required this.amber,
    required this.onClose,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final bool amber;
  final VoidCallback onClose;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = amber ? const Color(0xFFD97706) : theme.colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      decoration: BoxDecoration(
        // Solid: the tint blended onto the page color.
        color: Color.alphaBlend(
          tint.withValues(alpha: 0.1),
          theme.scaffoldBackgroundColor,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tint.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 18, color: tint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                ),
                if (action != null) ...[
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: onAction,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                    ),
                    child: Text(action!),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            onPressed: onClose,
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}
