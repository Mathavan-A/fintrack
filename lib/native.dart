import 'dart:convert';
import 'package:flutter/services.dart';

import 'db.dart';
import 'parser.dart';
import 'transfers.dart';

/// Bridge to the Kotlin side (SMS inbox, queues, reminders).
class Native {
  static const MethodChannel _ch = MethodChannel('fintrack/native');

  static Future<Map<String, bool>> status() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('status');
      return {
        'sms': r?['sms'] == true,
        'notif': r?['notif'] == true,
        'post': r?['post'] == true,
      };
    } catch (_) {
      return {'sms': false, 'notif': false, 'post': false};
    }
  }

  static Future<bool> requestSms() async {
    try {
      return (await _ch.invokeMethod<bool>('requestSms')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestNotifPermission() async {
    try {
      return (await _ch.invokeMethod<bool>('requestNotifPermission')) ?? false;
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

  /// [json] is a JSON array of {id, ts, title, body}.
  static Future<void> scheduleReminders(String json) async {
    try {
      await _ch.invokeMethod('scheduleReminders', {'json': json});
    } catch (_) {}
  }

  /// Weekly summary + cash-withdrawal prompt switches for the Android side.
  static Future<void> setFlags(
      {required bool weeklyOn, required int hour, required bool cashPrompt}) async {
    try {
      await _ch.invokeMethod('setFlags',
          {'weeklyOn': weeklyOn, 'hour': hour, 'cashPrompt': cashPrompt});
    } catch (_) {}
  }

  /// Set when the user tapped a FinTrack notification, e.g. "addCash|5000".
  static Future<String?> takeAction() async {
    try {
      return await _ch.invokeMethod<String>('takeAction');
    } catch (_) {
      return null;
    }
  }

  static Future<void> testReminder() async {
    try {
      await _ch.invokeMethod('testReminder');
    } catch (_) {}
  }
}

/// Pulls new SMS / notifications from the native side, parses and stores them.
class Sync {
  static bool _busy = false;
  static final List<Map<String, String>> _log = [];

  /// Last captured messages with what the parser made of them (for the Message log screen).
  static Future<List<Map<String, dynamic>>> messageLog() async {
    try {
      final raw = await Db.getKv('rawlog');
      if (raw == null) return [];
      return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveLog() async {
    if (_log.isEmpty) return;
    final old = await messageLog();
    final all = [..._log.reversed, ...old].take(40).toList();
    _log.clear();
    await Db.setKv('rawlog', jsonEncode(all));
  }

  /// Returns the number of new items stored.
  /// Pass [importDays] > 0 to import old SMS from the inbox.
  static Future<int> run({int importDays = 0}) async {
    if (_busy) return 0;
    _busy = true;
    int added = 0;
    try {
      final smsOn = (await Db.getKv('smsOn')) != '0';
      final notifOn = (await Db.getKv('notifOn')) != '0';
      final names = Transfers.parseNames(await Db.getKv('selfNames'));

      for (final m in await Native.drain()) {
        added += await _ingest(m, smsOn, notifOn, names);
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
            added += await _ingest(m, smsOn, notifOn, names);
          }
          await Db.setKv('smsSince', '${now - 60000}');
        }
      }
      if (added > 0) await Transfers.pair();
      await _saveLog();
    } catch (_) {
      // Never crash the UI because of a bad message.
    } finally {
      _busy = false;
    }
    if (added > 0) Db.bump();
    return added;
  }

  static Future<int> _ingest(Map<String, dynamic> m, bool smsOn, bool notifOn,
      List<String> names) async {
    final src = (m['src'] as String?) ?? 'sms';
    if (src == 'sms' && !smsOn) return 0;
    if (src == 'notif' && !notifOn) return 0;
    final body = (m['body'] as String?) ?? '';
    final sender = (m['sender'] as String?) ?? '';
    final ts = (m['ts'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    final label =
        src == 'notif' ? Parser.appLabel(sender) : Parser.senderLabel(sender);
    final p = Parser.parse(body, label, sender: sender);
    _log.add({
      'src': src,
      'from': label,
      'body': body,
      'ts': '$ts',
      'result': p == null
          ? 'Ignored (not a payment)'
          : '${p.expense ? 'Paid' : 'Received'} ₹${p.amount} · ${p.merchant} · ${p.category}',
    });
    if (_log.length > 60) _log.removeAt(0);
    if (p == null) return 0;

    // Bank + last digits, e.g. "IOB xx4702". Only SMS carry a reliable bank.
    final bank = src == 'sms' ? Parser.bankName(sender) : '';
    final digits = p.account.replaceFirst('xx', '');
    String accLabel;
    if (bank.isEmpty) {
      accLabel = p.account;
    } else {
      accLabel = await Db.resolveAccount(bank, digits);
    }
    if (src == 'sms' && digits.isNotEmpty && bank.isNotEmpty && !p.isBill) {
      final k = accLabel;
      final l4 = k.contains(' xx') ? k.split(' xx').last : digits;
      await Db.upsertAccount(
        key: k,
        name: bank,
        kind: p.kind,
        last4: l4,
        balance: p.balance,
        isLimit: p.balanceIsLimit,
        ts: ts,
      );
    } else if (src == 'sms' && digits.isNotEmpty && bank.isEmpty && !p.isBill) {
      await Db.upsertAccount(
        key: accLabel,
        name: label,
        kind: p.kind,
        last4: digits,
        balance: p.balance,
        isLimit: p.balanceIsLimit,
        ts: ts,
      );
    }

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
            hash: hash,
            rcvd: ts),
        notify: false,
      );
      return ok ? 1 : 0;
    }

    var cat = p.category;
    final rule = await Db.ruleFor(p.merchant.toLowerCase());
    if (rule != null) cat = rule;
    if (Transfers.matchesName(p.merchant, names)) cat = selfCat;

    final ok = await Db.addTxn(
      Txn(
        amount: p.amount,
        expense: p.expense,
        merchant: p.merchant,
        category: cat,
        ts: ts,
        source: src,
        account: accLabel,
        note: '',
        hash: hash,
      ),
      dedupe: true,
      notify: false,
    );
    return ok ? 1 : 0;
  }
}
