import 'package:flutter/material.dart';

import 'accounts_page.dart';
import 'db.dart';
import 'insights_page.dart';
import 'summary_page.dart';
import 'native.dart';
import 'txn_pages.dart';
import 'util.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  final VoidCallback onSeeAll;
  final VoidCallback onOpenBills;
  const HomePage({super.key, required this.onSeeAll, required this.onOpenBills});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with Reloader<HomePage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  List<Txn> txns = [];
  double prevSpent = 0;
  List<Bill> bills = [];
  Map<String, double> budgets = {};
  double cash = 0;
  double bankTotal = 0;
  bool showBills = true;
  bool syncing = false;

  static bool _spend(Txn t) => t.expense && t.counts && t.category != selfCat;

  @override
  Future<void> load() async {
    final from = month.millisecondsSinceEpoch;
    final to = DateTime(month.year, month.month + 1).millisecondsSinceEpoch;
    final t = await Db.txnsBetween(from, to);
    final prev = await Db.txnsBetween(
        DateTime(month.year, month.month - 1).millisecondsSinceEpoch, from);
    final b = await Db.bills();
    final bu = await Db.budgets();
    final sb = (await Db.getKv('showBills')) != '0';
    final c = await Db.cashBalance();
    final accs = await Db.accounts();
    var bt = 0.0;
    for (final a in accs) {
      if (a.kind == 'bank' && !a.hidden && a.balance != null) bt += a.balance!;
    }
    if (!mounted) return;
    setState(() {
      txns = t;
      prevSpent = prev.where(_spend).fold<double>(0, (s, x) => s + x.amount);
      bills = b;
      budgets = bu;
      showBills = sb;
      cash = c;
      bankTotal = bt;
    });
  }

  void _shift(int delta) {
    setState(() => month = DateTime(month.year, month.month + delta));
    load();
  }

  Future<void> _sync() async {
    setState(() => syncing = true);
    final n = await Sync.run();
    if (!mounted) return;
    setState(() => syncing = false);
    snack(context, n > 0 ? '$n new item(s) found' : 'Nothing new');
  }

  Future<void> _toggleHide() async {
    hideAmounts.value = !hideAmounts.value;
    await Db.setKv('hideAmounts', hideAmounts.value ? '1' : '0');
    Db.bump();
  }

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    double spent = 0, income = 0;
    final byCat = <String, double>{};
    final byMerchant = <String, double>{};
    for (final t in txns) {
      if (t.category == selfCat || !t.counts) continue;
      if (t.expense) {
        spent += t.amount;
        byCat[t.category] = (byCat[t.category] ?? 0) + t.amount;
        byMerchant[t.merchant] = (byMerchant[t.merchant] ?? 0) + t.amount;
      } else {
        income += t.amount;
      }
    }
    String top(Map<String, double> m) {
      if (m.isEmpty) return 'Nothing yet';
      final e = m.entries.reduce((a, b) => a.value >= b.value ? a : b);
      return '${e.key} · ${money(e.value)}';
    }

    // comparison with last month
    String vs = '';
    if (prevSpent > 0) {
      final d = (spent - prevSpent) / prevSpent * 100;
      vs = '${d >= 0 ? '↑' : '↓'} ${d.abs().toStringAsFixed(0)}% vs last month';
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final pending = bills.where((b) => !b.paid && !b.hidden).toList();
    final dueAmt = pending.fold<double>(0, (s, b) => s + b.amount);
    final overdue = pending.where((b) => b.due < now).length;

    double totalBudget = 0, budgetSpent = 0;
    budgets.forEach((c, l) {
      totalBudget += l;
      budgetSpent += byCat[c] ?? 0;
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('FinTrack',
            style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
        actions: [
          IconButton(
            tooltip: hideAmounts.value ? 'Show amounts' : 'Hide amounts',
            icon: Icon(hideAmounts.value
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined),
            onPressed: _toggleHide,
          ),
          syncing
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2)))
              : IconButton(
                  tooltip: 'Check for new SMS',
                  icon: const Icon(Icons.sync),
                  onPressed: _sync),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        elevation: 2,
        onPressed: () => openTxn(context),
        icon: const Icon(Icons.add),
        label: const Text('Add expense'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          // ---- hero number
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
            child: Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _shift(-1),
                  child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.chevron_left, size: 22)),
                ),
                const SizedBox(width: 4),
                Text(monthStr(month),
                    style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w500)),
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _shift(1),
                  child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.chevron_right, size: 22)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
            child: Text('Spent',
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(money(spent),
                  style: const TextStyle(
                      fontSize: 44,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1)),
            ),
          ),
          if (vs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
              child: Text(vs,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
            ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                _figure('Income', money(income)),
                _figure('Saved', money(income - spent)),
                _figure('Entries', '${txns.length}'),
              ],
            ),
          ),
          if (totalBudget > 0) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'Budget ${money(budgetSpent)} of ${money(totalBudget)}',
                      style:
                          TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (budgetSpent / totalBudget)
                          .clamp(0.0, 1.0)
                          .toDouble(),
                      minHeight: 5,
                      color: budgetSpent > totalBudget ? cs.error : cs.primary,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),

          // ---- detail entries
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                _nav(Icons.donut_large_outlined, const Color(0xFF0F9D7A),
                    'Monthly summary', top(byCat),
                    () => _push(MonthlySummaryPage(month: month))),
                _div(),
                _nav(
                    Icons.show_chart,
                    const Color(0xFF3949AB),
                    'Monthly trend',
                    prevSpent > 0 ? 'Last 6 months' : 'See how you spend over time',
                    () => _push(CategoryDetailPage(month: month))),
                _div(),
                _nav(
                    Icons.account_balance_wallet_outlined,
                    const Color(0xFFEF6C00),
                    'Accounts & cash',
                    '${money(bankTotal)} in banks · ${money(cash)} cash',
                    () => _push(const AccountsPage())),
                if (showBills) ...[
                  _div(),
                  _nav(
                      Icons.receipt_long_outlined,
                      const Color(0xFFD81B60),
                      'Bills',
                      pending.isEmpty
                          ? 'No pending bills'
                          : '${pending.length} pending · ${money(dueAmt)}${overdue > 0 ? ' · $overdue overdue' : ''}',
                      widget.onOpenBills),
                ],
                _div(),
                _nav(Icons.storefront_outlined, const Color(0xFF8E24AA),
                    'Top merchants', top(byMerchant),
                    () => _push(MerchantsPage(month: month))),
              ],
            ),
          ),

          // ---- recent
          SectionTitle('Recent',
              trailing: TextButton(
                  onPressed: widget.onSeeAll, child: const Text('See all'))),
          if (txns.isEmpty)
            const EmptyState(
                icon: Icons.receipt_long,
                text:
                    'Nothing here yet. Add a cash expense or turn on SMS tracking in Settings.')
          else
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final t in txns.take(5))
                    TxnTile(t: t, onTap: () => openTxn(context, t)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _figure(String label, String value) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _div() => Divider(
      height: 1,
      indent: 68,
      endIndent: 16,
      color: Theme.of(context).colorScheme.outlineVariant.withAlpha(120));

  Widget _nav(IconData icon, Color color, String title, String sub,
      VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withAlpha(28),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: cs.outline),
          ],
        ),
      ),
    );
  }
}
