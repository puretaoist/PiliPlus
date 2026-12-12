// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/download_resume_policy.dart';

void main() {
  final range = parseContentRange('bytes 10-19/100')!;
  assert(range.startBytes == 10);
  assert(range.endBytesInclusive == 19);
  assert(range.totalBytes == 100);

  final openRange = parseContentRange('bytes 0-0/*')!;
  assert(openRange.startBytes == 0);
  assert(openRange.endBytesInclusive == 0);
  assert(openRange.totalBytes == null);

  final caseInsensitive = parseContentRange('Bytes 5-9/20')!;
  assert(caseInsensitive.startBytes == 5);
  assert(caseInsensitive.totalBytes == 20);

  assert(parseContentRange(null) == null);
  assert(parseContentRange('') == null);
  assert(parseContentRange('items 0-1/2') == null);
  assert(parseContentRange('bytes 1-0/2') == null);
  assert(parseContentRange('bytes 0-1/2') == null);
  assert(parseContentRange('bytes 0-1/2x') == null);

  final unsatisfied = parseContentRangeTotal('bytes */100')!;
  assert(unsatisfied.startBytes == null);
  assert(unsatisfied.totalBytes == 100);
  assert(parseContentRangeTotal('bytes 0-9/100')!.totalBytes == 100);
  assert(parseContentRangeTotal('bytes */x') == null);

  assert(resolveResumeOffset(0, 100, true) == 0);
  assert(resolveResumeOffset(40, 100, true) == 40);
  assert(resolveResumeOffset(40, 100, false) == 0);
  assert(resolveResumeOffset(100, 100, true) == 100);
  assert(resolveResumeOffset(120, 100, true) == 0);
  assert(resolveResumeOffset(5, 0, true) == 5);
  assert(resolveResumeOffset(5, 0, false) == 0);
  assert(resolveResumeOffset(-3, 100, true) == 0);
  assert(resolveResumeOffset(5, -1, true) == 5);

  assert(shouldAcceptPartialResponse(206, 'bytes 40-99/100', 40));
  assert(!shouldAcceptPartialResponse(200, 'bytes 40-99/100', 40));
  assert(!shouldAcceptPartialResponse(206, 'bytes 41-99/100', 40));
  assert(!shouldAcceptPartialResponse(206, null, 40));
  assert(!shouldAcceptPartialResponse(206, 'bytes 40-99/*', -1));

  assert(
    !shouldRestartForRangeMismatch(
      existingBytes: 40,
      requestedStart: 40,
      statusCode: 206,
      contentRange: 'bytes 40-99/100',
    ),
  );
  assert(
    shouldRestartForRangeMismatch(
      existingBytes: 40,
      requestedStart: 40,
      statusCode: 206,
      contentRange: 'bytes 41-99/100',
    ),
  );
  assert(
    shouldRestartForRangeMismatch(
      existingBytes: 40,
      requestedStart: 40,
      statusCode: 200,
      contentRange: null,
    ),
  );
  assert(
    !shouldRestartForRangeMismatch(
      existingBytes: 0,
      requestedStart: 0,
      statusCode: 200,
      contentRange: null,
    ),
  );
  assert(
    !shouldRestartForRangeMismatch(
      existingBytes: 100,
      requestedStart: 100,
      statusCode: 416,
      contentRange: 'bytes */100',
    ),
  );
  assert(
    shouldRestartForRangeMismatch(
      existingBytes: 40,
      requestedStart: 40,
      statusCode: 416,
      contentRange: 'bytes */100',
    ),
  );
  assert(
    shouldRestartForRangeMismatch(
      existingBytes: 40,
      requestedStart: 40,
      statusCode: 416,
      contentRange: null,
    ),
  );
  assert(
    !shouldRestartForRangeMismatch(
      existingBytes: 100,
      requestedStart: 100,
      statusCode: 416,
      contentRange: null,
      totalBytes: 100,
    ),
  );
  assert(
    shouldRestartForRangeMismatch(
      existingBytes: 40,
      requestedStart: 40,
      statusCode: 500,
      contentRange: null,
    ),
  );

  print('PASS download_resume_policy');
}
