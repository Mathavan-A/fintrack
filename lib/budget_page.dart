import 'package:flutter/material.dart';

import 'db.dart';
import 'util.dart';
import 'widgets.dart';

class BudgetPage extends StatefulWidget {
  const BudgetPage({super.key});
  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage> with Reloader<BudgetPage> {
  Map<String, double> budgets = {};
  Map<String, double> spent = {};

  @override
  Future<void> load() async {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month).millisecondsSinceEpoch;
    final to = DateTime(now.year, now.month + 1).millisecondsSinceEpoch;
    final t = await Db.txnsBetween(from, to);
    final b = await Db.budgets();
    final s = <String, double>{};
    for (final x in t) {
      if (x.expense && x.counts) s[x.category] = (s[x.category] ?? 0) + x.amount;
    }
    if (!mounted) return;
    setState(() {
      budgets = b;
      spent = s;
    });
  }

  Future<void> _edit(Cat c) async {
    final ctl = TextEditingController(
        text: budgets[c.name] == null ? '' : budgets[c.name]!.toStringAsFixed(0));
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${c.name} budget'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              prefixText: '₹ ', labelText: 'Monthly limit (0 to remove)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, ctl.text),
              child: const Text('Save')),
        ],
      ),
    );
    if (r == null) return;
    final v = double.tryParse(r.replaceAll(',', '').trim()) ?? 0;
    await Db.setBudget(c.name, v);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    double total = 0, used = 0;
    budgets.forEach((k, v) {
      total += v;
      used += spent[k] ?? 0;
    });
    final cats = expenseCats;
    // budgeted categories first
    cats.sort((a, b) {
      final ab = budgets.containsKey(a.name) ? 0 : 1;
      final bb = budgets.containsKey(b.name) ? 0 : 1;
      return ab.compareTo(bb);
    });

    return Scaffold(
      appBar: AppBar(title: Text('Budgets • ${monthStr(DateTime.now())}')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (total > 0)
            Card(
              margin: const EdgeInsets.all(16),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total budget',
                        style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 4),
                    Text('${money(used)} of ${money(total)}',
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: (used / total).clamp(0.0, 1.0).toDouble(),
                      minHeight: 10,
                      color: used > total ? cs.error : cs.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    const SizedBox(height: 8),
                    Text(used > total
                        ? 'Over budget by ${money(used - total)}'
                        : '${money(total - used)} left this month'),
                  ],
                ),
              ),
            )
          else
            const EmptyState(
                icon: Icons.savings_outlined,
                text: 'Tap a category below to set a monthly budget.'),
          for (final c in cats) _row(c, cs),
        ],
      ),
    );
  }

  Widget _row(Cat c, ColorScheme cs) {
    final limit = budgets[c.name];
    final s = spent[c.name] ?? 0;
    final over = limit != null && s > limit;
    return ListTile(
      onTap: () => _edit(c),
      leading: CircleAvatar(
          backgroundColor: c.color.withAlpha(40),
          child: Icon(c.icon, color: c.color, size: 20)),
      title: Text(c.name),
      subtitle: limit == null
          ? Text(s > 0 ? 'Spent ${money(s)} • no budget' : 'No budget set')
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(
                    value: (s / limit).clamp(0.0, 1.0).toDouble(),
                    minHeight: 6,
                    color: over ? cs.error : c.color,
                    backgroundColor: c.color.withAlpha(35),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  const SizedBox(height: 4),
                  Text(over
                      ? 'Over by ${money(s - limit)}'
                      : '${money(limit - s)} left'),
                ],
              ),
            ),
      trailing: Text(
          limit == null ? 'Set' : '${money(s)} / ${money(limit)}',
          style: TextStyle(
              fontWeight: FontWeight.w600,
              color: over ? cs.error : null)),
    );
  }
}
