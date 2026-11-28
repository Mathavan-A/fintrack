import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'db.dart';

final NumberFormat _f0 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final NumberFormat _f2 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

String money(double v) =>
    (v - v.roundToDouble()).abs() < 0.005 ? _f0.format(v) : _f2.format(v);

String dateStr(int ts) =>
    DateFormat('d MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(ts));

String dateTimeStr(int ts) => DateFormat('d MMM yyyy, h:mm a')
    .format(DateTime.fromMillisecondsSinceEpoch(ts));

String monthStr(DateTime d) => DateFormat('MMMM yyyy').format(d);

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

class Cat {
  final String name;
  final IconData icon;
  final Color color;
  const Cat(this.name, this.icon, this.color);
}

const List<Cat> allCats = [
  Cat('Food & Dining', Icons.restaurant, Color(0xFFEF6C00)),
  Cat('Groceries', Icons.shopping_basket, Color(0xFF7CB342)),
  Cat('Transport', Icons.directions_car, Color(0xFF1E88E5)),
  Cat('Shopping', Icons.shopping_bag, Color(0xFFD81B60)),
  Cat('Bills & Utilities', Icons.receipt_long, Color(0xFF6D4C41)),
  Cat('Entertainment', Icons.movie, Color(0xFF8E24AA)),
  Cat('Health', Icons.local_hospital, Color(0xFFE53935)),
  Cat('Education', Icons.school, Color(0xFF3949AB)),
  Cat('Travel', Icons.flight, Color(0xFF00ACC1)),
  Cat('Rent & Home', Icons.home, Color(0xFF5E35B1)),
  Cat('EMI & Loans', Icons.account_balance, Color(0xFF546E7A)),
  Cat('Investments', Icons.trending_up, Color(0xFF00897B)),
  Cat('Transfers', Icons.swap_horiz, Color(0xFF039BE5)),
  Cat('Cash & ATM', Icons.local_atm, Color(0xFF43A047)),
  Cat('Others', Icons.category, Color(0xFF757575)),
  Cat('Income', Icons.south_west, Color(0xFF2E7D32)),
  Cat('Refund', Icons.undo, Color(0xFF26A69A)),
];

List<Cat> get expenseCats =>
    allCats.where((c) => c.name != 'Income' && c.name != 'Refund').toList();

Cat catOf(String name) =>
    allCats.firstWhere((c) => c.name == name, orElse: () => allCats[14]);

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
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}
