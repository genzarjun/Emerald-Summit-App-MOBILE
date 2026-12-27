import 'package:flutter/material.dart';

import '../models/user_profile.dart';

/// The role colors from the website's role list.
Color roleColor(SummitRole role) => switch (role) {
  SummitRole.participant => const Color(0xFF0EA5E9),
  SummitRole.parentSpectator => const Color(0xFF2563EB),
  SummitRole.expert => const Color(0xFF7C3AED),
  SummitRole.volunteer => const Color(0xFFE11D48),
  SummitRole.admin => const Color(0xFF0C7A55),
};

/// One card of "How are you joining the Summit?", the first question a new
/// account gets. The website's is `src/components/RolePicker.tsx`.
class RoleChoice extends StatelessWidget {
  const RoleChoice({
    super.key,
    required this.role,
    required this.selected,
    required this.onTap,
  });

  /// The order they are offered in; organizer only for someone on the
  /// organizer list.
  static List<SummitRole> offered({required bool organizer}) => [
    if (organizer) SummitRole.admin,
    SummitRole.participant,
    SummitRole.parentSpectator,
    SummitRole.expert,
    SummitRole.volunteer,
  ];

  final SummitRole role;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = selected ? scheme.primary : scheme.outlineVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        // The thick bottom edge the buttons have.
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: line,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Material(
              color: selected
                  ? Color.alphaBlend(
                      scheme.primary.withValues(alpha: .12),
                      scheme.surface,
                    )
                  : scheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: line, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(13),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: roleColor(role),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(role.icon, color: Colors.white),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              role.label,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              role.blurb,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedOpacity(
                        opacity: selected ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: Icon(Icons.check_circle, color: scheme.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
