class DownloadRangeProbe {
  const DownloadRangeProbe({
    this.startBytes,
    this.endBytesInclusive,
    this.totalBytes,
  });

  final int? startBytes;
  final int? endBytesInclusive;
  final int? totalBytes;
}

final RegExp _contentRangePattern = RegExp(
  r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$',
  caseSensitive: false,
);
final RegExp _unsatisfiedRangePattern = RegExp(
  r'^bytes\s+\*/(\d+)$',
  caseSensitive: false,
);

DownloadRangeProbe? parseContentRange(String? contentRange) {
  final match = _contentRangePattern.firstMatch(contentRange?.trim() ?? '');
  if (match == null) {
    return null;
  }
  final start = int.tryParse(match.group(1)!);
  final end = int.tryParse(match.group(2)!);
  if (start == null || end == null || start < 0 || end < start) {
    return null;
  }
  final totalText = match.group(3)!;
  int? total;
  if (totalText != '*') {
    total = int.tryParse(totalText);
    if (total == null || total <= end) {
      return null;
    }
  }
  return DownloadRangeProbe(
    startBytes: start,
    endBytesInclusive: end,
    totalBytes: total,
  );
}

DownloadRangeProbe? parseContentRangeTotal(String? contentRange) {
  final value = contentRange?.trim() ?? '';
  final match = _unsatisfiedRangePattern.firstMatch(value);
  if (match != null) {
    final total = int.tryParse(match.group(1)!);
    return total == null ? null : DownloadRangeProbe(totalBytes: total);
  }
  return parseContentRange(value);
}

int resolveResumeOffset(
  int existingBytes,
  int totalBytes,
  bool supportsRanges,
) {
  final existing = existingBytes < 0 ? 0 : existingBytes;
  final total = totalBytes < 0 ? 0 : totalBytes;
  if (total > 0 && existing == total) {
    return total;
  }
  if (existing > 0 && supportsRanges && (total == 0 || existing < total)) {
    return existing;
  }
  return 0;
}

bool shouldAcceptPartialResponse(
  int statusCode,
  String? contentRange,
  int requestedStart,
) {
  if (statusCode != 206 || requestedStart < 0) {
    return false;
  }
  final probe = parseContentRange(contentRange);
  if (probe == null) {
    return false;
  }
  return probe.startBytes == requestedStart;
}

bool shouldRestartForRangeMismatch({
  required int existingBytes,
  required int requestedStart,
  required int statusCode,
  required String? contentRange,
  int? totalBytes,
}) {
  if (statusCode == 206) {
    return !shouldAcceptPartialResponse(
      statusCode,
      contentRange,
      requestedStart,
    );
  }
  if (statusCode == 200) {
    return existingBytes > 0;
  }
  if (statusCode == 416) {
    final total =
        parseContentRangeTotal(contentRange)?.totalBytes ?? totalBytes;
    if (total == null || total <= 0) {
      return true;
    }
    return existingBytes != total;
  }
  return true;
}
