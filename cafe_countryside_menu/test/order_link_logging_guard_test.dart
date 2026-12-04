// phase25-pre C step 8 (03 Z10, 01 section 9): in the order link code no catch
// is silent, and no link id, customer name or raw exception reaches a log call.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Found by name, so a new order link file is covered without editing this test.
List<File> _files() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => RegExp(r'(order_link|my_order)[a-z_]*\.dart$').hasMatch(f.path.replaceAll(r'\', '/')))
    .toList();

/// The text from [open] to its matching bracket.
String _balanced(String s, int open, String o, String c) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    if (s[i] == o) depth++;
    if (s[i] == c && --depth == 0) return s.substring(open, i + 1);
  }
  fail('unbalanced $o at $open');
}

/// Already logged where they are thrown (the repository tests prove it).
final _handled = RegExp(r'^on Link(Failure|Ended|Offline|Unexpected)\b');

void main() {
  test('the order link files are found', () {
    expect(_files().length, greaterThanOrEqualTo(7), reason: _files().map((f) => f.path).join(', '));
  });

  test('order_link_logging_guard_test: every catch logs (or passes the failure on)', () {
    var seen = 0;
    for (final file in _files()) {
      final code = file.readAsStringSync();
      for (final m in RegExp(r'(on [A-Z]\w*(\.\w+)?\s+)?catch\s*\([^)]*\)\s*\{|\bon [A-Z]\w*(\.\w+)?\s*\{|\.catchError\(').allMatches(code)) {
        // `class X extends Y on Z {` is not a catch.
        if (code.substring(0, m.start).trimRight().endsWith('extension')) continue;
        if (_handled.hasMatch(m[0]!)) continue;
        final body = _balanced(code, m.end - 1, m[0]!.endsWith('(') ? '(' : '{', m[0]!.endsWith('(') ? ')' : '}');
        seen++;
        expect(RegExp(r'logClient(Warn|Error)\(|\b_warn\(|\b_error\(|\brethrow\b').hasMatch(body), isTrue,
            reason: '${file.path}: silent catch "${m[0]}"');
      }
    }
    expect(seen, greaterThanOrEqualTo(8), reason: 'the scan found fewer catches than the code has');
  });

  test('the status page link lookup only swallows failures the repository logged', () {
    final code = File('lib/features/order/presentation/order_status_page.dart').readAsStringSync();
    final lookup = _balanced(code, code.indexOf('{', code.indexOf('Future<void> _readOrderLink(String linkId, {required bool retry})') + 60), '{', '}');
    expect(RegExp(r'catch').hasMatch(lookup), isFalse);
    expect(lookup, contains('on LinkFailure {'));
  });

  test('no log call carries a link id, a customer detail or a raw exception', () {
    for (final file in _files()) {
      final code = file.readAsStringSync();
      for (final m in RegExp(r'logClient(Warn|Error)\(').allMatches(code)) {
        final call = _balanced(code, m.end - 1, '(', ')');
        final unmasked = call.replaceAll(RegExp(r'maskLinkId(sIn)?\([^()]*\)'), '').replaceAll(RegExp(r'maskLinkIdsIn\('), '');
        final where = '${file.path}: $call';
        if (!call.contains('maskLinkIdsIn(')) {
          expect(unmasked, isNot(matches(RegExp(r'\$\{?linkId'))), reason: where);
        }
        expect(call, isNot(matches(RegExp(r'customerName|customerPhone|firstName|tableNumber'))), reason: where);
        expect(call, isNot(matches(RegExp(r'^\([^,]+,\s*e\s*[,)]'))), reason: 'raw exception: $where');
        expect(call, isNot(contains(r'$e ')), reason: where);
      }
    }
  });
}
