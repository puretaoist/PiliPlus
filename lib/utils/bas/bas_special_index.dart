import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

const int _readBuffer = 4096;

class BasSpecialEntry {
  const BasSpecialEntry(
    this.offset,
    this.byteLength,
    this.startTimeMs,
    this.mode,
  );

  final int offset;
  final int byteLength;
  final int startTimeMs;
  final int mode;
}

/// 不下载内容字段，只顺序扫描 protobuf 的 offset/时间/模式。
class BasSpecialIndexReader {
  BasSpecialIndexReader(this.byteLength, this._readRange);

  final int byteLength;
  final Future<Uint8List> Function(int offset, int count) _readRange;

  int _position = 0;
  int _bufferOffset = 0;
  Uint8List _buffer = Uint8List(0);

  Future<BasSpecialEntry?> next() async {
    while (_position < byteLength) {
      final entryOffset = _position;
      final tag = await _readVarint(byteLength);
      if (tag >> 3 != 1 || tag & 7 != 2) {
        await _skipField(tag & 7, byteLength);
        continue;
      }
      final elementEnd = await _readDelimitedEnd(byteLength);
      final envelopeLength = elementEnd - entryOffset;
      var startTimeMs = 0;
      var mode = 1;
      var hasProgress = false;
      var hasMode = false;
      while (_position < elementEnd) {
        final elementTag = await _readVarint(elementEnd);
        final wireType = elementTag & 7;
        final field = elementTag >> 3;
        if (field == 2 && wireType == 0) {
          startTimeMs = await _readVarint(elementEnd);
          hasProgress = true;
        } else if (field == 3 && wireType == 0) {
          mode = await _readVarint(elementEnd);
          hasMode = true;
        } else {
          await _skipField(wireType, elementEnd);
        }
        // 服务端按字段号序列化；progress(2)/mode(3) 之后只剩内容等无关字段。
        if (hasMode && (hasProgress || field > 3)) {
          _position = elementEnd;
          break;
        }
      }
      return BasSpecialEntry(
        entryOffset,
        envelopeLength,
        startTimeMs,
        mode,
      );
    }
    return null;
  }

  Future<int> _readDelimitedEnd(int limit) async {
    final length = await _readVarint(limit);
    _ensureAvailable(length, limit);
    return _position + length;
  }

  Future<void> _skipField(int wireType, int limit) async {
    switch (wireType) {
      case 0:
        await _readVarint(limit);
      case 1:
        _skipBytes(8, limit);
      case 2:
        _position = await _readDelimitedEnd(limit);
      case 5:
        _skipBytes(4, limit);
      default:
        throw StateError('Unsupported protobuf wire type $wireType');
    }
  }

  void _skipBytes(int count, int limit) {
    _ensureAvailable(count, limit);
    _position += count;
  }

  void _ensureAvailable(int count, int limit) {
    if (count < 0 || count > limit - _position) {
      throw StateError('Truncated protobuf field at $_position');
    }
  }

  Future<int> _readVarint(int limit) async {
    var value = 0;
    for (var index = 0; index < 10; index++) {
      final next = await _readByte(limit);
      if (index == 9 && next > 1) {
        throw StateError('Protobuf varint exceeds 64 bits at $_position');
      }
      value |= (next & 0x7f) << (index * 7);
      if (next & 0x80 == 0) return value;
    }
    throw StateError('Unterminated protobuf varint at $_position');
  }

  Future<int> _readByte(int limit) async {
    if (_position >= limit) {
      throw StateError('Truncated protobuf varint at $_position');
    }
    final index = _position - _bufferOffset;
    if (index < 0 || index >= _buffer.length) {
      final count = math.min(_readBuffer, byteLength - _position);
      final bytes = await _readRange(_position, count);
      if (bytes.length != count) {
        throw StateError('Range at $_position returned ${bytes.length}/$count');
      }
      _bufferOffset = _position;
      _buffer = bytes;
    }
    final result = _buffer[_position - _bufferOffset];
    _position++;
    return result;
  }
}
