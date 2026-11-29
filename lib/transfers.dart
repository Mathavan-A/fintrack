import 'db.dart';

/// Detects money moved between your own accounts so it is not counted twice
/// (once as spending from account A and once as income into account B).
class Transfers {
  static const int windowMs = 30 * 60 * 1000;

  /// Pairs a debit and a credit of the same amount that happened within
  /// 30 minutes of each other on different accounts. Returns pairs found.
  static Future<int> pair() async {
    final all = await Db.allTxns();
    final byAmount = <int, List<Txn>>{};
    for (final t in all) {
      if (t.category == selfCat) continue;
      byAmount.putIfAbsent((t.amount * 100).round(), () => []).add(t);
    }

    final changed = <Txn>[];
    var pairs = 0;
    for (final list in byAmount.values) {
      final debits = list.where((t) => t.expense).toList();
      final credits = list.where((t) => !t.expense).toList();
      if (debits.isEmpty || credits.isEmpty) continue;
      final used = <int>{};
      for (final e in debits) {
        Txn? best;
        var bestDiff = windowMs + 1;
        for (final c in credits) {
          if (c.id == null || used.contains(c.id)) continue;
          final diff = (c.ts - e.ts).abs();
          if (diff > windowMs || diff >= bestDiff) continue;
          if (e.account.isNotEmpty &&
              c.account.isNotEmpty &&
              e.account == c.account) {
            continue;
          }
          best = c;
          bestDiff = diff;
        }
        if (best != null) {
          used.add(best.id!);
          e.category = selfCat;
          best.category = selfCat;
          changed.add(e);
          changed.add(best);
          pairs++;
        }
      }
    }
    for (final t in changed) {
      await Db.updateTxn(t, notify: false);
    }
    if (pairs > 0) Db.bump();
    return pairs;
  }

  static List<String> parseNames(String? raw) {
    return (raw ?? '')
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.length >= 3)
        .toList();
  }

  static bool matchesName(String merchant, List<String> names) {
    final m = merchant.toLowerCase();
    return names.any((n) => m.contains(n));
  }

  /// Marks existing transactions that mention one of your own names.
  static Future<int> applyNames() async {
    final names = parseNames(await Db.getKv('selfNames'));
    if (names.isEmpty) return 0;
    final all = await Db.allTxns();
    var n = 0;
    for (final t in all) {
      if (t.category != selfCat && matchesName(t.merchant, names)) {
        t.category = selfCat;
        await Db.updateTxn(t, notify: false);
        n++;
      }
    }
    if (n > 0) Db.bump();
    return n;
  }
}
