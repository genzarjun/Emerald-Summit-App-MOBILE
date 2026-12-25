import 'package:flutter/material.dart';

import '../models/user_profile.dart';

/// The steps of sign-up after Archie's questions, in the auth gate's order.
enum SignUpStage { questions, agreement, beamentor, tracks }

/// Steps done and steps in all for a new account. [question] is how many of
/// Archie's questions are answered so far; [askRole] is true when Archie also
/// asks for the role. An 8th [grade] adds the parent questions.
({int done, int total}) signUpProgress(
  SummitRole role,
  SignUpStage stage, {
  int question = 0,
  String? grade,
  bool askRole = false,
}) {
  final expert = role == SummitRole.expert;
  // The name, the role's questions, and an expert's headshot.
  final questions =
      1 + (askRole ? 1 : 0) + askedFields(role.onboardingFields, grade).length + (expert ? 1 : 0);
  final after = [
    SignUpStage.agreement,
    if (expert) SignUpStage.beamentor,
    SignUpStage.tracks,
  ];
  return (
    done: stage == SignUpStage.questions
        ? question
        : questions + after.indexOf(stage),
    total: questions + after.length,
  );
}

/// The bar across sign-up. It covers every step a new account goes through:
/// Archie's questions, the agreement, BeAMentor for an expert, and Pick your
/// tracks. It fills only for steps already done, so it is never full while
/// something is left. Website: `src/components/SignUpProgress.tsx`.
class SignUpProgressBar extends StatelessWidget {
  const SignUpProgressBar({
    super.key,
    required this.role,
    required this.stage,
    this.question = 0,
    this.grade,
    this.askRole = false,
  });

  final SummitRole role;
  final SignUpStage stage;
  final int question;
  final String? grade;
  final bool askRole;

  @override
  Widget build(BuildContext context) {
    final p = signUpProgress(
      role,
      stage,
      question: question,
      askRole: askRole,
      grade: grade,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: p.done / p.total),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: LinearProgressIndicator(
          value: v,
          minHeight: 12,
          semanticsLabel: 'Sign-up progress',
          backgroundColor: Theme.of(context)
              .colorScheme
              .surfaceContainerHighest,
        ),
      ),
    );
  }
}
