import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/back_guard.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/app_nav_bar.dart';
import '../../core/widgets/settings_drawer.dart';
import '../../core/widgets/tv_button.dart';
import '../../core/widgets/tv_channel_row.dart';
import '../../models/channel.dart';
import '../../providers/channel_lineup_provider.dart';
import '../../providers/dashboard_provider.dart';
import 'guide_artwork.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

final _guideSectionsProvider = Provider.autoDispose((ref) {
  final lineup = ref.watch(
    channelLineupProvider.select((state) => state.value),
  );
  final channels = lineup?.all ?? const <Channel>[];
  final groups = <String, List<Channel>>{};
  final favourites = <Channel>[];
  for (final channel in channels) {
    final group = channel.group?.trim();
    (groups[group == null || group.isEmpty ? 'Other' : group] ??= []).add(
      channel,
    );
    if (channel.isFavorite) favourites.add(channel);
  }
  return (groups: groups, favourites: favourites);
});

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _backGuard = BackGuard();
  final _searchFocus = FocusNode(debugLabel: 'Search');
  final _settingsFocus = FocusNode(debugLabel: 'Settings');
  final _firstChannel = FocusNode(debugLabel: 'First live channel');
  String? _group;

  @override
  void dispose() {
    _searchFocus.dispose();
    _settingsFocus.dispose();
    _firstChannel.dispose();
    super.dispose();
  }

  void _restoreFocus(FocusNode? opener) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      for (final node in [opener, _firstChannel, _searchFocus]) {
        if (node != null && node.parent != null && node.canRequestFocus) {
          node.requestFocus();
          return;
        }
      }
    });
  }

  Future<void> _returnTo(Future<void> route, FocusNode? opener) async {
    await route;
    if (!mounted) return;
    _backGuard.arm();
    _restoreFocus(opener);
  }

  void _open(Channel channel, {List<String>? favouriteUrls}) {
    final opener = FocusManager.instance.primaryFocus;
    _returnTo(
      context.push<void>(
        AppRoutes.player,
        extra: PlaybackRequest(channel, favouriteUrls: favouriteUrls),
      ),
      opener,
    );
  }

  void _search() =>
      _returnTo(context.push<void>(AppRoutes.search), _searchFocus);

  void _settings() => _returnTo(showSettings(context), _settingsFocus);

  @override
  Widget build(BuildContext context) {
    final lineup = ref.watch(channelLineupProvider);
    final recent = ref.watch(recentProvider);
    final ready =
        (lineup.hasValue || lineup.hasError) &&
        (recent.hasValue || recent.hasError);
    final all = lineup.value?.all ?? const <Channel>[];
    final sections = ref.watch(_guideSectionsProvider);
    ref.listen(_guideSectionsProvider, (_, next) {
      if (_group != null && !next.groups.containsKey(_group)) {
        setState(() => _group = null);
      }
    });
    Channel? resume;
    for (final watched in recent.value ?? const <Channel>[]) {
      resume = lineup.value?[watched.url];
      if (resume != null) break;
    }
    final recentChannel = resume;
    final titleStyle = Theme.of(context).textTheme.headlineMedium;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _backGuard.swallow) return;
        if (_group != null) {
          setState(() => _group = null);
          _restoreFocus(_firstChannel);
          _backGuard.arm();
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.tvEdgeSm,
              AppSpacing.sm,
              AppSpacing.tvEdgeSm,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppNavBar(
                  searchFocusNode: _searchFocus,
                  settingsFocusNode: _settingsFocus,
                  onOpenMenu: _settings,
                  onSearch: _search,
                ),
                const SizedBox(height: AppSpacing.tvHeaderGap),
                if (!ready || all.isEmpty)
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            !ready
                                ? 'Loading channels…'
                                : lineup.hasError
                                ? 'Couldn’t load channels'
                                : 'No channels available',
                            style: titleStyle,
                          ),
                          if (ready) ...[
                            const SizedBox(height: AppSpacing.sm),
                            TvButton(
                              autofocus: true,
                              onTap: _search,
                              child: const Text('Search channels'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (recentChannel != null) ...[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Watch again', style: titleStyle),
                              const SizedBox(height: AppSpacing.xs),
                              Row(
                                children: [
                                  Expanded(
                                    child: TvChannelRow(
                                      key: const ValueKey('resume'),
                                      channel: recentChannel,
                                      autofocus: true,
                                      onOpen: () => _open(recentChannel),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  const ResumeSignal(),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                      ],
                      Expanded(
                        child: _Favourites(
                          channels: sections.favourites,
                          onOpen: (channel, urls) =>
                              _open(channel, favouriteUrls: urls),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text('Live channels', style: titleStyle),
                  const SizedBox(height: AppSpacing.xs),
                  Expanded(
                    child: _LiveGuide(
                      group: _group,
                      groups: sections.groups,
                      channels: sections.groups[_group] ?? all,
                      autofocus: recentChannel == null,
                      firstChannel: _firstChannel,
                      onGroup: (group) => setState(() => _group = group),
                      onOpen: _open,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Favourites extends StatelessWidget {
  const _Favourites({required this.channels, required this.onOpen});

  final List<Channel> channels;
  final void Function(Channel, List<String>) onOpen;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Favourites', style: typography.headlineMedium),
        const SizedBox(height: AppSpacing.xs),
        if (channels.isEmpty)
          Text(
            'Choose Save while watching to add a favourite.',
            style: typography.bodyMedium,
          )
        else
          SizedBox(
            height: 88,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemExtent: AppSpacing.tvRowCardWidth + AppSpacing.xs,
              itemCount: channels.length,
              itemBuilder: (_, index) {
                final channel = channels[index];
                return Padding(
                  key: ValueKey(channel.url),
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: TvChannelRow(
                    channel: channel,
                    onOpen: () =>
                        onOpen(channel, [for (final c in channels) c.url]),
                  ),
                );
              },
              findChildIndexCallback: (key) => _indexForKey(channels, key),
            ),
          ),
      ],
    );
  }
}

class _LiveGuide extends StatelessWidget {
  const _LiveGuide({
    required this.group,
    required this.groups,
    required this.channels,
    required this.autofocus,
    required this.firstChannel,
    required this.onGroup,
    required this.onOpen,
  });

  final String? group;
  final Map<String, List<Channel>> groups;
  final List<Channel> channels;
  final bool autofocus;
  final FocusNode firstChannel;
  final ValueChanged<String?> onGroup;
  final ValueChanged<Channel> onOpen;

  @override
  Widget build(BuildContext context) {
    final labels = <String?>[null, ...groups.keys];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: labels.length,
            itemBuilder: (_, index) {
              final label = labels[index];
              return Align(
                alignment: Alignment.centerLeft,
                child: TvButton(
                  navigation: true,
                  selected: label == group,
                  onTap: () => onGroup(label),
                  child: Text(
                    label ?? 'All channels',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          flex: 3,
          child: ListView.builder(
            key: PageStorageKey(group),
            itemCount: channels.length,
            itemBuilder: (_, index) {
              final channel = channels[index];
              return TvChannelRow(
                key: ValueKey(channel.url),
                channel: channel,
                focusNode: index == 0 ? firstChannel : null,
                autofocus: index == 0 && autofocus,
                onOpen: () => onOpen(channel),
              );
            },
            findChildIndexCallback: (key) => _indexForKey(channels, key),
          ),
        ),
      ],
    );
  }
}

int? _indexForKey(List<Channel> channels, Key key) {
  final index = channels.indexWhere((channel) => ValueKey(channel.url) == key);
  return index < 0 ? null : index;
}
