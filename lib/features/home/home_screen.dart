import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/back_guard.dart';
import '../../core/bangla.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/app_nav_bar.dart';
import '../../core/widgets/channel_card.dart';
import '../../core/widgets/channel_logo.dart';
import '../../core/widgets/focus_ring.dart';
import '../../core/widgets/focusable_tap.dart';
import '../../core/widgets/remote_key.dart';
import '../../models/channel.dart';
import '../../providers/channel_lineup_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/fetch_status_provider.dart';
import '../../providers/repository_provider.dart';
import '../../services/error_log.dart';
import 'home_empty_state.dart';

/// A rail entry: Favourites, All, or one channel group.
class _Shelf {
  const _Shelf(this.id, this.label, this.channels);

  final String id;
  final String label;
  final List<Channel> channels;

  bool get isFavourites => id == _favouritesId;
}

const _favouritesId = 'favourites';
const _allId = 'all';
const _columns = 5;

final _shelvesProvider = Provider.autoDispose((ref) {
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
  return [
    if (favourites.isNotEmpty)
      _Shelf(_favouritesId, 'Favourites', favourites),
    if (channels.isNotEmpty) _Shelf(_allId, 'All', channels),
    for (final MapEntry(:key, :value) in groups.entries)
      _Shelf('group:$key', key, value),
  ];
});

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _backGuard = BackGuard();
  final _searchFocus = FocusNode(debugLabel: 'Search');
  final _settingsFocus = FocusNode(debugLabel: 'Settings');
  final _resumeFocus = FocusNode(debugLabel: 'Watch again');
  final _firstTile = FocusNode(debugLabel: 'First channel');
  final _emptyAction = FocusNode(debugLabel: 'Empty guide action');
  final _railArea = FocusNode(canRequestFocus: false, skipTraversal: true);
  final _gridArea = FocusNode(canRequestFocus: false, skipTraversal: true);
  final _railFocus = <String, FocusNode>{};
  final _grid = ScrollController();
  String _shelf = _allId;
  int _tile = 0;

  /// The empty state whose Retry is running; it stays put until that ends.
  HomeEmptyReason? _retrying;

  @override
  void dispose() {
    for (final node in [
      _searchFocus,
      _settingsFocus,
      _resumeFocus,
      _firstTile,
      _emptyAction,
      _railArea,
      _gridArea,
      ..._railFocus.values,
    ]) {
      node.dispose();
    }
    _grid.dispose();
    super.dispose();
  }

  FocusNode _railNode(String id) =>
      _railFocus[id] ??= FocusNode(debugLabel: 'Group $id');

  void _select(String id) {
    if (id == _shelf) return;
    setState(() => _shelf = id);
    if (_grid.hasClients) _grid.jumpTo(0);
  }

  /// OK or click on a group: browse it from its first channel. A click selects
  /// the group here; the remote already has, by focusing the row.
  void _openShelf(String id) {
    if (id == _shelf) return _toFirstTile();
    _select(id);
    // The new group's first tile exists only after the rebuild.
    WidgetsBinding.instance.addPostFrameCallback((_) => _toFirstTile());
  }

  void _restoreFocus(FocusNode? opener) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      for (final node in [opener, _firstTile, _searchFocus]) {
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

  void _settings() =>
      _returnTo(context.push<void>(AppRoutes.settings), _settingsFocus);

  HomeEmptyReason _emptyReason({required bool ready}) {
    final lineup = ref.watch(channelLineupProvider);
    final playlists = ref.watch(playlistsProvider);
    final fetching = ref.watch(isFetchingProvider).value;
    if (!ready) return HomeEmptyReason.loading;
    if (lineup.hasError || playlists.hasError) {
      return HomeEmptyReason.readFailed;
    }
    // Unknown fetch state counts as pending: don't claim there's nothing yet.
    final sources = playlists.value;
    if ((fetching ?? true) || lineup.isLoading || sources == null) {
      return HomeEmptyReason.loading;
    }
    if (!sources.any((p) => p.enabled)) return HomeEmptyReason.sourcesOff;
    return sources.any((p) => p.enabled && !p.available)
        ? HomeEmptyReason.unreachable
        : HomeEmptyReason.noChannels;
  }

  Future<void> _retry(HomeEmptyReason reason) async {
    if (_retrying != null) return;
    setState(() => _retrying = reason);
    try {
      if (reason == HomeEmptyReason.readFailed) {
        ref.invalidate(playlistsProvider);
        ref.invalidate(channelLineupProvider);
        await ref.read(channelLineupProvider.future);
      } else {
        await ref.read(repositoryProvider).refreshAll();
      }
    } catch (e, s) {
      ErrorLog.instance.record('Home retry failed', e, s);
    }
    if (mounted) setState(() => _retrying = null);
  }

  // ── D-pad between areas ───────────────────────────────────────────────────
  // Directional focus works inside the rail and the grid; moves between areas
  // are explicit so the remote never jumps somewhere surprising.

  bool _go(FocusNode node) {
    if (node.context == null || !node.canRequestFocus) return false;
    node.requestFocus();
    return true;
  }

  void _toFirstTile() {
    if (_grid.hasClients && _grid.offset > 0) {
      _grid.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) => _go(_firstTile));
    } else {
      _go(_firstTile);
    }
  }

  bool _toRail() => _go(_railNode(_shelf));

  bool _toTop() => _go(_searchFocus);

  KeyEventResult _onKey(
    FocusNode _,
    KeyEvent event, {
    required List<_Shelf> shelves,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final up = key == LogicalKeyboardKey.arrowUp;
    final down = key == LogicalKeyboardKey.arrowDown;
    final left = key == LogicalKeyboardKey.arrowLeft;
    final right = key == LogicalKeyboardKey.arrowRight;
    if (!(up || down || left || right)) return KeyEventResult.ignored;

    var handled = false;
    if (_searchFocus.hasPrimaryFocus || _settingsFocus.hasPrimaryFocus) {
      if (down) {
        if (!_go(_resumeFocus)) _toRailOrTile();
        handled = true;
      }
      handled |= left && _searchFocus.hasPrimaryFocus;
      handled |= right && _settingsFocus.hasPrimaryFocus;
    } else if (_resumeFocus.hasPrimaryFocus) {
      if (up) _toTop();
      if (down) _toFirstTile();
      if (left) _toRail();
      handled = true;
    } else if (_railArea.hasFocus) {
      final index = shelves.indexWhere((s) => s.id == _shelf);
      if (up && index <= 0) handled = _toTop();
      if (down && index >= shelves.length - 1) handled = true;
      if (right) {
        _toFirstTile();
        handled = true;
      }
      handled |= left;
    } else if (_gridArea.hasFocus) {
      if (up && _tile < _columns) handled = _go(_resumeFocus) || _toTop();
      if (left && _tile % _columns == 0) handled = _toRail();
    }
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _toRailOrTile() {
    if (_firstTile.context != null) {
      _toFirstTile();
      return true;
    }
    return _toRail();
  }

  @override
  Widget build(BuildContext context) {
    final lineup = ref.watch(channelLineupProvider);
    final recent = ref.watch(recentProvider);
    final ready =
        (lineup.hasValue || lineup.hasError) &&
        (recent.hasValue || recent.hasError);
    final shelves = ref.watch(_shelvesProvider);
    ref.listen(_shelvesProvider, (_, next) {
      if (!next.any((s) => s.id == _shelf)) {
        setState(() => _shelf = _allId);
      }
    });
    Channel? resume;
    for (final watched in recent.value ?? const <Channel>[]) {
      resume = lineup.value?[watched.url];
      if (resume != null) break;
    }
    final resumeChannel = resume;
    final shelf = shelves.where((s) => s.id == _shelf).firstOrNull;
    final emptyReason = _retrying ?? _emptyReason(ready: ready);
    // Autofocus takes the remote even from a route on top, so whatever loads
    // while a dialog or another screen covers the guide must not ask for it.
    final onScreen = ModalRoute.of(context)?.isCurrent ?? true;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _backGuard.swallow) return;
        if (_shelf != _allId) {
          _select(_allId);
          _restoreFocus(_firstTile);
          _backGuard.arm();
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.tvEdge,
              AppSpacing.tvTop,
              AppSpacing.tvEdge,
              AppSpacing.sm,
            ),
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: (node, event) =>
                  _onKey(node, event, shelves: shelves),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppNavBar(
                    searchFocusNode: _searchFocus,
                    settingsFocusNode: _settingsFocus,
                    onSettings: _settings,
                    onSearch: _search,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Expanded(
                    child: !ready || shelf == null
                        ? HomeEmptyState(
                            reason: emptyReason,
                            retrying: _retrying != null,
                            focusNode: _emptyAction,
                            autofocus: onScreen,
                            onRetry: () => _retry(emptyReason),
                            onManageSources: () => _returnTo(
                              context.push<void>(AppRoutes.settings),
                              _emptyAction,
                            ),
                          )
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: 190,
                                child: Focus(
                                  focusNode: _railArea,
                                  child: _Rail(
                                    shelves: shelves,
                                    selected: _shelf,
                                    nodeFor: _railNode,
                                    onFocus: _select,
                                    onOpen: _openShelf,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 26),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (resumeChannel != null) ...[
                                      _ResumeCard(
                                        channel: resumeChannel,
                                        focusNode: _resumeFocus,
                                        autofocus: onScreen,
                                        onOpen: () => _open(resumeChannel),
                                      ),
                                      const SizedBox(height: 22),
                                    ],
                                    Expanded(
                                      child: Focus(
                                        focusNode: _gridArea,
                                        child: _Grid(
                                          channels: shelf.channels,
                                          numberOf: (channel) =>
                                              lineup.value!.numberOf(channel.url)!,
                                          controller: _grid,
                                          firstTile: _firstTile,
                                          autofocus:
                                              onScreen && resumeChannel == null,
                                          onFocus: (i) => _tile = i,
                                          onOpen: (channel) => _open(
                                            channel,
                                            favouriteUrls: shelf.isFavourites
                                                ? [
                                                    for (final c
                                                        in shelf.channels)
                                                      c.url,
                                                  ]
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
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

/// Channel groups. Moving onto a group shows its channels straight away.
class _Rail extends StatelessWidget {
  const _Rail({
    required this.shelves,
    required this.selected,
    required this.nodeFor,
    required this.onFocus,
    required this.onOpen,
  });

  final List<_Shelf> shelves;
  final String selected;
  final FocusNode Function(String id) nodeFor;
  final ValueChanged<String> onFocus;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.focusBleed),
      itemCount: shelves.length,
      separatorBuilder: (_, _) => const SizedBox(height: 2),
      itemBuilder: (_, index) {
        final shelf = shelves[index];
        final isSelected = shelf.id == selected;
        return Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) {
            if (focused) onFocus(shelf.id);
          },
          child: Semantics(
            button: true,
            selected: isSelected,
            child: FocusableTap(
              focusNode: nodeFor(shelf.id),
              onTap: () => onOpen(shelf.id),
              builder: (_, focused) {
                final ink = focused
                    ? c.ink
                    : isSelected
                    ? c.text
                    : c.muted;
                return FocusRing(
                  focused: focused,
                  child: Container(
                    height: 35,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    decoration: BoxDecoration(
                      color: focused
                          ? c.focus
                          : isSelected
                          ? c.panel
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppSpacing.radius),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: BiLabel(
                              shelf.label,
                              banglaGroups[shelf.label],
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          '${shelf.channels.length}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// One big button for returning to the last channel watched.
class _ResumeCard extends StatelessWidget {
  const _ResumeCard({
    required this.channel,
    required this.focusNode,
    required this.autofocus,
    required this.onOpen,
  });

  final Channel channel;
  final FocusNode focusNode;
  final bool autofocus;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    return Semantics(
      button: true,
      child: FocusableTap(
        focusNode: focusNode,
        autofocus: autofocus,
        onTap: onOpen,
        builder: (_, focused) => FocusRing(
          focused: focused,
          child: Container(
            height: 80,
            padding: const EdgeInsets.fromLTRB(10, 0, 18, 0),
            decoration: BoxDecoration(
              color: focused ? c.panelHi : c.panel,
              borderRadius: BorderRadius.circular(AppSpacing.radius),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 71,
                  child: ExcludeSemantics(
                    child: LogoCard(logoUrl: channel.logo, name: channel.name),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.displayLarge,
                      ),
                      const SizedBox(height: 3),
                      BiLabel(
                        'Watch again',
                        'আবার দেখুন',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                const RemoteKey.label('OK'),
                const SizedBox(width: 7),

              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The logos are the content, so tiles are just logo, number and name.
class _Grid extends StatelessWidget {
  const _Grid({
    required this.channels,
    required this.numberOf,
    required this.controller,
    required this.firstTile,
    required this.autofocus,
    required this.onFocus,
    required this.onOpen,
  });

  final List<Channel> channels;
  final int Function(Channel) numberOf;
  final ScrollController controller;
  final FocusNode firstTile;
  final bool autofocus;
  final ValueChanged<int> onFocus;
  final ValueChanged<Channel> onOpen;

  @override
  Widget build(BuildContext context) {
    // Room for the focus ring and the 5% focus scale at the grid's edges.
    const bleed = 10.0;
    const gap = 14.0;
    return LayoutBuilder(
      builder: (context, box) {
        final tileWidth = (box.maxWidth - gap * (_columns - 1)) / _columns;
        return OverflowBox(
          minWidth: box.maxWidth + bleed * 2,
          maxWidth: box.maxWidth + bleed * 2,
          child: GridView.builder(
            controller: controller,
            padding: const EdgeInsets.all(bleed),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: 12,
              mainAxisExtent: channelCardHeight(context, tileWidth),
            ),
            itemCount: channels.length,
            itemBuilder: (_, index) {
              final channel = channels[index];
              return Focus(
                key: ValueKey(channel.url),
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (focused) {
                  if (focused) onFocus(index);
                },
                child: ChannelCard(
                  channel: channel,
                  number: numberOf(channel),
                  focusNode: index == 0 ? firstTile : null,
                  autofocus: index == 0 && autofocus,
                  onTap: () => onOpen(channel),
                ),
              );
            },
            findChildIndexCallback: (key) {
              final index = channels.indexWhere(
                (channel) => ValueKey(channel.url) == key,
              );
              return index < 0 ? null : index;
            },
          ),
        );
      },
    );
  }
}
