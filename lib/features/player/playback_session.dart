import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../../models/channel.dart';
import '../../services/error_log.dart';
import '../../services/playlist_repository.dart';
import '../../services/stream_resolver.dart';
import 'drift_tracker.dart';

/// Why playback stopped for good; the UI words it in the chosen language.
enum PlaybackError { channelUnavailable, noWorkingChannel }

/// Owns everything about *playing one channel and zapping through a list*:
/// the [Player], stream resolution, the load-generation
/// guard, the stall watchdog, auto-skip-on-failure, the one-shot mid-watch
/// re-resolve, and the proactive token-expiry refresh.
///
/// [PlayerScreen] owns only UI state (overlay visibility, sidebar, focus) and
/// reacts to this via [ChangeNotifier] — none of the race-prone timer/generation
/// logic below touches `setState` directly, so it can be driven and tested
/// without a widget tree.
class PlaybackSession extends ChangeNotifier {
  PlaybackSession({
    // The public param name (repository) must stay independent of the
    // private field name (_repository), so an initializing formal can't
    // replace this assignment without exposing the private field name.
    required PlaylistRepository repository,
    required Channel initialChannel,
    Player? player,
  }) : _repository = repository, // ignore: prefer_initializing_formals
       _currentChannel = initialChannel,
       player =
           player ??
           Player(
             configuration: const PlayerConfiguration(
               bufferSize: 32 * 1024 * 1024,
             ),
           ) {
    // Native open reports playing before it selects the media. Only advancing
    // playback can confirm that the stream actually started or recovered.
    _positionSubscription = this.player.stream.position.listen(_onProgress);
    _bufferingSubscription = this.player.stream.buffering.listen((buffering) {
      if (_acceptPlayerEvents && buffering) _startWatchdog();
    });
    _errorSubscription = this.player.stream.error.listen((reason) {
      if (!_acceptPlayerEvents) return;
      if (_markedWatched &&
          this.player.state.playing &&
          !this.player.state.buffering) {
        return;
      }
      _handleStreamFailure(reason);
    });
  }

  static const _streamTimeout = Duration(seconds: 20);

  final PlaylistRepository _repository;

  final Player player;

  /// Buffer download speed. A [ValueListenable] consumed directly by its
  /// display widget so per-event updates never rebuild the player screen.
  final bufferSpeed = ValueNotifier<double>(0);
  final drift = DriftTracker();

  /// Channels to zap through on prev/next/auto-skip. Read fresh on every
  /// call so this session never needs to know how the screen stores its
  /// channel/zap lists.
  List<Channel> Function() zapListProvider = () => const [];

  Channel _currentChannel;
  Channel get currentChannel => _currentChannel;

  /// The channel the user was on before their last own channel change
  /// (auto-skips don't count), for last-channel recall.
  Channel? _previousChannel;

  PlaybackError? _error;
  PlaybackError? get error => _error;

  /// Name of the channel just auto-skipped, while its toast is showing.
  String? autoSkippedChannel;

  /// Last auto-skipped channel, kept alive after [autoSkippedChannel] clears so
  /// the toast widget's text doesn't vanish before its fade-out finishes.
  String? lastAutoSkippedChannel;
  Timer? _toastTimer;

  int _loadGeneration = 0;
  bool _acceptPlayerEvents = false;
  bool _markedWatched = false;
  Duration _lastPosition = Duration.zero;
  Timer? _loadWatchdog;

  /// How many consecutive channels have been auto-skipped. Capped at the
  /// zap-list length so an all-dead playlist can't loop forever.
  int _autoSkipCount = 0;

  /// True once the current channel made playback progress. If it drops after
  /// playing, attempt one silent re-resolve before skipping (covers mid-watch
  /// token expiry the proactive timer missed, e.g. app was backgrounded).
  bool _channelDidPlay = false;
  int _reResolveCount = 0;

  Timer? _expiryTimer;
  bool _disposed = false;

  /// True while the app is in the background. Blocks every path that could
  /// (re)start playback — watchdog, auto-skip, expiry refresh, in-flight load.
  bool _suspended = false;

  /// Whether [suspend] interrupted an active or loading stream, so [resume]
  /// knows whether to restart it.
  bool _resumeOnReturn = false;

  late final StreamSubscription<Duration> _positionSubscription;
  late final StreamSubscription<bool> _bufferingSubscription;
  late final StreamSubscription<String> _errorSubscription;

  /// Index of [currentChannel] within [list], or -1 if not present.
  int indexIn(List<Channel> list) =>
      list.indexWhere((c) => c.url == _currentChannel.url);

  /// Opens [channel]. A no-op if it's already the channel on air and playing
  /// or buffering.
  Future<void> open(Channel channel, {bool resetSkipBudget = true}) async {
    if (_disposed || _suspended) return;
    if (channel.url == _currentChannel.url &&
        _acceptPlayerEvents &&
        (player.state.playing || player.state.buffering)) {
      return;
    }
    if (resetSkipBudget) {
      _autoSkipCount = 0;
      if (channel.url != _currentChannel.url) {
        _previousChannel = _currentChannel;
      }
    }
    _channelDidPlay = false;
    _reResolveCount = 0;
    _currentChannel = channel;
    _setError(null);
    notifyListeners();
    await _load();
  }

  void next({bool resetSkipBudget = true}) {
    final list = zapListProvider();
    if (list.isEmpty) return;
    final idx = indexIn(list);
    open(
      list[idx < 0 ? 0 : (idx + 1) % list.length],
      resetSkipBudget: resetSkipBudget,
    );
  }

  void previous({bool resetSkipBudget = true}) {
    final list = zapListProvider();
    if (list.isEmpty) return;
    final idx = indexIn(list);
    open(
      list[idx < 0 ? list.length - 1 : (idx - 1 + list.length) % list.length],
      resetSkipBudget: resetSkipBudget,
    );
  }

  /// Jumps back to the previous channel. No-op until the user has changed
  /// channel at least once.
  void recall() {
    final prev = _previousChannel;
    if (prev != null) open(prev);
  }

  void stop() {
    _loadGeneration++;
    _acceptPlayerEvents = false;
    _cancelWatchdog();
    _expiryTimer?.cancel();
    drift.reset();
    unawaited(player.stop());
  }

  /// App went to background: stop the stream outright (live TV has nothing
  /// to resume from) and cancel everything that could restart it.
  void suspend() {
    if (_suspended) return;
    _suspended = true;
    _resumeOnReturn = _error == null;
    stop();
  }

  /// App back in foreground: reload the channel if [suspend] interrupted it.
  void resume() {
    if (!_suspended) return;
    _suspended = false;
    if (_resumeOnReturn) _load();
  }

  /// Patches [updated] in as the current channel if it's the one on air —
  /// used by the screen after an out-of-band change (e.g. favourite toggle).
  void patchChannel(Channel updated) {
    if (updated.url == _currentChannel.url) {
      _currentChannel = updated;
      notifyListeners();
    }
  }

  /// Resolves (if needed) and opens the current channel. A generation counter
  /// guards every async suspension point so a superseded call can't clobber
  /// the stream a newer call already opened.
  Future<void> _load() async {
    if (_disposed || _suspended) return;
    final gen = ++_loadGeneration;
    _acceptPlayerEvents = false;
    _markedWatched = false;
    _lastPosition = Duration.zero;
    _cancelWatchdog();
    _expiryTimer?.cancel();
    _setError(null);
    drift.reset();

    final reference = _currentChannel.url;
    try {
      // Drain the previous open/stop before accepting events for this load.
      await player.stop();
      if (!_isCurrentLoad(gen)) return;
      var playable = reference;
      if (StreamResolver.isResolvable(reference)) {
        final resolved = await StreamResolver.resolve(reference);
        if (!_isCurrentLoad(gen)) return;
        playable = resolved.url;
        _scheduleExpiryRefresh(resolved.expiresAt);
      }
      drift.start(() => player.state.position);
      _acceptPlayerEvents = true;
      _startWatchdog();
      await player.open(Media(playable), play: true);
    } catch (e) {
      if (_isCurrentLoad(gen)) _handleStreamFailure('load failed: $e');
    }
  }

  bool _isCurrentLoad(int generation) =>
      !_disposed && !_suspended && generation == _loadGeneration;

  void _onProgress(Duration position) {
    if (!_acceptPlayerEvents ||
        !player.state.playing ||
        player.state.buffering) {
      return;
    }
    final previous = _lastPosition;
    _lastPosition = position;
    if (position <= previous || position <= Duration.zero) return;
    _cancelWatchdog();
    if (_markedWatched) return;
    _markedWatched = true;
    _channelDidPlay = true;
    _autoSkipCount = 0;
    drift.anchor(position);
    final channel = _currentChannel;
    unawaited(_repository.markWatched(channel));
    unawaited(_repository.recordChannelSuccess(channel));
  }

  void _scheduleExpiryRefresh(DateTime? expiresAt) {
    _expiryTimer?.cancel();
    if (expiresAt == null) return;
    final lead = expiresAt
        .subtract(const Duration(seconds: 60))
        .difference(DateTime.now());
    if (lead <= Duration.zero) return;
    _expiryTimer = Timer(lead, () {
      if (_disposed || _suspended) return;
      if (player.state.playing || player.state.buffering) _load();
    });
  }

  void _startWatchdog() {
    _loadWatchdog ??= Timer(_streamTimeout, () {
      _handleStreamFailure(
        'no playback progress after ${_streamTimeout.inSeconds}s',
      );
    });
  }

  void _cancelWatchdog() {
    _loadWatchdog?.cancel();
    _loadWatchdog = null;
  }

  /// Called on stream error or 20 s timeout. Acts like the user pressed next:
  /// advances to the next channel in the zap list and shows a brief toast.
  /// Stops after cycling through the whole zap list to avoid infinite loops.
  void _handleStreamFailure(String reason) {
    if (_disposed || _suspended) return;
    _acceptPlayerEvents = false;
    _cancelWatchdog();
    ErrorLog.instance.record('Stream ${_currentChannel.name} failed', reason);

    // Channel was playing then dropped → likely token expiry the proactive timer
    // missed (e.g. app was backgrounded over the expiry window). One silent retry.
    if (_channelDidPlay &&
        _reResolveCount < 1 &&
        StreamResolver.isResolvable(_currentChannel.url)) {
      _reResolveCount++;
      _load();
      return;
    }

    // Count it against the channel only when it's the first failure in a
    // chain: a run of consecutive failures usually means the network is
    // down, not that every channel in the list is dead.
    if (!_channelDidPlay && _autoSkipCount == 0) {
      _repository.recordChannelFailure(_currentChannel);
    }

    final zapList = zapListProvider();
    if (zapList.length < 2) {
      stop();
      _setError(PlaybackError.channelUnavailable);
      return;
    }
    if (_autoSkipCount >= zapList.length) {
      stop();
      _setError(PlaybackError.noWorkingChannel);
      return;
    }

    final skippedName = _currentChannel.name;
    _autoSkipCount++;
    _showAutoSkipToast(skippedName);
    next(resetSkipBudget: false);
  }

  void _showAutoSkipToast(String channelName) {
    _toastTimer?.cancel();
    lastAutoSkippedChannel = channelName;
    autoSkippedChannel = channelName;
    notifyListeners();
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (_disposed) return;
      autoSkippedChannel = null;
      notifyListeners();
    });
  }

  void _setError(PlaybackError? error) {
    if (_error == error) return;
    _error = error;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _acceptPlayerEvents = false;
    _cancelWatchdog();
    _expiryTimer?.cancel();
    _toastTimer?.cancel();
    _positionSubscription.cancel();
    _bufferingSubscription.cancel();
    _errorSubscription.cancel();
    // Player first: its cache-speed observer writes into bufferSpeed, so the
    // notifier must outlive the native callbacks.
    player.dispose();
    drift.dispose();
    bufferSpeed.dispose();
    super.dispose();
  }
}
