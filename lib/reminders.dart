import 'dart:convert';

import 'db.dart';
import 'native.dart';
import 'util.dart';

/// Builds the list of upcoming reminder notifications (bills + subscriptions)
/// and hands it to the Android side, which schedules the alarms.
class Reminders {
  static Future<void> sync() async {
    try {
      final hour0 = int.tryParse(await Db.getKv('remindHour') ?? '') ?? 9;
      await Native.setFlags(
        weeklyOn: (await Db.getKv('weeklyOn')) != '0',
        hour: hour0,
        cashPrompt: (await Db.getKv('cashPrompt')) != '0',
      );
      if ((await Db.getKv('remindOn')) == '0') {
        await Native.scheduleReminders('[]');
        return;
      }
      final lead = int.tryParse(await Db.getKv('leadDays') ?? '') ?? 1;
      final hour = int.tryParse(await Db.getKv('remindHour') ?? '') ?? 9;
      final now = DateTime.now();
      final items = <Map<String, Object>>[];

      void add(int id, DateTime when, String title, String body) {
        if (when.isAfter(now)) {
          items.add({
            'id': id,
            'ts': when.millisecondsSinceEpoch,
            'title': title,
            'body': body,
          });
        }
      }

      String amt(double a) => a > 0 ? ' • ${money(a)}' : '';

      for (final b in await Db.bills()) {
        if (b.paid || b.hidden || !b.remind || b.id == null) continue;
        final d = DateTime.fromMillisecondsSinceEpoch(b.due);
        final day = DateTime(d.year, d.month, d.day, hour);
        final base = 100000 + b.id! * 3;
        add(base, day, 'Bill due today', '${b.name}${amt(b.amount)}');
        if (lead > 0) {
          add(base + 1, day.subtract(Duration(days: lead)),
              'Bill due ${lead == 1 ? 'tomorrow' : 'in $lead days'}',
              '${b.name}${amt(b.amount)}');
        }
      }

      for (final s in await Db.subs()) {
        if (!s.active || !s.remind || s.id == null) continue;
        for (var m = 0; m < 12; m++) {
          final last = DateTime(now.year, now.month + m + 1, 0).day;
          final dayOfMonth = s.day > last ? last : s.day;
          final day = DateTime(now.year, now.month + m, dayOfMonth, hour);
          final base = 1000000 + s.id! * 100 + m * 2;
          add(base, day, '${s.name} renews today', 'Payment${amt(s.amount)}');
          if (lead > 0) {
            add(
                base + 1,
                day.subtract(Duration(days: lead)),
                '${s.name} renews ${lead == 1 ? 'tomorrow' : 'in $lead days'}',
                'Payment${amt(s.amount)}');
          }
        }
      }

      items.sort((a, b) => (a['ts'] as int).compareTo(b['ts'] as int));
      final capped = items.take(150).toList();
      await Native.scheduleReminders(jsonEncode(capped));
    } catch (_) {
      // Reminders are best-effort.
    }
  }
}
