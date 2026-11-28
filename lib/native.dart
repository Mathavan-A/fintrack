import 'package:flutter/services.dart';

import 'db.dart';
import 'parser.dart';

/// Bridge to the Kotlin side (SMS inbox, SMS receiver queue, notification queue).
class Native {
  static const MethodChannel _ch = MethodChannel('fintrack/native');

  static Future<Map<String, bool>> status() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('status');
      return {'sms': r?['sms'] == true, 'notif': r?['notif'] == true};
    } catch (_) {
      return {'sms': false, 'notif': false};
    }
  }

  static Future<bool> requestSms() async {
    try {
      return (await _ch.invokeMethod<bool>('requestSms')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> _list(String method,
      [Map<String, dynamic>? args]) async {
    try {
      final r = await _ch.invokeListMethod<dynamic>(method, args);
      if (r == null) return [];
      return r
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(growable: false);
    } catch (_) {
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> drain() => _list('drainPending');

  static Future<List<Map<String, dynamic>>> readInbox(int sinceMs) =>
      _list('readInbox', {'since': sinceMs});

  static Future<void> openNotifAccess() async {
    try {
      await _ch.invokeMethod('openNotifAccess');
    } catch (_) {}
  }

  static Future<void> openAppSettings() async {
    try {
      await _ch.invokeMethod('openAppSettings');
    } catch (_) {}
  }
}

/// Pulls new SMS / notifications from the native side, parses and stores them.
class Sync {
  static bool _busy = false;

  /// Returns the number of new items stored.
  /// Pass [importDays] > 0 to import old SMS from the inbox.
  static Future<int> run({int importDays = 0}) async {
    if (_busy) return 0;
    _busy = true;
    int added = 0;
    try {
      final smsOn = (await Db.getKv('smsOn')) != '0';
      final notifOn = (await Db.getKv('notifOn')) != '0';

      for (final m in await Native.drain()) {
        added += await _ingest(m, smsOn, notifOn);
      }

      if (smsOn && (await Native.status())['sms'] == true) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final last = int.tryParse(await Db.getKv('smsSince') ?? '');
        int? since;
        if (importDays > 0) {
          since = now - importDays * 86400000;
        } else if (last != null) {
          since = last;
        }
        if (since != null) {
          for (final m in await Native.readInbox(since)) {
            added += await _ingest(m, smsOn, notifOn);
          }
          await Db.setKv('smsSince', '${now - 60000}');
        }
      }
    } catch (_) {
      // Never crash the UI because of a bad message.
    } finally {
      _busy = false;
    }
    if (added > 0) Db.bump();
    return added;
  }

  static Future<int> _ingest(
      Map<String, dynamic> m, bool smsOn, bool notifOn) async {
    final src = (m['src'] as String?) ?? 'sms';
    if (src == 'sms' && !smsOn) return 0;
    if (src == 'notif' && !notifOn) return 0;
    final body = (m['body'] as String?) ?? '';
    final sender = (m['sender'] as String?) ?? '';
    final ts = (m['ts'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    final label =
        src == 'notif' ? Parser.appLabel(sender) : Parser.senderLabel(sender);
    final p = Parser.parse(body, label);
    if (p == null) return 0;

    final hash = src == 'sms'
        ? 'sms|${fnv('$sender|$body')}'
        : 'n|${fnv('$sender|$body|${ts ~/ 60000}')}';

    if (p.isBill) {
      final due = p.dueTs ?? (ts + 5 * 86400000);
      final ok = await Db.addBill(
        Bill(
            name: p.merchant,
            amount: p.amount,
            due: due,
            source: src,
            hash: hash),
        notify: false,
      );
      return ok ? 1 : 0;
    }

    var cat = p.category;
    final rule = await Db.ruleFor(p.merchant.toLowerCase());
    if (rule != null) cat = rule;

    final ok = await Db.addTxn(
      Txn(
        amount: p.amount,
        expense: p.expense,
        merchant: p.merchant,
        category: cat,
        ts: ts,
        source: src,
        account: p.account,
        note: '',
        hash: hash,
      ),
      dedupe: true,
      notify: false,
    );
    return ok ? 1 : 0;
  }
}
