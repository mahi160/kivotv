import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/back_guard.dart';
import '../../core/language.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_theme.dart';
import '../../models/channel.dart';
import '../../providers/audio_delay_provider.dart';
import '../../providers/channel_lineup_provider.dart';
import '../../providers/palette_provider.dart';
import '../../providers/repository_provider.dart';
import '../../services/error_log.dart';
import '../../services/player_tuning.dart';
import 'playback_session.dart';
import 'widgets/channel_list_panel.dart';
import 'widgets/player_overlay.dart';
import 'widgets/player_status_views.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.channel,
    this.favouriteUrls,
    @visibleForTesting this.player,
    @visibleForTesting this.tuning = const PlayerTuning(),
  });

  final Channel channel;

  /// Null creates the native libmpv player.
  final Player? player;
  final PlayerTuning tuning;

  /// Null uses the full lineup. A Favourites launch keeps its initial order.
  final List<String>? favouriteUrls;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with WidgetsBindingObserver {
  // ── playback ───────────────────────────────────────────────────────────────
  // Owns the Player, stream resolution, watchdog, auto-skip and expiry-refresh
  // state — see PlaybackSession for why that lives outside this widget.
  late final PlaybackSession _session;
  late final VideoController _videoController;

  // ── channel state ──────────────────────────────────────────────────────────
  late List<String>? _favouriteUrls = widget.favouriteUrls;
  bool _savingFavourite = false;

  // ── overlay ────────────────────────────────────────────────────────────────
  bool _showOverlay = true;
  bool _showChannelList = false;
  Timer? _hideTimer;

  // ── number-key entry ──
  /// Digits typed so far; committed 2 s after the last digit (or on OK).
  String _digits = '';
  Timer? _digitTimer;

  Channel? get _digitTarget {
    final number = int.tryParse(_digits);
    final channels = _channels;
    return number != null && number > 0 && number <= channels.length
        ? channels[number - 1]
        : null;
  }

  static final _digitKeys = <LogicalKeyboardKey, int>{
    LogicalKeyboardKey.digit0: 0,
    LogicalKeyboardKey.numpad0: 0,
    LogicalKeyboardKey.digit1: 1,
    LogicalKeyboardKey.numpad1: 1,
    LogicalKeyboardKey.digit2: 2,
    LogicalKeyboardKey.numpad2: 2,
    LogicalKeyboardKey.digit3: 3,
    LogicalKeyboardKey.numpad3: 3,
    LogicalKeyboardKey.digit4: 4,
    LogicalKeyboardKey.numpad4: 4,
    LogicalKeyboardKey.digit5: 5,
    LogicalKeyboardKey.numpad5: 5,
    LogicalKeyboardKey.digit6: 6,
    LogicalKeyboardKey.numpad6: 6,
    LogicalKeyboardKey.digit7: 7,
    LogicalKeyboardKey.numpad7: 7,
    LogicalKeyboardKey.digit8: 8,
    LogicalKeyboardKey.numpad8: 8,
    LogicalKeyboardKey.digit9: 9,
    LogicalKeyboardKey.numpad9: 9,
  };

  // ── subscriptions ──────────────────────────────────────────────────────────
  ProviderSubscription<double>? _audioDelaySubscription;

  // ── provider / stream stats ────────────────────────────────────────────────
  /// playlistId → playlist name, populated once on load.
  Map<int, String> _playlistNames = {};

  // ── sidebar scroll + focus tracking ────────────────────────────────────────
  final _sidebarScroll = ScrollController();
  int _sidebarFocusedIndex = -1;
  int _sidebarTargetIndex = -1;
  final _sidebarTargetFocus = FocusNode();
  final _sidebarAllFocus = FocusNode();

  // ── focus ──────────────────────────────────────────────────────────────────
  final _rootFocus = FocusNode();
  final _playFocusNode = FocusNode();
  final _listFocusNode = FocusNode();
  final _sidebarScopeNode = FocusScopeNode();

  // ── back navigation ────────────────────────────────────────────────────────
  // Guards against TV firmware delivering KEYCODE_BACK twice (see BackGuard).
  final _backGuard = BackGuard();

  // ── helpers ────────────────────────────────────────────────────────────────

  ChannelLineup? get _lineup => ref.read(channelLineupProvider).value;

  List<Channel> get _channels => _lineup?.all ?? const [];

  List<Channel> get _effectiveZapList =>
      _lineup?.inOrder(_favouriteUrls) ?? const [];

  bool get _sidebarShowingAll => _favouriteUrls == null;

  // ────────────────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();

    _session = PlaybackSession(
      repository: ref.read(repositoryProvider),
      initialChannel: widget.channel,
      player: widget.player,
    );
    _videoController = VideoController(
      _session.player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
    );
    _session.zapListProvider = () => _effectiveZapList;
    _session.addListener(_onSessionChanged);

    _loadPlaylistNames();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _focus(_playFocusNode);
      await _setUpPlayback();
    });

    _scheduleOverlayHide();
  }

  /// Tunes the native player, then opens the launch channel. Back can leave
  /// the route during any await, so each one re-checks `mounted`.
  Future<void> _setUpPlayback() async {
    await widget.tuning.configure(_session.player);
    if (!mounted) return;
    await ref
        .read(audioDelayProvider.notifier)
        .loaded
        .catchError((Object e) => ErrorLog.instance.record('Audio delay', e));
    if (!mounted) return;
    // Subscribe before applying, so a change made meanwhile isn't lost.
    _audioDelaySubscription = ref.listenManual(audioDelayProvider, (_, secs) {
      widget.tuning.applyAudioDelay(_session.player, secs);
    });
    await widget.tuning.applyAudioDelay(
      _session.player,
      ref.read(audioDelayProvider),
    );
    if (!mounted) return;
    unawaited(
      widget.tuning.observeCacheSpeed(
        _session.player,
        _session.addBufferSpeedSample,
      ),
    );
    await _open(_session.currentChannel);
  }

  /// Reacts to session state changes (current channel, error, toast). Screen
  /// UI simply mirrors whatever the session reports; only the error path
  /// additionally needs a focus jump (the error view isn't itself focusable).
  void _onSessionChanged() {
    if (!mounted) return;
    final hasError = _session.error != null;
    setState(() {
      if (hasError) _showChannelList = false;
    });
    if (hasError) _focus(_rootFocus);
  }

  /// Timers and session events fire while a dialog (e.g. the update prompt)
  /// may sit on top; grabbing focus then would strand the dialog's buttons.
  void _focus(FocusNode node) {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
      node.requestFocus();
    }
  }

  Future<void> _loadPlaylistNames() async {
    try {
      final playlists = await ref.read(repositoryProvider).playlists();
      if (mounted) {
        setState(() {
          _playlistNames = {for (final p in playlists) p.id: p.name};
        });
      }
    } catch (_) {}
  }

  String? get _currentProviderName {
    final id = _session.currentChannel.playlistId;
    return id != null ? _playlistNames[id] : null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable();
    _hideTimer?.cancel();
    _digitTimer?.cancel();
    _audioDelaySubscription?.close();
    _sidebarScroll.dispose();
    _sidebarTargetFocus.dispose();
    _sidebarAllFocus.dispose();
    _rootFocus.dispose();
    _playFocusNode.dispose();
    _listFocusNode.dispose();
    _sidebarScopeNode.dispose();
    _session.removeListener(_onSessionChanged);
    _session.dispose();
    super.dispose();
  }

  // ── lifecycle ──────────────────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      // hidden fires first on Android (Home button); both are idempotent.
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _session.suspend();
      case AppLifecycleState.resumed:
        _session.resume();
      default:
        break;
    }
  }

  // ── playback ───────────────────────────────────────────────────────────────

  Future<void> _open(Channel channel) async {
    await _session.open(channel);
    if (mounted) _showControls();
  }

  // ── favourite ──────────────────────────────────────────────────────────────

  Future<void> _toggleFavorite(Channel ch) async {
    if (_savingFavourite) return;
    _savingFavourite = true;
    try {
      final updated = await ref
          .read(channelLineupProvider.notifier)
          .toggleFavorite(ch);
      if (mounted) _session.patchChannel(updated);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Couldn’t update favourites. Try again.',
                'প্রিয় তালিকা বদলানো যায়নি। আবার চেষ্টা করুন।',
              ),
            ),
          ),
        );
      }
    } finally {
      _savingFavourite = false;
    }
  }

  // ── overlay ────────────────────────────────────────────────────────────────

  void _showControls() {
    if (_showChannelList) return;
    // Schedule a frame even when already visible so deferred focus can run.
    final needsFocus = !_showOverlay || _rootFocus.hasPrimaryFocus;
    if (!_showOverlay || needsFocus) setState(() => _showOverlay = true);
    _scheduleOverlayHide();
    if (needsFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_showChannelList &&
            _digits.isEmpty &&
            _session.error == null) {
          _focus(_playFocusNode);
        }
      });
    }
  }

  void _scheduleOverlayHide() {
    _hideTimer?.cancel();
    if (_showChannelList) return;
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _showOverlay = false);
      _focus(_rootFocus);
    });
  }

  void _toggleOverlay() {
    if (_showOverlay) {
      _scheduleOverlayHide();
    } else {
      _showControls();
    }
  }

  void _openChannelList() {
    final channels = _effectiveZapList;
    final current = _session.indexIn(channels);
    setState(() {
      _showChannelList = true;
      _sidebarTargetIndex = current >= 0
          ? current
          : (channels.isEmpty ? -1 : 0);
      _sidebarFocusedIndex = _sidebarTargetIndex;
    });
    _hideTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showChannelList) return;
      if (_sidebarTargetIndex < 0 || !_sidebarScroll.hasClients) {
        _focus(_sidebarAllFocus);
        return;
      }
      final offset = _sidebarTargetIndex * AppSpacing.tvSidebarTile - 180;
      _sidebarScroll.jumpTo(
        offset.clamp(0.0, _sidebarScroll.position.maxScrollExtent),
      );
      // A distant channel is built on the frame after the jump.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _showChannelList) _focus(_sidebarTargetFocus);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  void _closeChannelList({bool selectedChannel = false}) {
    setState(() => _showChannelList = false);
    if (!_showOverlay) {
      _focus(_rootFocus);
      return;
    }
    _scheduleOverlayHide();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_showChannelList && _session.error == null) {
        _focus(selectedChannel ? _playFocusNode : _listFocusNode);
      }
    });
  }

  // ── back navigation ────────────────────────────────────────────────────────

  void _handleBack() {
    if (!mounted || _backGuard.swallow) return;
    _backGuard.arm();
    if (_showChannelList) {
      _closeChannelList();
    } else if (_digits.isNotEmpty) {
      _digitTimer?.cancel();
      setState(() => _digits = '');
      _showControls();
    } else {
      context.pop();
    }
  }

  // ── number keys ──

  void _onDigit(int digit) {
    if (_digits.length >= 4) return;
    setState(() => _digits += '$digit');
    _focus(_rootFocus);
    _digitTimer?.cancel();
    _digitTimer = Timer(const Duration(seconds: 2), _commitDigits);
  }

  /// Channel numbers are lineup positions, the same everywhere, whichever
  /// list is being zapped. A lone 0 recalls the previous channel.
  void _commitDigits() {
    _digitTimer?.cancel();
    if (!mounted || _digits.isEmpty) return;
    final n = int.parse(_digits);
    setState(() => _digits = '');
    final list = _channels;
    if (n == 0) {
      _session.recall();
    } else if (n <= list.length) {
      _open(list[n - 1]);
    }
    if (_showChannelList) {
      _focus(_sidebarAllFocus);
    } else {
      _showControls();
    }
  }

  // ── key handling ───────────────────────────────────────────────────────────

  KeyEventResult _onKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.browserBack) {
      _handleBack();
      return KeyEventResult.handled;
    }

    if (_showChannelList) {
      if (key == LogicalKeyboardKey.arrowLeft) {
        _closeChannelList();
        return KeyEventResult.handled;
      }
      final isDown =
          key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.channelDown;
      final isUp =
          key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.channelUp;
      if (!_sidebarAllFocus.hasFocus && _effectiveZapList.isNotEmpty) {
        if (isDown && _sidebarFocusedIndex >= _effectiveZapList.length - 1) {
          return KeyEventResult.handled;
        }
        if (isUp && _sidebarFocusedIndex == 0) {
          _focus(_sidebarAllFocus);
          return KeyEventResult.handled;
        }
      }
      if (isDown || isUp) {
        if (key == LogicalKeyboardKey.channelDown ||
            key == LogicalKeyboardKey.channelUp) {
          FocusManager.instance.primaryFocus?.focusInDirection(
            isDown ? TraversalDirection.down : TraversalDirection.up,
          );
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }
    }

    final digit = _digitKeys[key];
    if (digit != null) {
      _onDigit(digit);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaLast) {
      _session.recall();
      return KeyEventResult.handled;
    }

    // Up/Down always change channel: the deck is one row, so they have no
    // other job and the remote behaves the same with controls shown or hidden.
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.channelUp) {
      _session.next();
      _showControls();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.channelDown) {
      _session.previous();
      _showControls();
      return KeyEventResult.handled;
    }

    if (!_showOverlay) {
      if (key == LogicalKeyboardKey.arrowRight && _session.error == null) {
        _openChannelList();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        _showControls();
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.gameButtonA) {
      if (_digits.isNotEmpty) {
        _commitDigits();
      } else if (_session.error != null) {
        _open(_session.currentChannel);
      } else {
        _toggleOverlay();
      }
      return KeyEventResult.handled;
    }

    final playbackCommand = switch (key) {
      LogicalKeyboardKey.mediaPlay => _session.play,
      LogicalKeyboardKey.mediaPause => _session.pause,
      LogicalKeyboardKey.mediaPlayPause || LogicalKeyboardKey.space =>
        _session.togglePlayback,
      _ => null,
    };
    if (playbackCommand != null) {
      unawaited(playbackCommand());
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaStop) {
      _session.stop();
      _showControls();
      return KeyEventResult.handled;
    }

    if (_showOverlay) _scheduleOverlayHide();
    return KeyEventResult.ignored;
  }

  // ── build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final lineup = ref.watch(channelLineupProvider);
    final playing = _session.currentChannel;
    final currentChannel = lineup.value?[playing.url] ?? playing;
    final error = _session.error;
    final zapList = _effectiveZapList;
    final still = MediaQuery.disableAnimationsOf(context);
    final fade = still ? Duration.zero : const Duration(milliseconds: 200);
    final slide = still ? Duration.zero : const Duration(milliseconds: 250);

    final screen = PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _rootFocus,
          autofocus: true,
          onKeyEvent: _onKeyEvent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // ── Video ─────────────────────────────────────────────────────
              Video(
                controller: _videoController,
                fit: BoxFit.contain,
                controls: NoVideoControls,
              ),

              // ── Buffering spinner ─────────────────────────────────────────
              if (error == null)
                StreamBuilder<bool>(
                  stream: _session.player.stream.buffering,
                  builder: (context, snap) => snap.data == true
                      ? BufferingIndicator(
                          speedBytesPerSec: _session.bufferSpeed,
                        )
                      : const SizedBox.shrink(),
                ),

              // ── Stream error ──────────────────────────────────────────────
              if (error != null)
                Positioned.fill(
                  child: StreamErrorView(
                    channelName: currentChannel.name,
                    error: error,
                  ),
                ),

              // ── Main overlay ──────────────────────────────────────────────
              AnimatedOpacity(
                opacity: _showOverlay && !_showChannelList && error == null
                    ? 1.0
                    : 0.0,
                duration: fade,
                child: ExcludeFocus(
                  excluding: !_showOverlay || _showChannelList || error != null,
                  child: IgnorePointer(
                    ignoring:
                        !_showOverlay || _showChannelList || error != null,
                    child: FocusTraversalGroup(
                      child: PlayerOverlay(
                        channel: currentChannel,
                        providerName: _currentProviderName,
                        channelNumber: lineup.value?.numberOf(playing.url),
                        channelTotal: _channels.length,
                        playing: _session.player.stream.playing,
                        initialPlaying: _session.player.state.playing,
                        onTogglePlayback: _session.togglePlayback,
                        drift: _session.drift,
                        onSync: () => snapToLiveEdge(_session.player),
                        onInteraction: _scheduleOverlayHide,
                        onBack: _handleBack,
                        onToggleList: _openChannelList,
                        playFocusNode: _playFocusNode,
                        listFocusNode: _listFocusNode,
                        onToggleFavorite: () => _toggleFavorite(currentChannel),
                      ),
                    ),
                  ),
                ),
              ),

              // ── Channel list sidebar ──────────────────────────────────────
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _showChannelList ? 1.0 : 0.0,
                  duration: fade,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0x26000000), Color(0x99000000)],
                      ),
                    ),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: slide,
                curve: Curves.easeOut,
                top: AppSpacing.sm,
                bottom: AppSpacing.sm,
                right: _showChannelList
                    ? AppSpacing.sm
                    : -(AppSpacing.tvSidebarWidth + AppSpacing.tvEdge),
                child: ExcludeFocus(
                  excluding: !_showChannelList,
                  child: IgnorePointer(
                    ignoring: !_showChannelList,
                    child: FocusScope(
                      node: _sidebarScopeNode,
                      child: ChannelListPanel(
                        channels: zapList,
                        // Only asked for rows from a loaded lineup.
                        numberOf: (channel) =>
                            lineup.value!.numberOf(channel.url)!,
                        currentChannel: currentChannel,
                        showingAll: _sidebarShowingAll,
                        onShowAll: () {
                          setState(() => _favouriteUrls = null);
                          _sidebarFocusedIndex = -1;
                          _focus(_sidebarAllFocus);
                          // An empty list has no scroll view until All fills it.
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && _sidebarScroll.hasClients) {
                              _sidebarScroll.jumpTo(0);
                            }
                          });
                        },
                        initialFocusIndex: _sidebarTargetIndex,
                        loading: lineup.isLoading && !lineup.hasValue,
                        scrollController: _sidebarScroll,
                        onSelectChannel: (ch) {
                          _favouriteUrls = null;
                          _closeChannelList(selectedChannel: true);
                          _open(ch);
                        },
                        onToggleFavorite: _toggleFavorite,
                        onItemFocused: (i) => _sidebarFocusedIndex = i,
                        initialChannelFocusNode: _sidebarTargetFocus,
                        allFocusNode: _sidebarAllFocus,
                      ),
                    ),
                  ),
                ),
              ),

              // ── Typed channel number ──
              if (_digits.isNotEmpty)
                Positioned(
                  top: AppSpacing.tvEdge,
                  left: AppSpacing.tvEdge,
                  right: AppSpacing.tvEdge,
                  child: Align(
                    alignment: Alignment.topRight,
                    child: ChannelNumberEntry(
                      digits: _digits,
                      channel: _digitTarget,
                    ),
                  ),
                ),

              // ── Auto-skip toast ───────────────────────────────────────────
              Positioned(
                left: AppSpacing.tvEdge,
                right: AppSpacing.tvEdge,
                bottom: 80,
                child: Center(
                  child: AnimatedOpacity(
                    opacity: _session.autoSkippedChannel != null ? 1.0 : 0.0,
                    duration: fade,
                    // lastAutoSkippedChannel keeps the text alive during
                    // fade-out so it doesn't vanish before opacity reaches 0.
                    child: AutoSkipToast(
                      channelName:
                          _session.autoSkippedChannel ??
                          _session.lastAutoSkippedChannel ??
                          '',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Always the dark variant: video reads best against a dark deck.
    return Theme(
      data: AppTheme.dark(ref.watch(paletteProvider)),
      child: screen,
    );
  }
}
