import 'package:PiliPlus/utils/bas/bas_models.dart';

enum BasTokenKind { id, number, hex, time, string, symbol, end }

class BasToken {
  const BasToken(this.kind, this.text, this.line, this.column);

  final BasTokenKind kind;
  final String text;
  final int line;
  final int column;
}

/// 只接受 BAS 的词法契约，不是 JavaScript 求值器。
class BasLexer {
  BasLexer(this.source, {this.retainStrings = true});

  final String source;
  final bool retainStrings;
  int _offset = 0;
  int _line = 1;
  int _column = 1;

  static final RegExp _timePattern = RegExp(
    r'^(?:(?:\d*\.)?\d+(?:[eE][+-]?\d+)?)(?:ms|h|m|s)',
  );
  static final RegExp _timeComponent = RegExp(
    r'((?:[0-9]*\.)?[0-9]+(?:[eE][+-]?[0-9]+)?)(ms|h|m|s)',
  );
  static final RegExp _decimal = RegExp(
    r'^(?:\d*\.)?\d+(?:[eE][+-]?\d+)?',
  );

  BasToken next() {
    while (_offset < source.length) {
      final c = source[_offset];
      if (c == ' ' || c == '\t' || c == '\u000c' || c == '\r' || c == '\n') {
        _advance();
        continue;
      }
      if (source.startsWith('//', _offset)) {
        while (_offset < source.length &&
            source[_offset] != '\n' &&
            source[_offset] != '\r') {
          _advance();
        }
        continue;
      }
      break;
    }

    final row = _line;
    final col = _column;
    if (_offset >= source.length) {
      return BasToken(BasTokenKind.end, '', row, col);
    }

    final c = source[_offset];
    if (c == '"') return _string(row, col);

    if (_isIdStart(c)) {
      final start = _offset;
      _advance();
      while (_offset < source.length &&
          (_isIdStart(source[_offset]) || _isDigit(source[_offset]))) {
        _advance();
      }
      return BasToken(
        BasTokenKind.id,
        source.substring(start, _offset),
        row,
        col,
      );
    }

    if (source.startsWith('0x', _offset) || source.startsWith('0X', _offset)) {
      final start = _offset;
      _advance();
      _advance();
      final digits = _offset;
      while (_offset < source.length && _hex(source[_offset]) != null) {
        _advance();
      }
      if (digits == _offset) _fail('Expected hexadecimal digits', row, col);
      return BasToken(
        BasTokenKind.hex,
        source.substring(start, _offset),
        row,
        col,
      );
    }

    if (_isDigit(c) || c == '.') {
      final rest = source.substring(_offset);
      final timeMatch = _timePattern.firstMatch(rest);
      if (timeMatch != null && timeMatch.group(0)!.isNotEmpty) {
        final start = _offset;
        var lastRank = -1;
        for (final match in _timeComponent.allMatches(timeMatch.group(0)!)) {
          final unit = match.group(2)!;
          final rank = switch (unit) {
            'h' => 0,
            'm' => 1,
            's' => 2,
            _ => 3,
          };
          if (rank <= lastRank) {
            _fail('Time components must be ordered h, m, s, ms', row, col);
          }
          lastRank = rank;
        }
        final text = timeMatch.group(0)!;
        for (var i = 0; i < text.length; i++) {
          _advance();
        }
        return BasToken(
          BasTokenKind.time,
          source.substring(start, _offset),
          row,
          col,
        );
      }
      final match = _decimal.firstMatch(rest);
      if (match != null) {
        final start = _offset;
        for (var i = 0; i < match.group(0)!.length; i++) {
          _advance();
        }
        return BasToken(
          BasTokenKind.number,
          source.substring(start, _offset),
          row,
          col,
        );
      }
    }

    if ('=()[]{},;%+-.'.contains(c)) {
      _advance();
      return BasToken(BasTokenKind.symbol, c, row, col);
    }
    _fail("Unexpected character '$c'", row, col);
  }

  BasToken _string(int row, int col) {
    _advance();
    final buffer = StringBuffer();
    while (_offset < source.length) {
      final c = source[_offset];
      _advance();
      if (c == '"') {
        return BasToken(
          BasTokenKind.string,
          retainStrings ? buffer.toString() : '',
          row,
          col,
        );
      }
      if (c == '\r' || c == '\n') {
        _fail('Unescaped newline in string', row, col);
      }
      if (c == '\\') {
        if (_offset >= source.length) _fail('Unterminated escape', row, col);
        final escape = source[_offset];
        _advance();
        final decoded = switch (escape) {
          'n' => '\n',
          'r' => '\r',
          't' => '\t',
          '\\' => '\\',
          "'" => "'",
          '"' => '"',
          'x' => _hexEscape(2, row, col),
          'u' => _hexEscape(4, row, col),
          _ => _fail('Invalid escape \\$escape', row, col),
        };
        buffer.write(decoded);
      } else {
        buffer.write(c);
      }
    }
    _fail('Unterminated string', row, col);
  }

  String _hexEscape(int count, int row, int col) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      if (_offset >= source.length) {
        _fail('Incomplete hexadecimal escape', row, col);
      }
      final digit = _hex(source[_offset]);
      if (digit == null) _fail('Invalid hexadecimal escape', _line, _column);
      value = value * 16 + digit;
      _advance();
    }
    return String.fromCharCode(value);
  }

  void _advance() {
    final c = source[_offset++];
    if (c == '\n' || c == '\r') {
      if (c != '\n' || _offset < 2 || source[_offset - 2] != '\r') _line++;
      _column = 1;
    } else {
      _column++;
    }
  }

  static bool _isDigit(String c) =>
      c.compareTo('0') >= 0 && c.compareTo('9') <= 0;

  static bool _isIdStart(String c) {
    final code = c.codeUnitAt(0);
    return (code >= 65 && code <= 90) ||
        (code >= 97 && code <= 122) ||
        c == '_' ||
        c == r'$' ||
        c == '@';
  }

  static int? _hex(String c) {
    final code = c.codeUnitAt(0);
    if (code >= 48 && code <= 57) return code - 48;
    if (code >= 97 && code <= 102) return code - 97 + 10;
    if (code >= 65 && code <= 70) return code - 65 + 10;
    return null;
  }

  Never _fail(String message, int row, int col) =>
      throw BasParseException(message, row, col);
}
