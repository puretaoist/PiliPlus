import 'package:PiliPlus/utils/comment_text_decoder.dart';

void expect(String actual, String expected, String message) {
  if (actual != expected) {
    throw StateError('$message: expected "$expected", got "$actual"');
  }
}

void main() {
  expect(decodeCommentText('A &amp; B'), 'A & B', 'named entity');
  expect(decodeCommentText('&lt;tag&gt;'), '<tag>', 'lt/g t entities');
  expect(decodeCommentText('&#x1F600;'), '😀', 'hex code point');
  expect(decodeCommentText('&#128077;'), '👍', 'decimal code point');
  expect(decodeCommentText('&unknown; &lt'), '&unknown; &lt', 'keep invalid');
  expect(
    decodeCommentText('&#0; &#xD800;'),
    '&#0; &#xD800;',
    'keep invalid code point',
  );
  expect(decodeCommentText('&amp;lt;'), '&lt;', 'decode only one layer');
  expect(
    decodeCommentText('<b>&amp;</b>'),
    '<b>&</b>',
    'do not parse tags',
  );
  print('PASS comment_text_decoder');
}
