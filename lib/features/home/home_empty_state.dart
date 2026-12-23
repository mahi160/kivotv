import 'package:flutter/material.dart';

import '../../core/language.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/tv_button.dart';

/// Why the guide has nothing to show.
enum HomeEmptyReason {
  loading,
  readFailed,
  sourcesOff,
  unreachable,
  noChannels,
}

/// Says why there is no guide and offers the one action that can bring it back.
class HomeEmptyState extends StatelessWidget {
  const HomeEmptyState({
    super.key,
    required this.reason,
    required this.retrying,
    required this.focusNode,
    required this.autofocus,
    required this.onRetry,
    required this.onManageSources,
  });

  final HomeEmptyReason reason;
  final bool retrying;
  final FocusNode focusNode;
  final bool autofocus;
  final VoidCallback onRetry;
  final VoidCallback onManageSources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (title, explanation) = switch (reason) {
      HomeEmptyReason.loading => (
        context.tr('Loading channels…', 'চ্যানেল আসছে…'),
        null,
      ),
      HomeEmptyReason.readFailed => (
        context.tr('Couldn’t load channels', 'চ্যানেল আনা যায়নি'),
        context.tr(
          'The saved channel list could not be read.',
          'সংরক্ষিত চ্যানেল তালিকা পড়া যায়নি।',
        ),
      ),
      HomeEmptyReason.sourcesOff => (
        context.tr('All sources are off', 'সব উৎস বন্ধ আছে'),
        context.tr(
          'Turn on a source to see its channels.',
          'চ্যানেল দেখতে একটি উৎস চালু করুন।',
        ),
      ),
      HomeEmptyReason.unreachable => (
        context.tr('Couldn’t reach your sources', 'উৎসে পৌঁছানো যায়নি'),
        context.tr(
          'Check the network, then try again.',
          'নেটওয়ার্ক দেখে আবার চেষ্টা করুন।',
        ),
      ),
      HomeEmptyReason.noChannels => (
        context.tr('No channels available', 'কোনো চ্যানেল নেই'),
        context.tr(
          'Fetch the channel lists again.',
          'চ্যানেল তালিকা আবার আনুন।',
        ),
      ),
    };
    final manage = reason == HomeEmptyReason.sourcesOff;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium,
          ),
          if (explanation != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              explanation,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ],
          if (reason != HomeEmptyReason.loading) ...[
            const SizedBox(height: AppSpacing.sm),
            TvButton(
              focusNode: focusNode,
              autofocus: autofocus,
              primary: true,
              onTap: manage ? onManageSources : onRetry,
              child: Text(
                manage
                    ? context.tr('Manage sources', 'উৎস ঠিক করুন')
                    : retrying
                    ? context.tr('Retrying…', 'আবার চেষ্টা চলছে…')
                    : context.tr('Retry', 'আবার চেষ্টা করুন'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
