import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/back_guard.dart';
import '../../core/bangla.dart';
import '../../core/language.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/app_icon.dart';
import '../../core/widgets/remote_key.dart';
import '../../core/widgets/tv_button.dart';
import '../../core/widgets/tv_channel_row.dart';
import '../../models/channel.dart';
import '../../providers/channel_lineup_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/repository_provider.dart';
import '../../providers/sort_provider.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

typedef _ResultAnchor = ({String reference, int index});

class _SearchScreenState extends ConsumerState<SearchScreen> {
  static const _pageSize = 60;

  final _controller = TextEditingController();
  final _field = FocusNode();
  final _back = FocusNode();
  final _pageAction = FocusNode();
  final _pageResult = FocusNode();
  final _scroll = ScrollController();
  final _backGuard = BackGuard();
  final _results = <Channel>[];

  String _query = '';
  Timer? _debounce;
  bool _loading = false;
  bool _failed = false;
  bool _hasMore = false;
  int _generation = 0;
  int? _pageResultIndex;
  _ResultAnchor? _restoreResult;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _field.dispose();
    _back.dispose();
    _pageAction.dispose();
    _pageResult.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final query = value.trim();
    if (query == _query) return;
    _query = query;
    _restoreResult = null;
    _resetResults();
    if (_hasMore) {
      _debounce = Timer(const Duration(milliseconds: 250), _loadNextPage);
    }
  }

  void _onCatalogChanged() {
    if (_query.isEmpty) return;
    final focused = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<TvChannelRow>();
    if (focused != null && ModalRoute.isCurrentOf(context) == true) {
      _restoreResult = _anchorFor(focused.channel.url);
    }
    _resetResults();
    unawaited(_loadNextPage());
  }

  void _resetResults() {
    _debounce?.cancel();
    _generation++;
    setState(() {
      _results.clear();
      _pageResultIndex = null;
      _loading = false;
      _failed = false;
      _hasMore = _query.isNotEmpty;
    });
  }

  _ResultAnchor? _anchorFor(String reference) {
    final index = _results.indexWhere((channel) => channel.url == reference);
    return index < 0 ? null : (reference: reference, index: index);
  }

  int? _indexFor(_ResultAnchor anchor) =>
      _anchorFor(anchor.reference)?.index ??
      (_results.isEmpty ? null : anchor.index.clamp(0, _results.length - 1));

  Future<void> _loadNextPage() async {
    if (_loading || !_hasMore || (_debounce?.isActive ?? false)) return;
    final generation = _generation;
    setState(() => _loading = true);
    try {
      final page = await ref
          .read(repositoryProvider)
          .channels(
            query: _query,
            limit: _pageSize,
            offset: _results.length,
            sortAlpha: ref.read(sortAlphaProvider),
          );
      if (!mounted || generation != _generation) return;
      final fromAction = _pageAction.hasPrimaryFocus;
      final restore = _restoreResult;
      setState(() {
        if (fromAction) {
          _pageResultIndex = page.isNotEmpty
              ? _results.length
              : _results.isNotEmpty
              ? _results.length - 1
              : null;
        }
        _results.addAll(page);
        if (restore != null) _pageResultIndex = _indexFor(restore);
        _restoreResult = null;
        _hasMore = page.length == _pageSize;
        _loading = false;
        _failed = false;
      });
      if (fromAction || restore != null) _focusPageResult(generation);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
      if (_restoreResult != null) _focusPageResult(generation);
    }
  }

  void _onScroll() {
    if (!_failed && _scroll.position.extentAfter < 240) _loadNextPage();
  }

  void _focusPageResult(int generation) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _generation ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      // FocusableTap scrolls the result clear of the screen edge.
      if (_pageResult.context != null && _pageResult.parent != null) {
        _pageResult.requestFocus();
      } else if (_pageAction.parent == null) {
        _field.requestFocus();
      } else if (_failed && _results.isEmpty) {
        _pageAction.requestFocus();
      }
    });
  }

  Future<void> _open(Channel channel) async {
    final opener = FocusManager.instance.primaryFocus;
    final anchor = _anchorFor(channel.url);
    final generation = _generation;
    await context.push<void>(AppRoutes.player, extra: PlaybackRequest(channel));
    if (!mounted) return;
    _backGuard.arm();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (generation == _generation || anchor == null) {
        (opener?.parent != null ? opener : _back)?.requestFocus();
      } else if (_loading || _failed) {
        _restoreResult = anchor;
        if (_failed) _focusPageResult(_generation);
      } else {
        setState(() => _pageResultIndex = _indexFor(anchor));
        _focusPageResult(_generation);
      }
    });
  }

  void _goBack() {
    if (_field.hasFocus) {
      _back.requestFocus();
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(catalogVersionProvider, (previous, next) {
      if (previous?.value != null && previous?.value != next.value) {
        _onCatalogChanged();
      }
    });
    ref.listen(sortAlphaProvider, (_, _) => _onCatalogChanged());
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_backGuard.swallow) _goBack();
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.tvEdge,
              AppSpacing.tvTop,
              AppSpacing.tvEdge,
              0,
            ),
            child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        TvButton(
                          focusNode: _back,
                          onTap: _goBack,
                          icon: AppIcons.back,
                          child: const BiLabel('Back', 'ফিরে যান'),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: BiLabel(
                            'Find a channel',
                            'চ্যানেল খুঁজুন',
                            style: theme.textTheme.displayLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                            _field.focusInDirection(TraversalDirection.down)) {
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        controller: _controller,
                        focusNode: _field,
                        autofocus: true,
                        onChanged: _onChanged,
                        style: theme.textTheme.titleMedium,
                        decoration: InputDecoration(
                          hintText: context.tr(
                            'For example, Star Sports',
                            'যেমন, Star Sports',
                          ),
                          prefixIcon: const AppIcon(AppIcons.search, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 880),
                          child: _buildResults(),
                        ),
                      ),
                    ),
                  ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _status(String message) => Align(
    alignment: Alignment.topLeft,
    child: Text(message, style: Theme.of(context).textTheme.bodyLarge),
  );

  Widget _pageButton(String label) => TvButton(
    key: const ValueKey('search-page-action'),
    focusNode: _pageAction,
    onTap: _loadNextPage,
    child: Text(label),
  );

  Widget _buildResults() {
    final tr = context.tr;
    if (_query.isEmpty) {
      final recents = ref.watch(recentProvider).value ?? const <Channel>[];
      final lineup = ref.watch(channelLineupProvider).value;
      final channels = <String, Channel>{};
      for (final channel in recents) {
        final current = lineup?[channel.url] ?? channel;
        channels[current.url] = current;
      }
      for (final channel in lineup?.all ?? const <Channel>[]) {
        if (channel.isFavorite) channels[channel.url] = channel;
      }
      if (channels.isEmpty) {
        return _status(
          tr('No recent or favourite channels.', 'সাম্প্রতিক বা পছন্দের কোনো চ্যানেল নেই।'),
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.focusBleed,
          AppSpacing.focusBleed,
          AppSpacing.focusBleed,
          AppSpacing.xl,
        ),
        children: [
          for (final channel in channels.values)
            TvChannelRow(
              key: ValueKey(channel.url),
              channel: channel,
              subtitle: channel.isFavorite
                  ? tr('Favourite', 'পছন্দের')
                  : tr('Recently watched', 'সম্প্রতি দেখা'),
              number: lineup?.numberOf(channel.url),
              onOpen: () => _open(channel),
            ),
        ],
      );
    }
    if (_results.isEmpty) {
      if (_failed) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _status(
              _loading
                  ? tr('Searching…', 'খোঁজা হচ্ছে…')
                  : tr(
                      'Search couldn’t load. Try again.',
                      'খোঁজা যায়নি। আবার চেষ্টা করুন।',
                    ),
            ),
            const SizedBox(height: AppSpacing.sm),
            _pageButton(
              _loading
                  ? tr('Retrying…', 'আবার চেষ্টা হচ্ছে…')
                  : tr('Retry search', 'আবার খুঁজুন'),
            ),
          ],
        );
      }
      return _status(
        _hasMore
            ? tr('Searching…', 'খোঁজা হচ্ছে…')
            : tr(
                'No channels found for “$_query”. Try a different name.',
                '“$_query” নামে কোনো চ্যানেল নেই। অন্য নাম লিখুন।',
              ),
      );
    }
    final sourceNames = {
      for (final p in ref.watch(playlistsProvider).value ?? const [])
        p.id: p.name,
    };
    final lineup = ref.watch(channelLineupProvider).value;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.focusBleed,
        AppSpacing.focusBleed,
        AppSpacing.focusBleed,
        AppSpacing.xl,
      ),
      itemCount: _results.length + (_hasMore ? 1 : 0),
      itemBuilder: (_, index) {
        if (index == _results.length) {
          return _pageButton(
            _loading
                ? tr('Loading more channels…', 'আরও চ্যানেল আসছে…')
                : _failed
                ? tr('Retry loading more', 'আবার আরও আনুন')
                : tr('More channels', 'আরও চ্যানেল'),
          );
        }
        final channel = _results[index];
        final details = [
          if (channel.group case final group? when group.isNotEmpty)
            tr(group, banglaGroups[group] ?? group),
          ?sourceNames[channel.playlistId],
        ];
        return TvChannelRow(
          key: ValueKey(channel.url),
          channel: channel,
          focusNode: index == _pageResultIndex ? _pageResult : null,
          subtitle: details.isEmpty ? null : details.join(', '),
          number: lineup?.numberOf(channel.url),
          onOpen: () => _open(channel),
        );
      },
    );
  }
}
