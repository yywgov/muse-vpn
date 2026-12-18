import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ProfileLoading extends ConsumerWidget {
  const ProfileLoading({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(MuseSize.loadingInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            t.pages.profileDetails.form.loading,
            style: theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurface),
          ),
          const Gap(20),
          const LinearProgressIndicator(backgroundColor: Colors.transparent),
          const Gap(8),
          TextButton(
            onPressed: () {
              ref.invalidate(addProfileNotifierProvider);
            },
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        ],
      ),
    );
  }
}
