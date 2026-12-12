import 'dart:async';
import 'dart:math' as math;

/// Why a live message socket stopped being usable.
enum LiveDisconnectReason {
  normalClose,
  socketError,
  heartbeatTimeout,
  connectFailed,
}

/// Pure reconnect decisions: exponential backoff, jitter, cap and health check.
class LiveReconnectPolicy {
  const LiveReconnectPolicy({
    this.baseDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 30),
    this.multiplier = 2,
    this.jitterRatio = 0.2,
    this.heartbeatInterval = const Duration(seconds: 30),
    this.heartbeatTimeout = const Duration(seconds: 75),
    this.healthCheckInterval = const Duration(seconds: 10),
    this.stableConnectionDuration = const Duration(seconds: 60),
  });

  final Duration baseDelay;
  final Duration maxDelay;
  final double multiplier;
  final double jitterRatio;
  final Duration heartbeatInterval;
  final Duration heartbeatTimeout;
  final Duration healthCheckInterval;
  final Duration stableConnectionDuration;

  /// [attempt] is zero-based: the first reconnect uses [baseDelay].
  ///
  /// [randomFraction] is expected to be in [0, 1]. The final delay is capped
  /// by [maxDelay] after jitter, so callers never wait longer than the cap.
  Duration nextDelay(int attempt, {required double randomFraction}) {
    if (attempt < 0) {
      throw ArgumentError.value(attempt, 'attempt', 'must be >= 0');
    }
    final safeRandom = (randomFraction.isFinite ? randomFraction : 0.5)
        .clamp(0.0, 1.0)
        .toDouble();
    final rawMs =
        baseDelay.inMilliseconds * math.pow(multiplier, attempt).toDouble();
    final cappedMs = math.min(
      rawMs,
      maxDelay.inMilliseconds.toDouble(),
    );
    final jitterFactor = (safeRandom * 2 - 1) * jitterRatio;
    final jitteredMs = cappedMs * (1 + jitterFactor);
    final boundedMs = jitteredMs.clamp(
      0.0,
      maxDelay.inMilliseconds.toDouble(),
    );
    return Duration(milliseconds: boundedMs.round());
  }

  bool isHeartbeatTimedOut({
    required DateTime lastActivityAt,
    required DateTime now,
    Duration? timeout,
  }) {
    return now.difference(lastActivityAt) >= (timeout ?? heartbeatTimeout);
  }
}

/// Monotonic connection epoch. Every reconnect gets a newer generation, so
/// callbacks and queued events from an old socket can be rejected.
class LiveConnectionGeneration {
  int _value = 0;
  bool _closed = false;

  int get value => _value;
  bool get isClosed => _closed;

  int begin() {
    if (_closed) return -1;
    return ++_value;
  }

  bool isCurrent(int generation) {
    return !_closed && generation > 0 && generation == _value;
  }

  void invalidate() {
    if (!_closed) _value++;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _value++;
  }
}

abstract class LiveSocketConnection {
  Stream<dynamic> get stream;

  void send(List<int> data);

  Future<void> close();
}

typedef LiveConnectCallback = Future<LiveSocketConnection> Function(
  int generation,
);
typedef LiveConnectedCallback = void Function(
  int generation,
  LiveSocketConnection connection,
);
typedef LiveMessageCallback = void Function(int generation, dynamic data);
typedef LiveHeartbeatCallback = void Function(
  int generation,
  LiveSocketConnection connection,
);
typedef LiveDisconnectedCallback = void Function(
  int generation,
  LiveDisconnectReason reason,
  Object? error,
);
typedef LiveReconnectScheduledCallback = void Function(
  int attempt,
  Duration delay,
);

/// Socket-agnostic reconnect loop used by the live danmaku transport.
///
/// It owns timers, the active connection and the generation guard. The caller
/// only provides transport callbacks, which keeps this file runnable on a plain
/// Dart VM.
class LiveReconnectController {
  LiveReconnectController({
    required this.connect,
    required this.onConnected,
    required this.onMessage,
    required this.onHeartbeat,
    this.onDisconnected,
    this.onReconnectScheduled,
    this.policy = const LiveReconnectPolicy(),
    DateTime Function()? now,
    double Function()? random,
  }) : _now = now ?? DateTime.now,
       _random = random ?? _nextRandom;

  final LiveConnectCallback connect;
  final LiveConnectedCallback onConnected;
  final LiveMessageCallback onMessage;
  final LiveHeartbeatCallback onHeartbeat;
  final LiveDisconnectedCallback? onDisconnected;
  final LiveReconnectScheduledCallback? onReconnectScheduled;
  final LiveReconnectPolicy policy;
  final DateTime Function() _now;
  final double Function() _random;

  static final math.Random _randomGenerator = math.Random();
  static double _nextRandom() => _randomGenerator.nextDouble();

  final LiveConnectionGeneration _generation = LiveConnectionGeneration();
  LiveSocketConnection? _connection;
  // ignore: cancel_subscriptions
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  Timer? _healthTimer;
  Timer? _stabilityTimer;
  DateTime? _lastInboundAt;
  bool _started = false;
  bool _connecting = false;
  int _reconnectAttempt = 0;

  int get generation => _generation.value;
  bool get isClosed => _generation.isClosed;
  bool isCurrentGeneration(int generation) => _generation.isCurrent(generation);

  Future<void> start() async {
    if (_started || _generation.isClosed) return;
    _started = true;
    await _connect();
  }

  /// Active close: cancels all timers and never schedules another reconnect.
  Future<void> close() async {
    if (_generation.isClosed) return;
    _generation.close();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _cancelConnectionTimers();
    final subscription = _subscription;
    final connection = _connection;
    _subscription = null;
    _connection = null;
    await subscription?.cancel();
    await connection?.close();
  }

  Future<void> _connect() async {
    if (_generation.isClosed || _connecting || _connection != null) return;
    _connecting = true;
    final generation = _generation.begin();
    if (generation < 0) {
      _connecting = false;
      return;
    }

    LiveSocketConnection? connection;
    try {
      connection = await connect(generation);
    } catch (error) {
      _connecting = false;
      if (_generation.isClosed) {
        await connection?.close();
        return;
      }
      _generation.invalidate();
      onDisconnected?.call(
        generation,
        LiveDisconnectReason.connectFailed,
        error,
      );
      _scheduleReconnect();
      return;
    }

    _connecting = false;
    if (!_generation.isCurrent(generation)) {
      await connection.close();
      return;
    }

    _connection = connection;
    _lastInboundAt = _now();
    _subscription = connection.stream.listen(
      (dynamic data) => _handleData(generation, data),
      onError: (Object error, StackTrace _) => _handleDisconnect(
        generation,
        LiveDisconnectReason.socketError,
        error,
      ),
      onDone: () => _handleDisconnect(
        generation,
        LiveDisconnectReason.normalClose,
        null,
      ),
      cancelOnError: false,
    );
    _startConnectionTimers(generation);
    _stabilityTimer = Timer(policy.stableConnectionDuration, () {
      if (_generation.isCurrent(generation)) {
        _reconnectAttempt = 0;
      }
    });
    try {
      onConnected(generation, connection);
    } catch (error) {
      _handleDisconnect(
        generation,
        LiveDisconnectReason.socketError,
        error,
      );
    }
  }

  void _handleData(int generation, dynamic data) {
    if (!_generation.isCurrent(generation)) return;
    _lastInboundAt = _now();
    onMessage(generation, data);
  }

  void _handleDisconnect(
    int generation,
    LiveDisconnectReason reason,
    Object? error,
  ) {
    if (!_generation.isCurrent(generation)) return;
    _generation.invalidate();
    _cancelConnectionTimers();
    final subscription = _subscription;
    final connection = _connection;
    _subscription = null;
    _connection = null;
    unawaited(subscription?.cancel() ?? Future<void>.value());
    if (connection != null) {
      unawaited(connection.close());
    }
    onDisconnected?.call(generation, reason, error);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_generation.isClosed ||
        _reconnectTimer != null ||
        _connecting ||
        _connection != null) {
      return;
    }
    final attempt = _reconnectAttempt;
    final delay = policy.nextDelay(
      attempt,
      randomFraction: _random(),
    );
    _reconnectAttempt = attempt + 1;
    onReconnectScheduled?.call(attempt, delay);
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_generation.isClosed) return;
      unawaited(_connect());
    });
  }

  void _startConnectionTimers(int generation) {
    _cancelConnectionTimers();
    _heartbeatTimer = Timer.periodic(policy.heartbeatInterval, (_) {
      if (!_generation.isCurrent(generation)) {
        _heartbeatTimer?.cancel();
        return;
      }
      final connection = _connection;
      if (connection == null) return;
      try {
        onHeartbeat(generation, connection);
      } catch (error) {
        _handleDisconnect(
          generation,
          LiveDisconnectReason.socketError,
          error,
        );
      }
    });
    _healthTimer = Timer.periodic(policy.healthCheckInterval, (_) {
      if (!_generation.isCurrent(generation)) {
        _healthTimer?.cancel();
        return;
      }
      final lastInboundAt = _lastInboundAt;
      if (lastInboundAt == null) return;
      if (policy.isHeartbeatTimedOut(
        lastActivityAt: lastInboundAt,
        now: _now(),
      )) {
        _handleDisconnect(
          generation,
          LiveDisconnectReason.heartbeatTimeout,
          null,
        );
      }
    });
  }

  void _cancelConnectionTimers() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _healthTimer?.cancel();
    _healthTimer = null;
    _stabilityTimer?.cancel();
    _stabilityTimer = null;
  }
}
