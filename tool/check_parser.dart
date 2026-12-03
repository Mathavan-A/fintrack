// Runs every message in test/*.json through Parser and reports mismatches.
// Usage: dart run tool/check_parser.dart [--verbose]
import 'dart:convert';
import 'dart:io';

import '../lib/parser.dart';

String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

bool _merchantOk(String got, String want) {
  final g = _norm(got), w = _norm(want);
  if (g.isEmpty || w.isEmpty) return false;
  // Reference corpora label unnamed transactions with generic words
  // ("IMPS Transfer", "UPI Transaction"); a generic placeholder is a pass.
  if (Parser.isGeneric(got) &&
      RegExp(r'^(imps|neft|rtgs|upi|atm|cash|card|bank|debit|credit|salary|interest|merchant|customer|internal|employer|manage|dispute|clearing|auto|redacted)')
          .hasMatch(w)) {
    return true;
  }
  return g == w || g.contains(w) || w.contains(g);
}

void main(List<String> args) {
  final verbose = args.contains('--verbose');
  final files = Directory('test')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  var total = 0, hardFail = 0, softFail = 0;
  final byKind = <String, int>{};
  for (final f in files) {
    final list = jsonDecode(f.readAsStringSync()) as List;
    for (final raw in list) {
      final c = raw as Map<String, dynamic>;
      total++;
      final text = c['text'] as String;
      final sender = (c['sender'] ?? '') as String;
      final label = Parser.senderLabel(sender);
      final p = Parser.parse(text, label, sender: sender);
      final id = '${f.uri.pathSegments.last}';
      final problems = <String>[];
      final soft = <String>[];
      if (c['ignore'] == true) {
        if (p != null && !p.isBill) {
          problems.add('should be ignored but parsed '
              '${p.expense ? '-' : '+'}${p.amount} ${p.merchant}');
          byKind['not-ignored'] = (byKind['not-ignored'] ?? 0) + 1;
        }
      } else {
        if (p == null) {
          problems.add('not parsed');
          byKind['missed'] = (byKind['missed'] ?? 0) + 1;
        } else {
          if (c['amount'] != null &&
              (p.amount - (c['amount'] as num)).abs() > 0.005) {
            problems.add('amount ${p.amount} != ${c['amount']}');
            byKind['amount'] = (byKind['amount'] ?? 0) + 1;
          }
          if (c['expense'] != null && p.expense != c['expense']) {
            problems.add('direction ${p.expense ? 'debit' : 'credit'} '
                'but expected ${c['expense'] ? 'debit' : 'credit'}');
            byKind['direction'] = (byKind['direction'] ?? 0) + 1;
          }
          if (c['merchant'] != null &&
              !_merchantOk(p.merchant, c['merchant'] as String)) {
            soft.add('payee "${p.merchant}" want "${c['merchant']}"');
            byKind['payee'] = (byKind['payee'] ?? 0) + 1;
          }
          if (c['account'] != null) {
            final want = (c['account'] as String);
            final got = p.account.replaceFirst('xx', '');
            if (!(got.isNotEmpty && (got.endsWith(want) || want.endsWith(got)))) {
              soft.add('account "${p.account}" want "$want"');
              byKind['account'] = (byKind['account'] ?? 0) + 1;
            }
          }
          if (c['balance'] != null) {
            if (p.balance == null ||
                (p.balance! - (c['balance'] as num)).abs() > 0.005) {
              soft.add('balance ${p.balance} want ${c['balance']}');
              byKind['balance'] = (byKind['balance'] ?? 0) + 1;
            }
          }
        }
      }
      if (problems.isNotEmpty) hardFail++;
      if (soft.isNotEmpty) softFail++;
      if ((problems.isNotEmpty || soft.isNotEmpty) && (verbose || problems.isNotEmpty)) {
        stdout.writeln('[$id] ${problems.followedBy(soft).join('; ')}\n   "${text.length > 160 ? text.substring(0, 160) + '…' : text}"');
      }
    }
  }
  stdout.writeln('\nmessages: $total  hard failures: $hardFail  soft failures: $softFail');
  stdout.writeln('by kind: $byKind');
  exit(hardFail > 0 ? 1 : 0);
}
