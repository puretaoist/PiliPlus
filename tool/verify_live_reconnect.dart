// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/utils/live_reconnect_policy.dart';

Future<void> main() async {
  await _verifyBackoffGenerationAndActiveClose();
  await _verifyCloseDuringBackoff();
  await _verifyHeartbeatTimeout();
  print('PASS live_reconnect_runtime');
}

Future<void> _verifyBackoffGenerationAndActiveClose() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final sockets = <WebSocket>[];
  var accepted = 0;
  server.listen((request) {
    unawaited(() async {
      try {
        final socket = await WebSocketTransformer.upgrade(request);
        sockets.add(socket);
        accepted++;
        final index = accepted;
        socket.add('message-$index');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await socket.close();
      } catch (_) {}
    }());
  });

  final delays = <Duration>[];
  final messages = <String>[];
  final generations = <int>[];
  final enough = Completer<void>();
  final controller = LiveReconnectController(
    connect: (generation) async {
      final socket = await WebSocket.connect(
        'ws://127.0.0.1:${server.port}',
      );
      return _IoLiveConnection(socket);
    },
    onConnected: (generation, connection) {},
    onMessage: (generation, data) {
      messages.add(data as String);
      generations.add(generation);
      if (messages.length == 5 && !enough.isCompleted) {
        enough.complete();
      }
    },
    onHeartbeat: (generation, connection) {},
    onDisconnected: (generation, reason, error) {},
    onReconnectScheduled: (attempt, delay) => delays.add(delay),
    policy: const LiveReconnectPolicy(
      baseDelay: Duration(milliseconds: 40),
      maxDelay: Duration(milliseconds: 160),
      multiplier: 2,
      jitterRatio: 0,
      heartbeatInterval: Duration(seconds: 30),
      heartbeatTimeout: Duration(seconds: 60),
      healthCheckInterval: Duration(seconds: 20),
    ),
    random: () => 0.5,
  );

  await controller.start();
  await enough.future.timeout(const Duration(seconds: 10));
  _expect(accepted >= 5, 'must reconnect after each server close: $accepted');
  _expect(
    delays.length >= 4,
    'must schedule at least four reconnects: ${delays.length}',
  );
  final firstFour = [
    for (final delay in delays.take(4)) delay.inMilliseconds,
  ];
  _expect(
    firstFour.join(',') == '40,80,160,160',
    'backoff must be exponential with cap: $firstFour',
  );
  _expect(
    messages.join(',') == 'message-1,message-2,message-3,message-4,message-5',
    'each connection must receive the server message: $messages',
  );
  _expect(
    generations.toSet().length == generations.length,
    'each reconnect must use a fresh generation: $generations',
  );
  _expect(
    !controller.isCurrentGeneration(generations.first),
    'old generation must be stale after reconnect',
  );
  _expect(
    controller.isCurrentGeneration(generations.last),
    'latest generation must be current',
  );

  final acceptedBeforeClose = accepted;
  await controller.close();
  await Future<void>.delayed(const Duration(milliseconds: 500));
  _expect(
    accepted == acceptedBeforeClose,
    'active close must not reconnect: $acceptedBeforeClose -> $accepted',
  );

  for (final socket in sockets) {
    try {
      await socket.close();
    } catch (_) {}
  }
  await server.close(force: true);

  print('  backoff: ${firstFour.join(', ')} ms');
  print('  messages: ${messages.join(', ')}');
  print('  generations: ${generations.join(', ')}');
  print(
    '  stale generation: ${generations.first} rejected '
    '(current ${controller.generation})',
  );
  print('  active close: no reconnect after 500 ms');
}

Future<void> _verifyCloseDuringBackoff() async {
  var attempts = 0;
  final scheduled = Completer<void>();
  final reasons = <LiveDisconnectReason>[];
  final controller = LiveReconnectController(
    connect: (generation) {
      attempts++;
      throw StateError('connect failed');
    },
    onConnected: (generation, connection) {},
    onMessage: (generation, data) {},
    onHeartbeat: (generation, connection) {},
    onDisconnected: (generation, reason, error) => reasons.add(reason),
    onReconnectScheduled: (attempt, delay) {
      if (!scheduled.isCompleted) scheduled.complete();
    },
    policy: const LiveReconnectPolicy(
      baseDelay: Duration(milliseconds: 50),
      maxDelay: Duration(milliseconds: 50),
      jitterRatio: 0,
    ),
    random: () => 0.5,
  );

  await controller.start();
  await scheduled.future.timeout(const Duration(seconds: 2));
  _expect(attempts == 1, 'connect failure must schedule one retry: $attempts');
  _expect(
    reasons.single == LiveDisconnectReason.connectFailed,
    'connect failure reason mismatch: $reasons',
  );
  await controller.close();
  await Future<void>.delayed(const Duration(milliseconds: 200));
  _expect(attempts == 1, 'active close must cancel pending backoff: $attempts');
  print('  connect failure: backoff scheduled, active close cancelled it');
}

Future<void> _verifyHeartbeatTimeout() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final sockets = <WebSocket>[];
  var accepted = 0;
  server.listen((request) {
    unawaited(() async {
      try {
        final socket = await WebSocketTransformer.upgrade(request);
        sockets.add(socket);
        socket.listen(
          (dynamic _) {},
          onError: (Object _) {},
          onDone: () {},
        );
        accepted++;
        socket.add('heartbeat-$accepted');
      } catch (_) {}
    }());
  });

  final timeoutSeen = Completer<void>();
  final reconnected = Completer<void>();
  final controller = LiveReconnectController(
    connect: (generation) async {
      final socket = await WebSocket.connect(
        'ws://127.0.0.1:${server.port}',
      );
      return _IoLiveConnection(socket);
    },
    onConnected: (generation, connection) {},
    onMessage: (generation, data) {
      if (data == 'heartbeat-2' && !reconnected.isCompleted) {
        reconnected.complete();
      }
    },
    onHeartbeat: (generation, connection) {},
    onDisconnected: (generation, reason, error) {
      if (reason == LiveDisconnectReason.heartbeatTimeout &&
          !timeoutSeen.isCompleted) {
        timeoutSeen.complete();
      }
    },
    onReconnectScheduled: (attempt, delay) {},
    policy: const LiveReconnectPolicy(
      baseDelay: Duration(milliseconds: 30),
      maxDelay: Duration(milliseconds: 60),
      multiplier: 2,
      jitterRatio: 0,
      heartbeatInterval: Duration(milliseconds: 20),
      heartbeatTimeout: Duration(milliseconds: 50),
      healthCheckInterval: Duration(milliseconds: 10),
    ),
    random: () => 0.5,
  );

  await controller.start();
  await timeoutSeen.future.timeout(const Duration(seconds: 5));
  await reconnected.future.timeout(const Duration(seconds: 5));
  _expect(accepted >= 2, 'heartbeat timeout must reconnect: $accepted');

  final acceptedBeforeClose = accepted;
  await controller.close();
  await Future<void>.delayed(const Duration(milliseconds: 300));
  _expect(
    accepted == acceptedBeforeClose,
    'active close after heartbeat timeout must not reconnect: '
    '$acceptedBeforeClose -> $accepted',
  );

  for (final socket in sockets) {
    try {
      await socket.close();
    } catch (_) {}
  }
  await server.close(force: true);

  print('  heartbeat timeout: reconnected (connections=$accepted)');
}

class _IoLiveConnection implements LiveSocketConnection {
  _IoLiveConnection(this._socket);

  final WebSocket _socket;

  @override
  Stream<dynamic> get stream => _socket;

  @override
  void send(List<int> data) {
    _socket.add(data);
  }

  @override
  Future<void> close() => _socket.close();
}

void _expect(bool condition, String message) {
  assert(condition, message);
  if (!condition) throw StateError(message);
}
