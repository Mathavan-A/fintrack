import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'db.dart';

// ------------------------------------------------------------------ settings

/// When on, every amount in the app is shown as dots.
final ValueNotifier<bool> hideAmounts = ValueNotifier<bool>(false);
final ValueNotifier<ThemeMode> themeNotifier =
    ValueNotifier<ThemeMode>(ThemeMode.light);
final ValueNotifier<bool> onboardedNotifier = ValueNotifier<bool>(true);

// ---------------------------------------------------------------- formatting

final NumberFormat _f0 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final NumberFormat _f2 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

String money(double v) {
  if (hideAmounts.value) return '₹ ••••';
  return (v - v.roundToDouble()).abs() < 0.005 ? _f0.format(v) : _f2.format(v);
}

/// Short form for chart labels: 12500 -> 13K.
String kfmt(double v) {
  if (hideAmounts.value) return '•••';
  if (v >= 1000) return '${(v / 1000).round()}K';
  return v.round().toString();
}

String dateStr(int ts) =>
    DateFormat('d MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(ts));

String shortDate(int ts) =>
    DateFormat('d MMM').format(DateTime.fromMillisecondsSinceEpoch(ts));

String dateTimeStr(int ts) => DateFormat('d MMM yyyy, h:mm a')
    .format(DateTime.fromMillisecondsSinceEpoch(ts));

String monthStr(DateTime d) => DateFormat('MMMM yyyy').format(d);

String monthShort(DateTime d) => DateFormat('MMM').format(d).toUpperCase();

String dayLabel(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return DateFormat('EEE, d MMM yyyy').format(d);
}

/// "Today, 2:37 pm" / "Yesterday" / "12 Nov 2026"
String asOn(int ts) {
  if (ts <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  final t = DateFormat('h:mm a').format(d).toLowerCase();
  if (diff == 0) return 'Today, $t';
  if (diff == 1) return 'Yesterday, $t';
  return DateFormat('d MMM yyyy').format(d);
}

// ---------------------------------------------------------------- categories

class Cat {
  final String name;
  final IconData icon;
  final Color color;
  final bool counted;
  final bool custom;
  const Cat(this.name, this.icon, this.color,
      {this.counted = true, this.custom = false});
}

const List<Cat> builtInCats = [
  Cat('Food & Dining', Icons.restaurant, Color(0xFFEF6C00)),
  Cat('Groceries', Icons.shopping_basket, Color(0xFF7CB342)),
  Cat('Transport', Icons.directions_car, Color(0xFF1E88E5)),
  Cat('Shopping', Icons.shopping_bag, Color(0xFFD81B60)),
  Cat('Bills & Utilities', Icons.receipt_long, Color(0xFF6D4C41)),
  Cat('Entertainment', Icons.movie, Color(0xFF8E24AA)),
  Cat('Health', Icons.local_hospital, Color(0xFFE53935)),
  Cat('Fuel', Icons.local_gas_station, Color(0xFFB8860B)),
  Cat('Gadgets', Icons.smartphone, Color(0xFF3F51B5)),
  Cat('Grooming', Icons.spa, Color(0xFFEC407A)),
  Cat('Household', Icons.kitchen, Color(0xFF7E57C2)),
  Cat('Kids', Icons.child_care, Color(0xFFF06292)),
  Cat('Office', Icons.business_center, Color(0xFF0288D1)),
  Cat('Education', Icons.school, Color(0xFF3949AB)),
  Cat('Travel', Icons.flight, Color(0xFF00ACC1)),
  Cat('Rent & Home', Icons.home, Color(0xFF8D4F5F)),
  Cat('EMI & Loans', Icons.account_balance, Color(0xFF546E7A)),
  Cat('Investments', Icons.trending_up, Color(0xFF00897B)),
  Cat('Transfers', Icons.swap_horiz, Color(0xFF039BE5)),
  Cat('Cash & ATM', Icons.local_atm, Color(0xFF43A047), counted: false),
  Cat('Others', Icons.category, Color(0xFF757575)),
  Cat('Income', Icons.south_west, Color(0xFF2E7D32)),
  Cat('Refund', Icons.undo, Color(0xFF26A69A)),
  Cat(selfCat, Icons.compare_arrows, Color(0xFF90A4AE)),
];

/// Icons a custom category can use.
const Map<String, IconData> iconChoices = {
  'restaurant': Icons.restaurant,
  'cafe': Icons.local_cafe,
  'cart': Icons.shopping_cart,
  'pets': Icons.pets,
  'games': Icons.sports_esports,
  'fitness': Icons.fitness_center,
  'music': Icons.music_note,
  'gift': Icons.card_giftcard,
  'cake': Icons.cake,
  'bike': Icons.directions_bike,
  'savings': Icons.savings,
  'charity': Icons.volunteer_activism,
  'wifi': Icons.wifi,
  'phone': Icons.phone_android,
  'work': Icons.work,
  'build': Icons.build,
  'medical': Icons.medical_services,
  'flight': Icons.flight,
  'school': Icons.school,
  'home': Icons.home,
  'car': Icons.directions_car,
  'beach': Icons.beach_access,
  'camera': Icons.photo_camera,
  'star': Icons.star,
};

const List<Color> colorChoices = [
  Color(0xFFEF6C00),
  Color(0xFFD81B60),
  Color(0xFF8E24AA),
  Color(0xFF3949AB),
  Color(0xFF1E88E5),
  Color(0xFF00ACC1),
  Color(0xFF00897B),
  Color(0xFF43A047),
  Color(0xFF7CB342),
  Color(0xFFF9A825),
  Color(0xFF6D4C41),
  Color(0xFF546E7A),
];

IconData iconFor(String key) => iconChoices[key] ?? Icons.category;

String iconKeyOf(IconData icon) {
  for (final e in iconChoices.entries) {
    if (e.value == icon) return e.key;
  }
  return 'star';
}

/// Built-in categories merged with the user's settings and custom ones.
class CatRegistry {
  static List<Cat> all = builtInCats;

  static Future<void> load() async {
    try {
      final rows = await Db.catRows();
      final byName = <String, Map<String, Object?>>{
        for (final r in rows) r['name'] as String: r
      };
      final out = <Cat>[];
      for (final c in builtInCats) {
        final r = byName.remove(c.name);
        out.add(r == null
            ? c
            : Cat(c.name, c.icon, c.color,
                counted: (r['counted'] as int) == 1));
      }
      for (final r in byName.values) {
        if ((r['custom'] as int) != 1) continue;
        out.add(Cat(
          r['name'] as String,
          iconFor((r['icon'] as String?) ?? ''),
          Color(r['color'] as int),
          counted: (r['counted'] as int) == 1,
          custom: true,
        ));
      }
      all = out;
      Txn.uncounted = {
        for (final c in out)
          if (!c.counted) c.name
      };
    } catch (_) {
      all = builtInCats;
    }
  }
}

List<Cat> get allCats => CatRegistry.all;

List<Cat> get expenseCats => allCats
    .where((c) => c.name != 'Income' && c.name != 'Refund' && c.name != selfCat)
    .toList();

/// Categories offered when adding / editing a transaction.
List<Cat> editCats(bool expense) => expense
    ? [...expenseCats, catOf(selfCat)]
    : allCats
        .where((c) =>
            c.name == 'Income' || c.name == 'Refund' || c.name == selfCat)
        .toList();

Cat catOf(String name) {
  for (final c in allCats) {
    if (c.name == name) return c;
  }
  return builtInCats.firstWhere((c) => c.name == 'Others');
}

// -------------------------------------------------------------------- state

/// Mixin for pages that reload whenever the database changes.
mixin Reloader<T extends StatefulWidget> on State<T> {
  Future<void> load();

  void _onChange() {
    if (mounted) load();
  }

  @override
  void initState() {
    super.initState();
    Db.version.addListener(_onChange);
    load();
  }

  @override
  void dispose() {
    Db.version.removeListener(_onChange);
    super.dispose();
  }
}

void snack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

Future<bool> confirm(BuildContext context, String title, String body,
    {String ok = 'Delete'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

/// Filter handed from the Home / Accounts screens to the Activity screen.
class TxnFilter {
  final String? category;
  final String? account; // account label, or 'Cash' for manual entries
  final DateTime? from;
  final DateTime? to; // exclusive
  const TxnFilter({this.category, this.account, this.from, this.to});
}

final ValueNotifier<TxnFilter?> pendingFilter = ValueNotifier<TxnFilter?>(null);

/// Next date (at 9 am) a monthly item with [day] of the month falls on.
DateTime nextMonthly(int day, [DateTime? from]) {
  final now = from ?? DateTime.now();
  for (var m = 0; m < 3; m++) {
    final last = DateTime(now.year, now.month + m + 1, 0).day;
    final d = DateTime(now.year, now.month + m, day > last ? last : day, 9);
    if (!d.isBefore(DateTime(now.year, now.month, now.day))) return d;
  }
  return now;
}

/// Account label used to group transactions: bank + last digits, or Cash.
String accountLabel(Txn t) {
  if (t.account.isNotEmpty) return t.account;
  return t.source == 'manual' ? 'Cash' : 'Other / UPI';
}
