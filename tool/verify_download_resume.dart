// ignore_for_file: avoid_print

import 'dart:io';

import 'package:PiliPlus/utils/download_resume_policy.dart';

const int _totalBytes = 64;
final List<int> _expected = List<int>.generate(
  _totalBytes,
  (index) => (index * 37 + 11) & 0xff,
);

final HttpClient _client = HttpClient();

class _ProbeResponse {
  const _ProbeResponse(this.statusCode, this.contentRange, this.body);

  final int statusCode;
  final String? contentRange;
  final List<int> body;
}

void _check(bool condition, String message) {
  if (!condition) {
    throw StateError(message);
  }
}

bool _sameBytes(List<int> actual, List<int> expected) {
  if (actual.length != expected.length) {
    return false;
  }
  for (var index = 0; index < actual.length; index++) {
    if (actual[index] != expected[index]) {
      return false;
    }
  }
  return true;
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    try {
      await _handleRequest(request);
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  });

  final tempDir = await Directory.systemTemp.createTemp(
    'piliplus_download_resume_',
  );
  try {
    await _verifyServerModes(server);
    await _verifyReferenceDownloads(server, tempDir);
    print('PASS download_resume');
  } finally {
    _client.close(force: true);
    await tempDir.delete(recursive: true);
    await server.close(force: true);
  }
}

int? _parseRangeStart(String? value) {
  if (value == null) {
    return null;
  }
  final match = RegExp(r'^bytes=(\d+)-$').firstMatch(value.trim());
  return match == null ? null : int.tryParse(match.group(1)!);
}

Future<void> _handleRequest(HttpRequest request) async {
  final mode = request.uri.queryParameters['mode'] ?? '206';
  final requestedStart = _parseRangeStart(
    request.headers.value(HttpHeaders.rangeHeader),
  );
  final response = request.response
    ..headers.contentType = ContentType.binary
    ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

  if (mode == '416' && requestedStart != null) {
    response
      ..statusCode = HttpStatus.requestedRangeNotSatisfiable
      ..headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes */$_totalBytes',
      )
      ..contentLength = 0;
    await response.close();
    return;
  }

  if (mode == '200' || requestedStart == null) {
    response
      ..statusCode = HttpStatus.ok
      ..contentLength = _expected.length
      ..add(_expected);
    await response.close();
    return;
  }

  if (requestedStart >= _totalBytes) {
    response
      ..statusCode = HttpStatus.requestedRangeNotSatisfiable
      ..headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes */$_totalBytes',
      )
      ..contentLength = 0;
    await response.close();
    return;
  }

  var bodyStart = requestedStart;
  if (mode == 'wrongStart') {
    bodyStart = requestedStart + 1;
    if (bodyStart >= _totalBytes) {
      bodyStart = requestedStart == 0 ? _totalBytes - 1 : requestedStart - 1;
    }
  }

  final body = _expected.sublist(bodyStart);
  response
    ..statusCode = HttpStatus.partialContent
    ..headers.set(
      HttpHeaders.contentRangeHeader,
      'bytes $bodyStart-${_totalBytes - 1}/$_totalBytes',
    )
    ..contentLength = body.length
    ..add(body);
  await response.close();
}

Uri _uri(HttpServer server, String mode) {
  return Uri(
    scheme: 'http',
    host: server.address.address,
    port: server.port,
    path: '/download',
    queryParameters: {'mode': mode},
  );
}

Future<_ProbeResponse> _fetch(Uri uri, {int? start}) async {
  final request = await _client.getUrl(uri);
  if (start != null) {
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
  }
  final response = await request.close();
  final contentRange = response.headers.value(HttpHeaders.contentRangeHeader);
  final body = <int>[];
  await for (final chunk in response) {
    body.addAll(chunk);
  }
  return _ProbeResponse(response.statusCode, contentRange, body);
}

Future<void> _verifyServerModes(HttpServer server) async {
  final partial = await _fetch(_uri(server, '206'), start: 16);
  _check(partial.statusCode == 206, '206 mode status: ${partial.statusCode}');
  _check(
    shouldAcceptPartialResponse(206, partial.contentRange, 16),
    '206 mode rejected: ${partial.contentRange}',
  );
  final partialProbe = parseContentRange(partial.contentRange);
  _check(partialProbe != null, '206 mode Content-Range did not parse');
  _check(partialProbe!.startBytes == 16, '206 mode wrong start');
  _check(partialProbe.totalBytes == _totalBytes, '206 mode wrong total');
  _check(
    _sameBytes(partial.body, _expected.sublist(16)),
    '206 mode body mismatch',
  );

  final ignored = await _fetch(_uri(server, '200'), start: 16);
  _check(ignored.statusCode == 200, '200 mode status: ${ignored.statusCode}');
  _check(
    shouldRestartForRangeMismatch(
      existingBytes: 16,
      requestedStart: 16,
      statusCode: ignored.statusCode,
      contentRange: ignored.contentRange,
    ),
    '200 mode did not request a restart',
  );
  _check(_sameBytes(ignored.body, _expected), '200 mode body mismatch');

  final wrong = await _fetch(_uri(server, 'wrongStart'), start: 16);
  _check(wrong.statusCode == 206, 'wrong-start status: ${wrong.statusCode}');
  _check(
    !shouldAcceptPartialResponse(206, wrong.contentRange, 16),
    'wrong-start response was accepted: ${wrong.contentRange}',
  );
  _check(
    shouldRestartForRangeMismatch(
      existingBytes: 16,
      requestedStart: 16,
      statusCode: wrong.statusCode,
      contentRange: wrong.contentRange,
    ),
    'wrong-start response did not request a restart',
  );
  final wrongProbe = parseContentRange(wrong.contentRange);
  _check(wrongProbe != null, 'wrong-start Content-Range did not parse');
  _check(wrongProbe!.startBytes == 17, 'wrong-start header was not wrong');
  _check(
    _sameBytes(wrong.body, _expected.sublist(17)),
    'wrong-start body mismatch',
  );

  final unsatisfied = await _fetch(_uri(server, '416'), start: 16);
  _check(unsatisfied.statusCode == 416, '416 mode status');
  final unsatisfiedTotal = parseContentRangeTotal(unsatisfied.contentRange);
  _check(unsatisfiedTotal != null, '416 Content-Range did not parse');
  _check(unsatisfiedTotal!.totalBytes == _totalBytes, '416 total mismatch');
  _check(
    shouldRestartForRangeMismatch(
      existingBytes: 16,
      requestedStart: 16,
      statusCode: unsatisfied.statusCode,
      contentRange: unsatisfied.contentRange,
    ),
    '416 partial download did not request a restart',
  );

  final satisfied = await _fetch(_uri(server, '416'), start: _totalBytes);
  _check(satisfied.statusCode == 416, '416 complete status');
  final satisfiedTotal = parseContentRangeTotal(satisfied.contentRange);
  _check(satisfiedTotal != null, '416 complete Content-Range did not parse');
  _check(
    !shouldRestartForRangeMismatch(
      existingBytes: _totalBytes,
      requestedStart: _totalBytes,
      statusCode: satisfied.statusCode,
      contentRange: satisfied.contentRange,
    ),
    '416 complete download requested a restart',
  );
  _check(
    resolveResumeOffset(
          _totalBytes,
          satisfiedTotal!.totalBytes!,
          true,
        ) ==
        _totalBytes,
    '416 complete offset was not complete',
  );

  print('verified HTTP 206 / 200 / wrong-start / 416');
}

Future<void> _verifyReferenceDownloads(
  HttpServer server,
  Directory tempDir,
) async {
  for (final mode in ['206', '200', 'wrongStart', '416']) {
    final output = File(
      '${tempDir.path}${Platform.pathSeparator}$mode.bin',
    );
    await output.writeAsBytes(_expected.sublist(0, 16));
    await _referenceDownload(_uri(server, mode), output);
    await _verifyFile(output, '$mode reference');
  }

  final completed = File(
    '${tempDir.path}${Platform.pathSeparator}416_complete.bin',
  );
  await completed.writeAsBytes(_expected);
  await _referenceDownload(_uri(server, '416'), completed);
  await _verifyFile(completed, '416 complete reference');

  print('verified reference downloads on disk');
}

Future<void> _referenceDownload(Uri uri, File output) async {
  var received = await output.length();
  var restarted = false;

  while (true) {
    final request = await _client.getUrl(uri);
    if (received > 0) {
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=$received-');
    }
    final response = await request.close();
    final statusCode = response.statusCode;
    final contentRange = response.headers.value(
      HttpHeaders.contentRangeHeader,
    );

    if (statusCode == 416) {
      final total = parseContentRangeTotal(contentRange)?.totalBytes;
      if (total != null &&
          total > 0 &&
          resolveResumeOffset(received, total, true) == total) {
        await response.drain<void>();
        return;
      }
      _check(!restarted, '416 repeated after restart');
      restarted = true;
      await response.drain<void>();
      await output.writeAsBytes(const <int>[]);
      received = 0;
      continue;
    }

    final restart = shouldRestartForRangeMismatch(
      existingBytes: received,
      requestedStart: received,
      statusCode: statusCode,
      contentRange: contentRange,
    );
    if (restart) {
      _check(!restarted, 'range mismatch repeated after restart');
      restarted = true;
      if (statusCode == 200) {
        await output.writeAsBytes(const <int>[]);
        received = 0;
      } else {
        await response.drain<void>();
        await output.writeAsBytes(const <int>[]);
        received = 0;
        continue;
      }
    }

    final int total;
    if (statusCode == 206) {
      _check(
        shouldAcceptPartialResponse(statusCode, contentRange, received),
        '206 response was not accepted: $contentRange',
      );
      total =
          parseContentRange(contentRange)?.totalBytes ??
          (response.contentLength >= 0 ? received + response.contentLength : 0);
    } else {
      total = response.contentLength >= 0 ? response.contentLength : 0;
    }

    final sink = output.openWrite(
      mode: received == 0 ? FileMode.writeOnly : FileMode.writeOnlyAppend,
    );
    try {
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
      }
      await sink.close();
    } catch (_) {
      await sink.close();
      rethrow;
    }

    _check(
      total <= 0 || received == total,
      'reference length mismatch: $received/$total',
    );
    _check(received > 0, 'reference download was empty');
    return;
  }
}

Future<void> _verifyFile(File file, String label) async {
  final actual = await file.readAsBytes();
  _check(
    actual.length == _expected.length,
    '$label length: ${actual.length}/${_expected.length}',
  );
  _check(_sameBytes(actual, _expected), '$label bytes mismatch');
}
