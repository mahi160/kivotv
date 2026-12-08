import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/image_cache_util.dart';
import '../../core/language.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/app_icon.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/focusable_tap.dart';
import '../../core/widgets/remote_key.dart';
import '../../core/widgets/tv_button.dart';
import '../../providers/audio_delay_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/fetch_status_provider.dart';
import '../../providers/language_provider.dart';
import '../../providers/palette_provider.dart';
import '../../providers/repository_provider.dart';
import '../../providers/sort_provider.dart';
import '../../providers/theme_mode_provider.dart';
import '../player/widgets/live_clock.dart';

final _packageInfoProvider = FutureProvider<PackageInfo>(
  (_) => PackageInfo.fromPlatform(),
);

/// Settings as a full page. Only settings that change real app behaviour.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final palette = ref.watch(paletteProvider);
    final sortAlpha = ref.watch(sortAlphaProvider);
    final language = ref.watch(languageProvider);
    final info = ref.watch(_packageInfoProvider).value;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.tvEdge,
            AppSpacing.tvTop,
            AppSpacing.tvEdge,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TvButton(
                    onTap: () => _back(context),
                    icon: AppIcons.back,
                    child: const BiLabel('Back', 'ফিরে যান'),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: BiLabel(
                      'Settings',
                      'সেটিংস',
                      style: theme.textTheme.displayLarge,
                    ),
                  ),
                  const LiveClock(),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: ListView(
                      padding: const EdgeInsets.all(AppSpacing.focusBleed),
                      children: [
                        const _Heading('Language', 'ভাষা'),
                        _SettingRow(
                          icon: AppIcons.language,
                          title: context.tr('App language', 'অ্যাপের ভাষা'),
                          subtitle: context.tr(
                            'Press OK to switch to Bangla',
                            'ইংরেজিতে যেতে OK চাপুন',
                          ),
                          trailing: Text(
                            switch (language) {
                              AppLanguage.english => 'English',
                              AppLanguage.bangla => 'বাংলা',
                            },
                            style: theme.textTheme.titleMedium,
                          ),
                          onTap: () => ref
                              .read(languageProvider.notifier)
                              .set(switch (language) {
                                AppLanguage.english => AppLanguage.bangla,
                                AppLanguage.bangla => AppLanguage.english,
                              }),
                        ),
                        const _Heading('Colour theme', 'রং'),
                        Row(
                          children: [
                            for (final (i, option)
                                in KivoPalette.values.indexed) ...[
                              if (i > 0) const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: _PaletteCard(
                                  palette: option,
                                  brightness: theme.brightness,
                                  selected: option == palette,
                                  onTap: () => ref
                                      .read(paletteProvider.notifier)
                                      .set(option),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        _SettingRow(
                          icon: AppIcons.darkMode,
                          title: context.tr('Dark mode', 'ডার্ক মোড'),
                          subtitle: context.tr(
                            'Easier on the eyes in the evening',
                            'সন্ধ্যায় চোখের জন্য আরামদায়ক',
                          ),
                          trailing: _Switch(value: isDark),
                          onTap: () => ref
                              .read(themeModeProvider.notifier)
                              .toggle(systemIsDark: isDark),
                        ),
                        const _Heading('Channels', 'চ্যানেল'),
                        _SettingRow(
                          icon: AppIcons.sortAlpha,
                          title: context.tr('Sort A to Z', 'ক–জ্ঞ ক্রমে সাজান'),
                          subtitle: sortAlpha
                              ? context.tr(
                                  'Channels in alphabetical order',
                                  'চ্যানেল নামের ক্রমে',
                                )
                              : context.tr(
                                  'Channels in the order the source lists them',
                                  'চ্যানেল উৎসের দেওয়া ক্রমে',
                                ),
                          trailing: _Switch(value: sortAlpha),
                          onTap: () =>
                              ref.read(sortAlphaProvider.notifier).toggle(),
                        ),
                        const _Heading('Playback', 'চালানো'),
                        const _AudioDelayRow(),
                        const _Heading('Sources', 'উৎস'),
                        const _SourcesSection(),
                        const _Heading('About', 'সম্পর্কে'),
                        _InfoRow(
                          context.tr('Version', 'সংস্করণ'),
                          info?.version ?? '—',
                        ),
                        _InfoRow(
                          context.tr('Build', 'বিল্ড'),
                          info?.buildNumber ?? '—',
                        ),
                        _InfoRow(
                          context.tr('Icons', 'আইকন'),
                          'Reicon · reicon.dev',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.english, this.bangla);

  final String english;
  final String bangla;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
    child: BiLabel(
      english,
      bangla,
      style: Theme.of(context).textTheme.headlineMedium,
    ),
  );
}

/// A colour theme shown as a small picture of the app in that theme.
class _PaletteCard extends StatelessWidget {
  const _PaletteCard({
    required this.palette,
    required this.brightness,
    required this.selected,
    required this.onTap,
  });

  final KivoPalette palette;
  final Brightness brightness;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    final preview = palette.colors(brightness);
    final radius = BorderRadius.circular(AppSpacing.radius);

    return Semantics(
      button: true,
      selected: selected,
      label: context.tr(
        '${palette.label} colour theme',
        '${palette.bangla} রঙের থিম',
      ),
      child: FocusableTap(
        autofocus: selected,
        onTap: onTap,
        builder: (_, focused) => FocusRing(
          focused: focused,
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.xs),
            decoration: BoxDecoration(
              color: focused ? c.panelHi : c.panel,
              borderRadius: radius,
            ),
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Ground, a resting panel, a focused button and a live dot.
                  Container(
                    height: 64,
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: preview.night,
                      borderRadius: radius,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: preview.panel,
                              borderRadius: radius,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: preview.focus,
                                    borderRadius: radius,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: preview.live,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Container(
                                      height: 4,
                                      color: preview.text,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Expanded(
                        child: BiLabel(
                          palette.label,
                          palette.bangla,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (selected) ...[
                        AppIcon(AppIcons.checkCircle, size: 16, color: c.text),
                        const SizedBox(width: 4),
                        Text(
                          context.tr('In use', 'চালু আছে'),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final AppIconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Semantics(
        button: true,
        child: FocusableTap(
          onTap: onTap ?? () {},
          builder: (_, focused) => FocusRing(
            focused: focused,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: focused ? c.panelHi : c.panel,
                borderRadius: BorderRadius.circular(AppSpacing.radius),
              ),
              child: Row(
                children: [
                  AppIcon(icon, size: 18, color: c.muted),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// On/off, spelled out as well as drawn.
class _Switch extends StatelessWidget {
  const _Switch({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value ? context.tr('On', 'চালু') : context.tr('Off', 'বন্ধ'),
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(color: value ? c.text : c.muted),
        ),
        const SizedBox(width: AppSpacing.xs),
        AnimatedContainer(
          duration: duration,
          width: 40,
          height: 22,
          padding: const EdgeInsets.all(1),
          // Off is an edged, empty track: a filled one vanishes on light rows.
          decoration: BoxDecoration(
            color: value ? c.text : Colors.transparent,
            border: Border.all(color: value ? c.text : c.muted, width: 2),
            borderRadius: BorderRadius.circular(AppSpacing.pill),
          ),
          child: AnimatedAlign(
            duration: duration,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: value ? c.night : c.muted,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Fixes sound arriving after/before video on TVs whose HDMI audio pipeline
/// (ARC/eARC, soundbar decode) adds latency the player can't detect. Steps of
/// 0.1 s; negative delays video to catch up with late audio.
class _AudioDelayRow extends ConsumerWidget {
  const _AudioDelayRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    final delay = ref.watch(audioDelayProvider);
    void step(double by) => ref
        .read(audioDelayProvider.notifier)
        .set(double.parse((delay + by).toStringAsFixed(1)));

    // Two separately focusable buttons, so not a _SettingRow (which is one
    // focusable block and would swallow them).
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: c.panel,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
      ),
      child: Row(
        children: [
          AppIcon(AppIcons.audio, size: 18, color: c.muted),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('Audio sync', 'অডিও সিঙ্ক'),
                  style: theme.textTheme.titleMedium,
                ),
                Text(
                  delay == 0
                      ? context.tr('In sync', 'মিলে আছে')
                      : '${delay > 0 ? '+' : ''}${delay.toStringAsFixed(1)} '
                            '${context.tr('s', 'সে.')}, '
                            '${delay > 0 ? context.tr('sound later', 'শব্দ পরে') : context.tr('picture later', 'ছবি পরে')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          TvButton(
            onTap: () => step(-.1),
            outlined: true,
            child: Text(context.tr('Sound earlier', 'শব্দ আগে')),
          ),
          const SizedBox(width: AppSpacing.xs),
          TvButton(
            onTap: () => step(.1),
            outlined: true,
            child: Text(context.tr('Sound later', 'শব্দ পরে')),
          ),
        ],
      ),
    );
  }
}

class _SourcesSection extends ConsumerStatefulWidget {
  const _SourcesSection();

  @override
  ConsumerState<_SourcesSection> createState() => _SourcesSectionState();
}

class _SourcesSectionState extends ConsumerState<_SourcesSection> {
  bool _refreshing = false;
  String? _status;

  Future<void> _refreshNow() async {
    if (_refreshing) return;
    final repository = ref.read(repositoryProvider);
    setState(() => _refreshing = true);
    String status;
    String tr(String en, String bn) => context.tr(en, bn);
    try {
      await clearImageCache();
      await repository.refreshAll();
      final enabled = (await repository.playlists()).where((p) => p.enabled);
      final unavailable = enabled.where((p) => !p.available).length;
      if (!mounted) return;
      status = enabled.isEmpty
          ? tr('No sources turned on.', 'কোনো উৎস চালু নেই।')
          : unavailable == 0
          ? tr('Channels refreshed.', 'চ্যানেল হালনাগাদ হয়েছে।')
          : tr(
              '$unavailable ${unavailable == 1 ? 'source is' : 'sources are'} unavailable.',
              '$unavailableটি উৎস পাওয়া যাচ্ছে না।',
            );
    } catch (_) {
      if (!mounted) return;
      status = tr(
        'Couldn’t refresh channels. Try again.',
        'চ্যানেল হালনাগাদ করা যায়নি। আবার চেষ্টা করুন।',
      );
    }
    if (!mounted) return;
    setState(() {
      _status = status;
      _refreshing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    // .value (not .asData) keeps the previous list while a reload runs, so
    // the rows don't vanish for a frame and drop D-pad focus.
    final fetching =
        _refreshing || (ref.watch(isFetchingProvider).value ?? false);
    final playlists = ref.watch(playlistsProvider).value ?? const [];
    final c = KivoColors.of(context);

    return Column(
      children: [
        _SettingRow(
          icon: AppIcons.refresh,
          title: context.tr('Refresh channels', 'চ্যানেল হালনাগাদ'),
          subtitle: fetching
              ? context.tr('Updating channels…', 'চ্যানেল হালনাগাদ হচ্ছে…')
              : _status ??
                    context.tr(
                      'Get the latest channels from your sources',
                      'উৎস থেকে নতুন চ্যানেল আনুন',
                    ),
          onTap: fetching ? null : _refreshNow,
          trailing: fetching
              ? SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: c.text,
                  ),
                )
              : null,
        ),
        for (final p in playlists)
          _SettingRow(
            key: ValueKey(p.id),
            icon: p.isBuiltIn ? AppIcons.tv : AppIcons.playlist,
            title: p.name,
            subtitle: p.enabled && !p.available
                ? context.tr(
                    'Unavailable, its channels are hidden',
                    'পাওয়া যাচ্ছে না, এর চ্যানেল লুকানো',
                  )
                : p.isBuiltIn
                ? context.tr('Built-in source', 'অ্যাপের নিজস্ব উৎস')
                : (Uri.tryParse(p.url)?.host ?? p.url),
            onTap: () => ref
                .read(repositoryProvider)
                .setPlaylistEnabled(p.id, enabled: !p.enabled),
            trailing: _Switch(value: p.enabled),
          ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 6,
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
          Text(value, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}
