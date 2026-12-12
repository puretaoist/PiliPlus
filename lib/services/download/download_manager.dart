import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/utils/download_resume_policy.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:dio/dio.dart';

class DownloadManager {
  final String url;
  final String path;
  final void Function(int, int)? onReceiveProgress;
  final void Function([Object? error]) onDone;

  DownloadStatus _status = DownloadStatus.downloading;

  DownloadStatus get status => _status;
  final _cancelToken = CancelToken();
  late Future<void> task;

  DownloadManager({
    required this.url,
    required this.path,
    required this.onReceiveProgress,
    required this.onDone,
  }) {
    task = _start();
  }

  Future<void> _start() async {
    final file = File(path);
    if (!file.existsSync()) {
      file.createSync(recursive: true);
    }

    int received = await file.length();
    var requestedStart = resolveResumeOffset(received, 0, true);
    IOSink? sink;

    Future<void> closeSink() async {
      final current = sink;
      sink = null;
      if (current != null) {
        try {
          await current.close();
        } catch (_) {}
      }
    }

    Future<void> onError(Object e) async {
      await closeSink();
      if (_status == DownloadStatus.downloading) {
        _status = DownloadStatus.failDownload;
      }
      onDone(e);
    }

    Response<ResponseBody>? response;
    var restarted = false;

    while (true) {
      try {
        response = await _request(requestedStart);
      } on DioException catch (e) {
        await onError(e);
        return;
      }

      final data = response.data!;
      final statusCode = response.statusCode ?? 0;
      final contentRange = response.headers.value('content-range');

      if (statusCode == 416) {
        final total = parseContentRangeTotal(contentRange)?.totalBytes;
        if (total != null &&
            total > 0 &&
            resolveResumeOffset(received, total, true) == total) {
          await _discardResponseBody(data);
          onReceiveProgress?.call(total, total);
          _status = DownloadStatus.completed;
          onDone();
          return;
        }
        if (restarted) {
          await onError(
            HttpException('HTTP 416 after restart for $url'),
          );
          return;
        }
        restarted = true;
        requestedStart = 0;
        received = 0;
        await _discardResponseBody(data);
        continue;
      }

      if (shouldRestartForRangeMismatch(
        existingBytes: received,
        requestedStart: requestedStart,
        statusCode: statusCode,
        contentRange: contentRange,
      )) {
        if (restarted) {
          await onError(
            HttpException(
              'Range response mismatch after restart: '
              'HTTP $statusCode, Content-Range: $contentRange',
            ),
          );
          return;
        }
        restarted = true;
        if (statusCode == 200) {
          received = 0;
          requestedStart = 0;
          break;
        }
        requestedStart = 0;
        received = 0;
        await _discardResponseBody(data);
        continue;
      }

      if (statusCode != 200 &&
          !shouldAcceptPartialResponse(
            statusCode,
            contentRange,
            requestedStart,
          )) {
        await onError(
          HttpException(
            'Unexpected download response: HTTP $statusCode, '
            'Content-Range: $contentRange',
          ),
        );
        return;
      }
      break;
    }

    final data = response.data!;
    final statusCode = response.statusCode ?? 0;
    final probe = parseContentRange(response.headers.value('content-range'));
    final total = statusCode == 206
        ? probe?.totalBytes ??
              (data.contentLength >= 0 ? received + data.contentLength : 0)
        : data.contentLength >= 0
        ? data.contentLength
        : 0;

    onReceiveProgress?.call(received, total);

    final output = file.openWrite(
      mode: received == 0 ? FileMode.writeOnly : FileMode.writeOnlyAppend,
    );
    sink = output;

    int? last;
    try {
      await for (final chunk in data.stream) {
        output.add(chunk);
        received += chunk.length;
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        if (last != now) {
          last = now;
          onReceiveProgress?.call(received, total);
        }
      }
      await closeSink();
    } catch (e) {
      await onError(e);
      return;
    }

    if (total > 0 && received != total) {
      await onError(HttpException('Incomplete download: $received/$total'));
      return;
    }
    if (received == 0) {
      await onError(const HttpException('Empty download response'));
      return;
    }

    _status = DownloadStatus.completed;
    onDone();
  }

  Future<Response<ResponseBody>> _request(int start) {
    return Request.http11Dio.get<ResponseBody>(
      url.http2https,
      options: Options(
        headers: {if (start > 0) 'range': 'bytes=$start-'},
        responseType: ResponseType.stream,
        validateStatus: (status) =>
            status == 200 || status == 206 || status == 416,
      ),
      cancelToken: _cancelToken,
    );
  }

  Future<void> _discardResponseBody(ResponseBody data) async {
    try {
      await data.stream.drain<void>();
    } catch (_) {}
  }

  Future<void> cancel({required bool isDelete}) {
    if (!isDelete && _status == DownloadStatus.downloading) {
      _status = DownloadStatus.pause;
    }
    if (!_cancelToken.isCancelled) {
      _cancelToken.cancel();
    }
    return task;
  }
}
