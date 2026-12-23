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

enum _LoadState { idle, pending, opened }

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
    // Tests supply elapsed time from the same fake clock as their timers.
    Duration Function()? elapsed,
  }) : _repository = repository, // ignore: prefer_initializing_formals
       _elapsed = elapsed ?? _monotonicClock(),
       _currentChannel = initialChannel,
       player =
           player ??
           Player(
             configuration: const PlayerConfiguration(
               bufferSize: 32 * 1024 * 1024,
             ),
           );

  static const _streamTimeout = Duration(seconds: 20);

  static Duration Function() _monotonicClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  final Duration Function() _elapsed;

  final PlaylistRepository _repository;

  final Player player;

  /// Buffer download speed. A [ValueListenable] consumed directly by its
  /// display widget so per-event updates never rebuild the player screen.
  final bufferSpeed = ValueNotifier<double>(0);
  final drift = DriftTracker();

  /// Smooths [bufferSpeed] (α = 0.25: slow enough to read, fast enough to track
  /// real changes). A late native sample after disposal is ignored.
  void addBufferSpeedSample(double bytesPerSecond) {
    if (_disposed) return;
    bufferSpeed.value = bufferSpeed.value * 0.75 + bytesPerSecond * 0.25;
  }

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
  _LoadState _loadState = _LoadState.idle;
  bool _playRequested = false;

  bool get _acceptPlayerEvents =>
      _playRequested && _loadState == _LoadState.opened;
  bool _markedWatched = false;
  Duration _lastPosition = Duration.zero;
  Timer? _loadWatchdog;
  Duration _progressDeadline = Duration.zero;

  /// References that failed since the last explicit tune or healthy progress.
  final _attempted = <String>{};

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

  List<StreamSubscription<Object?>> _loadEvents = const [];

  /// Index of [currentChannel] within [list], or -1 if not present.
  int indexIn(List<Channel> list) =>
      list.indexWhere((c) => c.url == _currentChannel.url);

  /// Tunes [channel], unless a tune to that same channel is already active.
  Future<void> open(Channel channel) async {
    // While suspended this only records the request; [resume] loads it.
    if (_disposed) return;
    _attempted.clear();
    if (channel.url != _currentChannel.url) {
      _previousChannel = _currentChannel;
    } else if (_playRequested && _loadState != _LoadState.idle) {
      return;
    }
    await _tune(channel);
  }

  Future<void> _tune(Channel channel) async {
    _channelDidPlay = false;
    _reResolveCount = 0;
    _currentChannel = channel;
    _playRequested = true;
    _error = null;
    notifyListeners();
    await _load();
  }

  void next() {
    final list = zapListProvider();
    if (list.isEmpty) return;
    open(list[(indexIn(list) + 1) % list.length]);
  }

  void previous() {
    final list = zapListProvider();
    if (list.isEmpty) return;
    final idx = indexIn(list);
    open(list[idx < 0 ? list.length - 1 : (idx - 1 + list.length) % list.length]);
  }

  /// Jumps back to the previous channel. No-op until the user has changed
  /// channel at least once.
  void recall() {
    final prev = _previousChannel;
    if (prev != null) open(prev);
  }

  Future<void> play() async {
    if (_disposed || _suspended || _playRequested) return;
    _playRequested = true;
    switch (_loadState) {
      case _LoadState.idle:
        await open(_currentChannel);
      case _LoadState.pending:
        // Resolution is already in flight; its open will use the latest intent.
        break;
      case _LoadState.opened:
        _extendWatchdog();
        await player.play();
    }
  }

  Future<void> pause() async {
    if (_disposed || _suspended || !_playRequested) return;
    _playRequested = false;
    _cancelWatchdog();
    if (_loadState == _LoadState.opened) await player.pause();
  }

  Future<void> togglePlayback() => _playRequested ? pause() : play();

  void stop() {
    if (_disposed) return;
    _playRequested = false;
    _unload();
  }

  void _unload() {
    _loadGeneration++;
    _loadState = _LoadState.idle;
    _stopListeningToLoad();
    _cancelWatchdog();
    _expiryTimer?.cancel();
    drift.reset();
    unawaited(player.stop());
  }

  /// App went to background: stop the stream outright (live TV has nothing
  /// to resume from) and cancel everything that could restart it.
  void suspend() {
    if (_disposed || _suspended) return;
    _suspended = true;
    _unload();
  }

  /// App back in foreground: reload the channel if [suspend] interrupted it.
  void resume() {
    if (_disposed || !_suspended) return;
    _suspended = false;
    if (_playRequested) _load();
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
    if (_disposed || _suspended || !_playRequested) return;
    final gen = ++_loadGeneration;
    _loadState = _LoadState.pending;
    _stopListeningToLoad();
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
      _loadState = _LoadState.opened;
      _listenToLoad();
      if (_playRequested) _extendWatchdog();
      await player.open(Media(playable), play: _playRequested);
    } catch (e) {
      if (!_isCurrentLoad(gen)) return;
      if (_playRequested) {
        _handleStreamFailure('load failed: $e');
      } else {
        _loadState = _LoadState.idle;
        _stopListeningToLoad();
      }
    }
  }

  void _listenToLoad() {
    // Cancel old subscriptions before draining stop. Queued events from the
    // old load won't be delivered to the new subscriptions.
    _loadEvents = [
      player.stream.position.listen(_onProgress),
      player.stream.completed.listen((completed) {
        if (_acceptPlayerEvents && completed && player.state.completed) {
          _handleStreamFailure('live stream ended');
        }
      }),
      player.stream.error.listen((reason) {
        if (!_acceptPlayerEvents) return;
        // Backend diagnostics can be noisy during otherwise healthy playback.
        if (_markedWatched && player.state.playing && !player.state.buffering) {
          return;
        }
        _handleStreamFailure(reason);
      }),
    ];
  }

  void _stopListeningToLoad() {
    for (final subscription in _loadEvents) {
      unawaited(subscription.cancel());
    }
    _loadEvents = const [];
  }

  bool _isCurrentLoad(int generation) =>
      !_disposed && !_suspended && generation == _loadGeneration;

  void _onProgress(Duration position) {
    if (!_acceptPlayerEvents ||
        !player.state.playing ||
        player.state.buffering) {
      return;
    }
    // Native playing alone doesn't confirm that frames are advancing.
    if (position <= _lastPosition) return;
    _lastPosition = position;
    _extendWatchdog();
    if (_markedWatched) return;
    _markedWatched = true;
    _channelDidPlay = true;
    _attempted.clear();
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
      if (_acceptPlayerEvents) _load();
    });
  }

  void _extendWatchdog() {
    _progressDeadline = _elapsed() + _streamTimeout;
    _loadWatchdog ??= Timer(_streamTimeout, _checkWatchdog);
  }

  void _checkWatchdog() {
    final remaining = _progressDeadline - _elapsed();
    if (remaining > Duration.zero) {
      _loadWatchdog = Timer(remaining, _checkWatchdog);
    } else {
      _handleStreamFailure(
        'no playback progress after ${_streamTimeout.inSeconds}s',
      );
    }
  }

  void _cancelWatchdog() {
    _loadWatchdog?.cancel();
    _loadWatchdog = null;
  }

  /// Recover from a stream error, EOF, or a missed progress deadline. Falls
  /// back to the next channel in the zap list and shows a brief toast.
  /// Stops after cycling through the whole zap list to avoid infinite loops.
  void _handleStreamFailure(String reason) {
    if (_disposed || _suspended || !_playRequested) return;
    _loadState = _LoadState.idle;
    _stopListeningToLoad();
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
    if (!_channelDidPlay && _attempted.isEmpty) {
      unawaited(_repository.recordChannelFailure(_currentChannel));
    }
    _attempted.add(_currentChannel.url);

    final zapList = zapListProvider();
    final start = indexIn(zapList) + 1;
    for (var offset = 0; offset < zapList.length; offset++) {
      final candidate = zapList[(start + offset) % zapList.length];
      if (_attempted.contains(candidate.url)) continue;
      _showAutoSkipToast(_currentChannel.name);
      unawaited(_tune(candidate));
      return;
    }
    stop();
    _toastTimer?.cancel();
    autoSkippedChannel = null;
    _setError(_attempted.length == 1
        ? PlaybackError.channelUnavailable
        : PlaybackError.noWorkingChannel);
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
    _playRequested = false;
    _cancelWatchdog();
    _expiryTimer?.cancel();
    _toastTimer?.cancel();
    _stopListeningToLoad();
    // Player first: its cache-speed observer writes into bufferSpeed, so the
    // notifier must outlive the native callbacks.
    player.dispose();
    drift.dispose();
    bufferSpeed.dispose();
    super.dispose();
  }
}
