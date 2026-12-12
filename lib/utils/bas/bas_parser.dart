import 'package:PiliPlus/utils/bas/bas_easing.dart';
import 'package:PiliPlus/utils/bas/bas_lexer.dart';
import 'package:PiliPlus/utils/bas/bas_models.dart';

/// BAS 语言的独立实现；不做 JavaScript 求值。
abstract final class BasScriptParser {
  static BasProgram parse(String source) => _Parser(source).parse();

  static int parseDurationMs(String source) =>
      _Parser(source, timingOnly: true).parseDurationMs();

  static const Set<String> reservedWords = {
    'def',
    'let',
    'set',
    'then',
    'apply',
    'clone',
  };

  static final RegExp timeComponents = RegExp(
    r'((?:[0-9]*\.)?[0-9]+(?:[eE][+-]?[0-9]+)?)(ms|h|m|s)',
  );

  static const Set<String> textMutable = {
    'x',
    'y',
    'scale',
    'alpha',
    'color',
    'rotateX',
    'rotateY',
    'rotateZ',
    'content',
    'fontSize',
  };
  static const Set<String> buttonMutable = {
    'x',
    'y',
    'text',
    'fontSize',
  };
  static const Set<String> pathMutable = {'x', 'y', 'alpha'};

  static final Map<BasElementType, Map<String, BasValue>> defaultAttributes = {
    for (final type in BasElementType.values) type: _buildDefaults(type),
  };

  static final Map<BasElementType, Set<String>> definitionProperties = {
    for (final entry in defaultAttributes.entries)
      entry.key: {
        ...entry.value.keys,
        'duration',
        ...switch (entry.key) {
          BasElementType.text => {'parent', 'width', 'height'},
          BasElementType.button => {'target'},
          BasElementType.path => {'d', 'viewBox', 'width', 'height'},
        },
      },
  };

  static const Set<String> textKeys = {
    'content',
    'text',
    'fontFamily',
    'd',
    'viewBox',
    'parent',
  };
  static const Set<String> numericKeys = {
    'x',
    'y',
    'zIndex',
    'scale',
    'alpha',
    'color',
    'anchorX',
    'anchorY',
    'fontSize',
    'bold',
    'textShadow',
    'strokeWidth',
    'strokeColor',
    'rotateX',
    'rotateY',
    'rotateZ',
    'textColor',
    'textAlpha',
    'fillColor',
    'fillAlpha',
    'width',
    'height',
    'borderColor',
    'borderAlpha',
    'borderWidth',
  };

  static Set<String> mutableProperties(BasElementType type) => switch (type) {
    BasElementType.text => textMutable,
    BasElementType.button => buttonMutable,
    BasElementType.path => pathMutable,
  };

  static Map<String, BasValue> _buildDefaults(BasElementType type) {
    BasNumber n(double value) => BasNumber(value);
    BasText t(String value) => BasText(value);
    final common = <String, BasValue>{
      'x': n(0),
      'y': n(0),
      'zIndex': n(0),
      'scale': n(1),
    };
    return {
      ...common,
      ...switch (type) {
        BasElementType.text => <String, BasValue>{
          'content': t('请输入内容'),
          'alpha': n(1),
          'color': n(16777215),
          'anchorX': n(0),
          'anchorY': n(0),
          'fontSize': n(25),
          'fontFamily': t('SimHei'),
          'bold': n(1),
          'textShadow': n(1),
          'strokeWidth': n(0),
          'strokeColor': n(16777215),
          'rotateX': n(0),
          'rotateY': n(0),
          'rotateZ': n(0),
        },
        BasElementType.button => <String, BasValue>{
          'text': t('请输入内容'),
          'fontSize': n(25),
          'textColor': n(0),
          'textAlpha': n(1),
          'fillColor': n(16777215),
          'fillAlpha': n(1),
        },
        BasElementType.path => <String, BasValue>{
          'alpha': n(1),
          'borderColor': n(0),
          'borderAlpha': n(1),
          'borderWidth': n(0),
          'fillColor': n(16777215),
          'fillAlpha': n(1),
        },
      },
    };
  }
}

class _Definition {
  const _Definition(this.type, this.attrs, this.token);

  final BasElementType type;
  final Map<String, BasValue> attrs;
  final BasToken token;
}

class _Template {
  const _Template(this.type, this.defaults, this.attrs);

  final BasElementType type;
  final Map<String, BasValue> defaults;
  final Map<String, BasValue> attrs;
}

sealed class _SetNode {
  const _SetNode();

  int get duration;
}

class _SetUnit extends _SetNode {
  const _SetUnit({
    required this.target,
    required this.attrs,
    required this.duration,
    required this.easing,
    required this.order,
    required this.location,
  });

  final String target;
  final Map<String, BasValue> attrs;
  @override
  final int duration;
  final String easing;
  final int order;
  final BasToken location;
}

class _SetGroup extends _SetNode {
  const _SetGroup({
    required this.children,
    required this.serial,
    required this.location,
  });

  final List<_SetNode> children;
  final bool serial;
  final BasToken location;

  @override
  int get duration {
    if (serial) {
      var sum = 0;
      for (final child in children) {
        sum += child.duration;
      }
      return sum;
    }
    var max = 0;
    for (final child in children) {
      if (child.duration > max) max = child.duration;
    }
    return max;
  }
}

class _Parser {
  _Parser(String source, {this.timingOnly = false})
    : lexer = BasLexer(source, retainStrings: !timingOnly) {
    token = lexer.next();
    following = lexer.next();
  }

  final bool timingOnly;
  final BasLexer lexer;
  late BasToken token;
  late BasToken following;
  final Map<String, _Definition> objects = {};
  final Map<String, _Template> templates = {};
  final List<_SetNode> sets = [];
  int generated = 0;
  int order = 0;

  BasProgram parse() {
    _parseStatements();
    final transitions = <BasTransition>[];
    for (var group = 0; group < sets.length; group++) {
      _flatten(sets[group], 0, group, transitions);
    }
    final elements = <BasElement>[];
    for (final entry in objects.entries) {
      final name = entry.key;
      final definition = entry.value;
      final attrs = <String, BasValue>{
        ...BasScriptParser.defaultAttributes[definition.type]!,
        ...definition.attrs,
      };
      final durationValue = attrs['duration'];
      var lifetime = 4000;
      if (durationValue != null) {
        lifetime = _time(durationValue, definition.token);
      } else {
        var max = 0;
        for (final transition in transitions) {
          if (transition.elementName != name) continue;
          final end = _checkedAdd(
            transition.startTimeMs,
            transition.durationMs,
            definition.token,
          );
          if (end > max) max = end;
        }
        lifetime = max > 0 ? max : 4000;
      }
      final parent = definition.type == BasElementType.text
          ? attrs['parent'] == null
                ? null
                : _string(attrs['parent']!, definition.token)
          : null;
      final target = definition.type == BasElementType.button
          ? attrs['target'] == null
                ? null
                : _target(attrs['target']!, definition.token)
          : null;
      elements.add(
        BasElement(
          name: name,
          type: definition.type,
          attributes: attrs,
          durationMs: lifetime,
          parentName: parent,
          target: target,
        ),
      );
    }
    _checkParents(elements);

    final texts = <String>[];
    for (final element in elements) {
      if (element.type != BasElementType.path) {
        texts.add(
          basText(
            element.attributes,
            element.type == BasElementType.text ? 'content' : 'text',
          ),
        );
      }
    }
    for (final transition in transitions) {
      final raw =
          transition.properties['content'] ?? transition.properties['text'];
      if (raw == null) continue;
      final value = raw is BasArray
          ? (raw.values.isEmpty ? null : raw.values.first)
          : raw;
      if (value is BasText) {
        texts.add(value.value);
      } else if (value is BasReference) {
        texts.add(value.name);
      }
    }
    var duration = 0;
    for (final element in elements) {
      if (element.durationMs > duration) duration = element.durationMs;
    }
    return BasProgram(
      elements: elements,
      transitions: transitions,
      durationMs: duration,
      textContent: texts.join('\n'),
    );
  }

  int parseDurationMs() {
    _parseStatements();
    final ends = <String, int>{};
    for (final node in sets) {
      _collectEnds(node, 0, ends);
    }
    var max = 0;
    for (final entry in objects.entries) {
      final duration = entry.value.attrs['duration'];
      final value = duration != null
          ? _time(duration, entry.value.token)
          : (ends[entry.key] ?? 4000);
      if (value > max) max = value;
    }
    return max;
  }

  void _parseStatements() {
    while (token.kind != BasTokenKind.end) {
      switch (token.text) {
        case 'def':
          _definition();
          break;
        case 'let':
          _binding();
          break;
        case 'set':
        case '{':
          sets.add(_setExpression());
          break;
        default:
          _fail('Expected def, let or set');
      }
    }
  }

  void _collectEnds(_SetNode node, int start, Map<String, int> ends) {
    switch (node) {
      case _SetUnit():
        final end = _checkedAdd(start, node.duration, node.location);
        final old = ends[node.target] ?? 0;
        if (end > old) ends[node.target] = end;
        break;
      case _SetGroup():
        var next = start;
        for (final child in node.children) {
          _collectEnds(child, next, ends);
          if (node.serial) {
            next = _checkedAdd(next, child.duration, node.location);
          }
        }
        break;
    }
  }

  void _definition() {
    _expect('def');
    final typeToken = _id();
    final type = _elementType(typeToken);
    final name = _id().text;
    if (_accept('(')) {
      final parameters = _attributes(')', retainAll: true);
      final attrs = _block();
      templates[name] = _Template(type, parameters, attrs);
      objects.remove(name);
    } else {
      objects[name] = _Definition(type, _block(), typeToken);
      templates.remove(name);
    }
    _accept(';');
  }

  void _binding() {
    _expect('let');
    final name = _id().text;
    _expect('=');
    final temporary = _objectExpression();
    final definition = objects.remove(temporary);
    if (definition == null) _fail("Unknown object '$temporary'");
    objects[name] = definition;
    templates.remove(name);
    _accept(';');
  }

  String _objectExpression() {
    if (_accept('(')) {
      final name = _objectExpression();
      if (token.text == '{') {
        final definition = objects[name];
        if (definition == null) _fail("Unknown object '$name'");
        objects[name] = _Definition(
          definition.type,
          {...definition.attrs, ..._block()},
          definition.token,
        );
      }
      _expect(')');
      return name;
    }
    final base = _id();
    late String name;
    do {
      name = '@bas_${generated++}';
    } while (objects.containsKey(name) || templates.containsKey(name));

    final _Definition definition;
    if (_accept('(')) {
      final template = templates[base.text];
      if (template == null) _fail("Unknown template '${base.text}'", base);
      final positional = <BasValue>[];
      final named = <String, BasValue>{};
      if (!_accept(')')) {
        while (true) {
          if (token.kind == BasTokenKind.id && following.text == '=') {
            final parameter = _id();
            _expect('=');
            if (!template.defaults.containsKey(parameter.text)) {
              _fail(
                "Unknown template parameter '${parameter.text}'",
                parameter,
              );
            }
            named[parameter.text] = _value(false);
          } else {
            positional.add(_value(false));
          }
          if (!_accept(',')) {
            _expect(')');
            break;
          }
          if (_accept(')')) break;
        }
      }
      final parameters = <String, BasValue>{...named};
      var position = 0;
      for (final entry in template.defaults.entries) {
        if (!parameters.containsKey(entry.key)) {
          parameters[entry.key] = position < positional.length
              ? positional[position++]
              : entry.value;
        }
      }
      if (position != positional.length) {
        _fail('Too many positional template arguments', base);
      }
      final bound = <String, BasValue>{};
      for (final entry in template.attrs.entries) {
        bound[entry.key] = _bind(
          entry.value,
          parameters,
          base,
          <String>{},
        );
      }
      definition = _Definition(template.type, bound, base);
    } else {
      final attrs = _block();
      final type = _typeOrNull(base.text);
      if (type != null) {
        definition = _Definition(type, attrs, base);
      } else {
        final original = objects[base.text];
        if (original == null) _fail("Unknown object '${base.text}'", base);
        definition = _Definition(
          original.type,
          {...original.attrs, ...attrs},
          base,
        );
      }
    }
    objects[name] = definition;
    return name;
  }

  BasValue _bind(
    BasValue value,
    Map<String, BasValue> parameters,
    BasToken location,
    Set<String> visiting,
  ) {
    switch (value) {
      case BasReference():
        final bound = parameters[value.name];
        if (bound == null) {
          _fail("Unknown template parameter '${value.name}'", location);
        }
        if (!visiting.add(value.name)) {
          _fail("Cyclic template parameter '${value.name}'", location);
        }
        final result = _bind(bound, parameters, location, visiting);
        visiting.remove(value.name);
        return result;
      case BasObject():
        return BasObject(
          value.type,
          {
            for (final entry in value.attributes.entries)
              entry.key: _bind(entry.value, parameters, location, visiting),
          },
        );
      case BasArray():
        return BasArray(
          [
            for (final item in value.values)
              _bind(item, parameters, location, visiting),
          ],
        );
      default:
        return value;
    }
  }

  _SetNode _setExpression() {
    final location = token;
    final children = <_SetNode>[_setAtom()];
    while (_accept('then')) {
      children.add(_setAtom());
    }
    return children.length == 1
        ? children.first
        : _SetGroup(children: children, serial: true, location: location);
  }

  _SetNode _setAtom() {
    final groupLocation = token;
    if (_accept('{')) {
      final children = <_SetNode>[];
      while (token.text != '}') {
        if (token.kind == BasTokenKind.end) {
          _fail('Unterminated parallel group');
        }
        children.add(_setExpression());
      }
      _expect('}');
      if (children.isEmpty) _fail('An animation group cannot be empty');
      return _SetGroup(
        children: children,
        serial: false,
        location: groupLocation,
      );
    }
    _expect('set');
    final target = _accept('(')
        ? _objectExpression().also((_) => _expect(')'))
        : _id().text;
    final definition = objects[target];
    if (definition == null) _fail("Unknown set object '$target'");
    final location = token;
    final attrs = _block();
    final durationToken = token;
    if (token.kind != BasTokenKind.time) _fail('Set requires a time duration');
    _advance();
    final duration = _time(_decodeTime(durationToken), durationToken);
    var easing = 'linear';
    if (_accept(',')) {
      if (token.kind != BasTokenKind.string) _fail('Expected easing string');
      easing = token.text;
      if (!timingOnly) _validateEasing(easing, token);
      _advance();
    }
    if (timingOnly) {
      return _SetUnit(
        target: target,
        attrs: const {},
        duration: duration,
        easing: 'linear',
        order: order++,
        location: durationToken,
      );
    }
    final properties = <String, BasValue>{};
    for (final entry in attrs.entries) {
      if (BasScriptParser.mutableProperties(definition.type)
          .contains(entry.key)) {
        properties[entry.key] = entry.value;
      }
    }
    for (final value in properties.values) {
      if (value is BasArray) {
        if (value.values.length != 2 || value.values[1] is! BasText) {
          _fail('Property easing requires [value, "easing"]', location);
        }
        _validateEasing((value.values[1] as BasText).value, location);
      }
    }
    _validateProperties(properties, location, animation: true);
    return _SetUnit(
      target: target,
      attrs: properties,
      duration: duration,
      easing: easing,
      order: order++,
      location: durationToken,
    );
  }

  void _flatten(
    _SetNode node,
    int start,
    int group,
    List<BasTransition> result,
  ) {
    switch (node) {
      case _SetUnit():
        result.add(
          BasTransition(
            elementName: node.target,
            properties: node.attrs,
            startTimeMs: start,
            durationMs: node.duration,
            easing: node.easing,
            order: node.order,
            group: group,
          ),
        );
        break;
      case _SetGroup():
        var next = start;
        for (final child in node.children) {
          _flatten(child, next, group, result);
          if (node.serial) {
            next = _checkedAdd(next, child.duration, node.location);
          }
        }
        break;
    }
  }

  Map<String, BasValue> _block() {
    _expect('{');
    return _attributes('}');
  }

  Map<String, BasValue> _attributes(String close, {bool retainAll = false}) {
    final result = <String, BasValue>{};
    while (!_accept(close)) {
      final key = _id();
      _expect('=');
      final parsed = _value(true);
      if (!timingOnly || retainAll || key.text == 'duration') {
        result[key.text] = parsed;
      }
      _accept(';');
    }
    return result;
  }

  BasValue _value(bool allowReference) {
    final current = token;
    switch (current.kind) {
      case BasTokenKind.string:
        _advance();
        return BasText(current.text);
      case BasTokenKind.time:
        _advance();
        return _decodeTime(current);
      case BasTokenKind.hex:
        _advance();
        final number = int.tryParse(current.text.substring(2), radix: 16);
        if (number == null) _fail('Hexadecimal number is too large', current);
        return BasNumber(number.toDouble());
      case BasTokenKind.number:
        return _number(1);
      case BasTokenKind.id:
        if (BasScriptParser.reservedWords.contains(current.text)) {
          _fail('Reserved word is not a value', current);
        }
        _advance();
        if (token.text == '{') {
          return BasObject(current.text, _block());
        }
        if (allowReference) return BasReference(current.text);
        _fail('Arguments require a literal or aggregate value', current);
      case BasTokenKind.symbol:
        switch (current.text) {
          case '+':
          case '-':
            _advance();
            if (token.kind != BasTokenKind.number) {
              _fail('Only decimal numbers may have a sign');
            }
            return _number(current.text == '-' ? -1 : 1);
          case '[':
            _advance();
            final items = <BasValue>[];
            if (!_accept(']')) {
              final first = _value(false);
              if (first is BasArray || first is BasObject) {
                _fail('First array item must be a primitive', current);
              }
              items.add(first);
              while (_accept(',')) {
                final item = _value(true);
                if (item is BasArray || item is BasObject) {
                  _fail(
                    'Array items must be primitive values or identifiers',
                    current,
                  );
                }
                items.add(item);
              }
              _expect(']');
            }
            return BasArray(items);
          default:
            _fail('Expected BAS value');
        }
      default:
        _fail('Expected BAS value');
    }
  }

  BasValue _number(double sign) {
    final location = token;
    final parsed = double.tryParse(location.text);
    if (parsed == null || !parsed.isFinite) {
      _fail('Number is not finite', location);
    }
    _advance();
    return BasNumber(
      parsed * sign,
      _accept('%') ? BasUnit.percent : BasUnit.number,
    );
  }

  BasNumber _decodeTime(BasToken location) {
    var total = 0.0;
    for (final match in BasScriptParser.timeComponents.allMatches(
      location.text,
    )) {
      final factor = switch (match.group(2)) {
        'h' => 3600000.0,
        'm' => 60000.0,
        's' => 1000.0,
        _ => 1.0,
      };
      total += double.parse(match.group(1)!) * factor;
    }
    if (!total.isFinite || total >= 9223372036854775807) {
      _fail('Time is too large', location);
    }
    return BasNumber(total, BasUnit.time);
  }

  int _time(BasValue value, BasToken location) {
    if (value is! BasNumber ||
        value.unit != BasUnit.time ||
        value.value < 0 ||
        value.value >= 9223372036854775807) {
      _fail('Expected nonnegative time', location);
    }
    return value.value.toInt();
  }

  String _string(BasValue value, BasToken location) {
    if (value is BasText) return value.value;
    if (value is BasReference) return value.name;
    _fail('Expected text or name', location);
  }

  BasTarget _target(BasValue value, BasToken location) {
    if (value is! BasObject) {
      _fail('Target must be seek, av or bangumi object', location);
    }
    final attrs = value.attributes;
    int? identifier(String key) {
      final field = attrs[key];
      if (field == null) return null;
      if (field is! BasNumber ||
          field.unit != BasUnit.number ||
          field.value < 0 ||
          field.value >= 9223372036854775807 ||
          field.value % 1 != 0) {
        _fail('Target $key must be a nonnegative integer', location);
      }
      return field.value.toInt();
    }

    final time = attrs['time'] == null ? 0 : _time(attrs['time']!, location);
    switch (value.type) {
      case 'seek':
        return BasSeekTarget(time);
      case 'av':
        final aid = identifier('av');
        final bvid = attrs['bvid'] == null
            ? null
            : _string(attrs['bvid']!, location);
        if (aid == null && (bvid == null || bvid.trim().isEmpty)) {
          _fail('Video target requires av or bvid', location);
        }
        final page = identifier('page') ?? 1;
        if (page < 1 || page > 2147483647) {
          _fail('Invalid video page', location);
        }
        return BasVideoTarget(aid: aid, bvid: bvid, page: page, timeMs: time);
      case 'bangumi':
        final season = identifier('seasonId');
        final episode = identifier('episodeId');
        if (season == null && episode == null) {
          _fail('Bangumi target requires seasonId or episodeId', location);
        }
        return BasBangumiTarget(
          seasonId: season,
          episodeId: episode,
          timeMs: time,
        );
      default:
        _fail("Unknown target type '${value.type}'", location);
    }
  }

  void _checkParents(List<BasElement> elements) {
    final byName = {for (final e in elements) e.name: e};
    final checked = <String>{};
    final visiting = <String>{};
    void visit(BasElement element) {
      if (checked.contains(element.name)) return;
      if (!visiting.add(element.name)) {
        _fail("Cyclic parent '${element.name}'", objects[element.name]!.token);
      }
      final parent = element.parentName == null
          ? null
          : byName[element.parentName];
      if (parent != null) visit(parent);
      visiting.remove(element.name);
      checked.add(element.name);
    }

    for (final element in elements) {
      _validateProperties(
        element.attributes,
        objects[element.name]!.token,
        animation: false,
        supported: BasScriptParser.definitionProperties[element.type],
      );
      visit(element);
    }
  }

  void _validateProperties(
    Map<String, BasValue> attrs,
    BasToken location, {
    required bool animation,
    Set<String>? supported,
  }) {
    for (final entry in attrs.entries) {
      if (supported != null && !supported.contains(entry.key)) continue;
      final value = animation && entry.value is BasArray
          ? (entry.value as BasArray).values.first
          : entry.value;
      if (BasScriptParser.textKeys.contains(entry.key) &&
          value is! BasText &&
          value is! BasReference) {
        _fail('${entry.key} must be text', location);
      }
      if (BasScriptParser.numericKeys.contains(entry.key) &&
          (value is! BasNumber || value.unit == BasUnit.time)) {
        _fail('${entry.key} must be numeric or a percentage', location);
      }
    }
  }

  void _validateEasing(String value, BasToken location) {
    try {
      BasEasings.parse(value);
    } on FormatException catch (e) {
      _fail(e.message, location);
    }
  }

  BasElementType _elementType(BasToken location) =>
      _typeOrNull(location.text) ??
      _fail("Unknown element type '${location.text}'", location);

  BasElementType? _typeOrNull(String name) => switch (name) {
    'text' => BasElementType.text,
    'button' => BasElementType.button,
    'path' => BasElementType.path,
    _ => null,
  };

  BasToken _id() {
    if (token.kind != BasTokenKind.id ||
        BasScriptParser.reservedWords.contains(token.text)) {
      _fail('Expected identifier');
    }
    final result = token;
    _advance();
    return result;
  }

  void _advance() {
    token = following;
    following = lexer.next();
  }

  bool _accept(String text) {
    if (token.text == text && token.kind != BasTokenKind.string) {
      _advance();
      return true;
    }
    return false;
  }

  void _expect(String text) {
    if (!_accept(text)) _fail("Expected '$text'");
  }

  Never _fail(String message, [BasToken? location]) => throw BasParseException(
    message,
    (location ?? token).line,
    (location ?? token).column,
  );

  static int _checkedAdd(int a, int b, BasToken location) {
    if (9223372036854775807 - a < b) {
      throw BasParseException(
        'Animation duration overflow',
        location.line,
        location.column,
      );
    }
    return a + b;
  }
}

extension _Also<T> on T {
  T also(void Function(T value) action) {
    action(this);
    return this;
  }
}
