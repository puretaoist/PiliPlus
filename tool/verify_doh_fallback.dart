// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/utils/network/doh_engine.dart';

void _check(bool condition, String message) {
  if (!condition) {
    throw StateError(message);
  }
}

Future<ServerSocket> _startServer({void Function()? onConnection}) async {
  final server = await ServerSocket.bind(
    InternetAddress.anyIPv6,
    0,
    v6Only: false,
  );
  server.listen((socket) {
    onConnection?.call();
    socket.destroy();
  });
  return server;
}

DohEngine _engine() => DohEngine(
  enabled: () => true,
  resolveBudget: const Duration(milliseconds: 300),
  connectBudget: const Duration(milliseconds: 600),
  attemptTimeout: const Duration(milliseconds: 200),
  failureTtl: const Duration(seconds: 30),
)..debugForceEnabled = true;

Future<void> _verifyAllFailFallsBack() async {
  final engine = _engine();
  final failures = <String>[];
  engine.onFailure = (key, message) {
    failures.add(key);
  };
  engine.debugResolvers = [
    (host, budget) async => throw const SocketException('bili doh down'),
    (host, budget) async => throw const SocketException('cloudflare down'),
  ];

  final watch = Stopwatch()..start();
  final addresses = await engine.resolve('upos-sz-mirrorcos.bilivideo.com');
  watch.stop();
  _check(addresses.isEmpty, 'all resolvers failing must return empty');
  _check(
    watch.elapsed < const Duration(seconds: 1),
    'all resolvers failing must return fast, got ${watch.elapsed}',
  );
  _check(failures.contains('doh.resolve.fail'), 'failure callback not fired');
}

Future<void> _verifyHangRespectsBudget() async {
  final engine = _engine();
  final never = Completer<List<InternetAddress>>();
  engine.debugResolvers = [
    (host, budget) => never.future,
    (host, budget) => never.future,
  ];

  final watch = Stopwatch()..start();
  final addresses = await engine.resolve('upos-sz-mirrorcos.bilivideo.com');
  watch.stop();
  _check(addresses.isEmpty, 'hanging resolvers must return empty');
  _check(
    watch.elapsed < const Duration(seconds: 1),
    'hanging resolvers must respect the budget, got ${watch.elapsed}',
  );
}

Future<void> _verifySuccessIsCached() async {
  final engine = _engine();
  var calls = 0;
  engine.debugResolvers = [
    (host, budget) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return [InternetAddress('203.0.113.10')];
    },
  ];

  final first = await engine.resolve('upos-sz-mirrorcos.bilivideo.com');
  _check(first.length == 1, 'successful resolver must return one address');

  engine.debugResolvers = [
    (host, budget) => Completer<List<InternetAddress>>().future,
  ];
  final watch = Stopwatch()..start();
  final second = await engine.resolve('upos-sz-mirrorcos.bilivideo.com');
  watch.stop();
  _check(second.length == 1, 'cached resolve must return the same address');
  _check(calls == 1, 'cached resolve must not call the resolver again');
  _check(
    watch.elapsed < const Duration(milliseconds: 100),
    'cached resolve must be immediate, got ${watch.elapsed}',
  );
}

Future<void> _verifyFailureBackoff() async {
  final engine = DohEngine(
    enabled: () => true,
    resolveBudget: const Duration(milliseconds: 300),
    connectBudget: const Duration(milliseconds: 600),
    attemptTimeout: const Duration(milliseconds: 200),
    failureTtl: const Duration(milliseconds: 50),
  )..debugForceEnabled = true;
  var calls = 0;
  engine.debugResolvers = [
    (host, budget) {
      calls++;
      throw const SocketException('bili doh down');
    },
  ];
  const host = 'upos-sz-mirrorcos.bilivideo.com';

  await engine.resolve(host);
  _check(calls == 1, 'first resolve must attempt DoH once');
  await Future<void>.delayed(const Duration(milliseconds: 60));
  await engine.resolve(host);
  _check(calls == 2, 'failure cache must expire before the retry');
  await Future<void>.delayed(const Duration(milliseconds: 60));
  await engine.resolve(host);
  _check(
    calls == 2,
    'consecutive failures must lengthen the negative cache',
  );
}

Future<void> _verifyConnectFallsBackToSystemDns() async {
  var accepted = 0;
  final server = await _startServer(onConnection: () => accepted++);

  final engine = _engine();
  var fallbacks = 0;
  engine.onFallback = (key, message) => fallbacks++;
  engine.debugResolvers = [
    (host, budget) async => [InternetAddress('192.0.2.1')],
    (host, budget) async => throw const SocketException('cloudflare down'),
  ];

  final watch = Stopwatch()..start();
  final task = await engine.connect(
    Uri.parse('http://localhost:${server.port}/'),
    null,
    null,
  );
  final socket = await task.socket;
  watch.stop();
  socket.destroy();

  _check(
    watch.elapsed < const Duration(seconds: 3),
    'unreachable DoH address must fall back quickly, got ${watch.elapsed}',
  );
  _check(fallbacks == 1, 'fallback callback not fired exactly once');
  await Future<void>.delayed(const Duration(milliseconds: 200));
  _check(accepted > 0, 'system DNS fallback did not reach the local server');

  // 失败地址已被负缓存，下一次连接应直接走系统 DNS。
  final again = Stopwatch()..start();
  final task2 = await engine.connect(
    Uri.parse('http://localhost:${server.port}/'),
    null,
    null,
  );
  final socket2 = await task2.socket;
  again.stop();
  socket2.destroy();
  _check(
    again.elapsed < const Duration(milliseconds: 500),
    'cached DoH failure must skip resolution, got ${again.elapsed}',
  );

  await server.close();
}

Future<void> _verifyConnectUsesDohAddress() async {
  final server = await _startServer();
  final engine = _engine();
  engine.debugResolvers = [
    (host, budget) async => [InternetAddress.loopbackIPv4],
  ];

  final watch = Stopwatch()..start();
  final task = await engine.connect(
    Uri.parse('http://doh-probe.invalid:${server.port}/'),
    null,
    null,
  );
  final socket = await task.socket;
  watch.stop();
  socket.destroy();

  _check(
    watch.elapsed < const Duration(milliseconds: 500),
    'DoH address should be used directly, got ${watch.elapsed}',
  );
  await server.close();
}

Future<void> _verifyLiveNetwork() async {
  const host = 'upos-sz-mirrorcos.bilivideo.com';
  final failures = <String>[];
  final engine = DohEngine(
    enabled: () => true,
    onFailure: (key, message) => failures.add(key),
  );
  final watch = Stopwatch()..start();
  final addresses = await engine.resolve(host);
  watch.stop();
  print(
    'live resolve: ${addresses.map((item) => item.address).join(',')} '
    'in ${watch.elapsedMilliseconds}ms failures=$failures',
  );
  _check(
    watch.elapsed < const Duration(seconds: 5),
    'live resolve must stay inside the budget, got ${watch.elapsed}',
  );
}

Future<void> main() async {
  await _verifyAllFailFallsBack();
  await _verifyHangRespectsBudget();
  await _verifySuccessIsCached();
  await _verifyFailureBackoff();
  await _verifyConnectFallsBackToSystemDns();
  await _verifyConnectUsesDohAddress();
  if (Platform.environment['DOH_LIVE'] == '1') {
    await _verifyLiveNetwork();
  }
  print('PASS doh_fallback_runtime');
}
