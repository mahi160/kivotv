import 'package:flutter/material.dart';

import '../../core/language.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';

sealed class SettingDetail {
  const SettingDetail();
}

enum AppSetting implements SettingDetail {
  language,
  palette,
  darkMode,
  sort,
  audioSync,
  refresh,
}

final class SourceSetting extends SettingDetail {
  const SourceSetting(this.name);

  final String name;
}

class SettingDetails extends StatelessWidget {
  const SettingDetails({
    super.key,
    required this.option,
    required this.sortAlpha,
    required this.palette,
    required this.brightness,
  });

  final SettingDetail option;
  final bool sortAlpha;
  final KivoPalette palette;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    final (title, explanation) = switch (option) {
      AppSetting.language => (
        context.tr('App language', 'অ্যাপের ভাষা'),
        context.tr(
          'Choose English or Bangla for the app.',
          'অ্যাপের ভাষা হিসেবে বাংলা বা ইংরেজি বেছে নিন।',
        ),
      ),
      AppSetting.palette => (
        context.tr('Colour theme', 'রং'),
        context.tr(
          'Choose a colour palette for every screen.',
          'সব পর্দার জন্য একটি রঙের থিম বেছে নিন।',
        ),
      ),
      AppSetting.darkMode => (
        context.tr('Dark mode', 'ডার্ক মোড'),
        context.tr(
          'Switch between dark and light appearance.',
          'গাঢ় ও হালকা চেহারার মধ্যে বদলান।',
        ),
      ),
      AppSetting.sort => (
        context.tr('Sort order', 'সাজানোর ক্রম'),
        context.tr(
          'Choose alphabetical or source order for channels.',
          'চ্যানেলের বর্ণানুক্রম বা উৎসের ক্রম বেছে নিন।',
        ),
      ),
      AppSetting.audioSync => (
        context.tr('Audio sync', 'অডিও সিঙ্ক'),
        context.tr(
          'Adjust sound timing to match your TV picture.',
          'টিভির ছবির সঙ্গে শব্দ মেলাতে সময় ঠিক করুন।',
        ),
      ),
      AppSetting.refresh => (
        context.tr('Refresh channels', 'চ্যানেল হালনাগাদ'),
        context.tr(
          'Fetch the latest channel lists from enabled sources.',
          'চালু উৎস থেকে সর্বশেষ চ্যানেল তালিকা আনুন।',
        ),
      ),
      SourceSetting(:final name) => (
        name,
        context.tr('Manage this channel source.', 'এই চ্যানেল উৎস পরিচালনা করুন।'),
      ),
    };
    return Semantics(
      container: true,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: c.panel,
            borderRadius: BorderRadius.circular(AppSpacing.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.headlineMedium),
              const SizedBox(height: AppSpacing.sm),
              Text(explanation, style: theme.textTheme.bodyLarge),
              if (option == AppSetting.palette) ...[
                const SizedBox(height: AppSpacing.md),
                _PalettePreview(palette: palette, brightness: brightness),
              ],
              if (option == AppSetting.sort) ...[
                const SizedBox(height: AppSpacing.md),
                for (final name in sortAlpha
                    ? ['Alif TV', 'Bangla TV', 'News 24']
                    : ['News 24', 'Alif TV', 'Bangla TV'])
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Text(name, style: theme.textTheme.titleMedium),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PalettePreview extends StatelessWidget {
  const _PalettePreview({required this.palette, required this.brightness});

  final KivoPalette palette;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final colors = palette.colors(brightness);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, name) in [
          'Alif TV',
          'Bangla TV',
          'News 24',
        ].indexed)
          Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.xs),
            padding: const EdgeInsets.all(AppSpacing.xs),
            decoration: BoxDecoration(
              color: index == 0 ? colors.panelHi : colors.panel,
              borderRadius: BorderRadius.circular(AppSpacing.radius),
            ),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 20,
                  decoration: BoxDecoration(
                    color: colors.focus,
                    borderRadius: BorderRadius.circular(AppSpacing.xxs),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  name,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: colors.text,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

