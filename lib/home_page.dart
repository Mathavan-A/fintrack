import 'package:flutter/material.dart';

import 'accounts_page.dart';
import 'db.dart';
import 'donut_chart.dart';
import 'native.dart';
import 'trend_chart.dart';
import 'txn_pages.dart';
import 'util.dart';
import 'widgets.dart';

const List<Color> _acctColors = [
  Color(0xFF0F9D7A),
  Color(0xFF3949AB),
  Color(0xFFEF6C00),
  Color(0xFFD81B60),
  Color(0xFF00ACC1),
  Color(0xFF8E24AA),
  Color(0xFF7CB342),
  Color(0xFF546E7A),
];

class HomePage extends StatefulWidget {
  final VoidCallback onSeeAll;
  final VoidCallback onOpenBills;
  const HomePage({super.key, required this.onSeeAll, required this.onOpenBills});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with Reloader<HomePage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  List<Txn> txns = []; // selected month
  List<Txn> trendTxns = []; // last 6 months
  List<Bill> bills = [];
  Map<String, double> budgets = {};
  double cash = 0;
  double bankTotal = 0;
  bool showBills = true;
  bool syncing = false;
  bool byAccount = false;
  String? selected;

  DateTime get _trendStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month - 5);
  }

  @override
  Future<void> load() async {
    final from = month.millisecondsSinceEpoch;
    final to = DateTime(month.year, month.month + 1).millisecondsSinceEpoch;
    final t = await Db.txnsBetween(from, to);
    final n = DateTime.now();
    final tt = await Db.txnsBetween(_trendStart.millisecondsSinceEpoch,
        DateTime(n.year, n.month + 1).millisecondsSinceEpoch);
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
      trendTxns = tt;
      bills = b;
      budgets = bu;
      showBills = sb;
      cash = c;
      bankTotal = bt;
    });
  }

  void _shift(int delta) {
    setState(() {
      month = DateTime(month.year, month.month + delta);
      selected = null;
    });
    load();
  }

  Future<void> _sync() async {
    setState(() => syncing = true);
    final n = await Sync.run();
    if (!mounted) return;
    setState(() => syncing = false);
    snack(context, n > 0 ? '$n new item(s) found' : 'Nothing new');
  }

  void _viewSelected() {
    if (selected == null) return;
    pendingFilter.value = TxnFilter(
      category: byAccount ? null : selected,
      account: byAccount ? selected : null,
      from: month,
      to: DateTime(month.year, month.month + 1),
    );
    widget.onSeeAll();
  }

  void _viewCategory(String cat) {
    pendingFilter.value = TxnFilter(
      category: cat,
      from: month,
      to: DateTime(month.year, month.month + 1),
    );
    widget.onSeeAll();
  }

  Future<void> _hideBills() async {
    await Db.setKv('showBills', '0');
    if (!mounted) return;
    setState(() => showBills = false);
    snack(context, 'Bills hidden from Home. Turn them back on in Settings.');
  }

  Future<void> _toggleHide() async {
    hideAmounts.value = !hideAmounts.value;
    await Db.setKv('hideAmounts', hideAmounts.value ? '1' : '0');
    Db.bump();
  }

  void _openAccounts() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const AccountsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    double spent = 0, income = 0, moved = 0;
    final byCat = <String, double>{};
    final byAcct = <String, double>{};
    final byMerchant = <String, double>{};
    for (final t in txns) {
      if (t.category == selfCat) {
        moved += t.amount;
        continue;
      }
      if (!t.counts) continue;
      if (t.expense) {
        spent += t.amount;
        byCat[t.category] = (byCat[t.category] ?? 0) + t.amount;
        final al = accountLabel(t);
        byAcct[al] = (byAcct[al] ?? 0) + t.amount;
        byMerchant[t.merchant] = (byMerchant[t.merchant] ?? 0) + t.amount;
      } else {
        income += t.amount;
      }
    }
    final cats = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final accts = byAcct.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final merchants = byMerchant.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final chartData = byAccount ? accts : cats;
    final acctColor = <String, Color>{
      for (var i = 0; i < accts.length; i++)
        accts[i].key: _acctColors[i % _acctColors.length]
    };
    Color colorOf(String k) =>
        byAccount ? (acctColor[k] ?? Colors.grey) : catOf(k).color;
    if (selected != null && !chartData.any((e) => e.key == selected)) {
      selected = null;
    }

    // ---- 6 month trend (optionally for the selected category)
    final start = _trendStart;
    final labels = <String>[];
    final values = List<double>.filled(6, 0);
    for (var i = 0; i < 6; i++) {
      labels.add(monthShort(DateTime(start.year, start.month + i)));
    }
    for (final t in trendTxns) {
      if (!t.expense || !t.counts) continue;
      if (!byAccount && selected != null && t.category != selected) continue;
      if (byAccount && selected != null && accountLabel(t) != selected) continue;
      final d = DateTime.fromMillisecondsSinceEpoch(t.ts);
      final idx = (d.year - start.year) * 12 + d.month - start.month;
      if (idx >= 0 && idx < 6) values[idx] += t.amount;
    }
    final monthIdx = (month.year - start.year) * 12 + month.month - start.month;
    final trendTotal = values.fold<double>(0, (a, b) => a + b);

    final now = DateTime.now().millisecondsSinceEpoch;
    final soon = now + 14 * 86400000;
    final dueBills = bills
        .where((b) => !b.paid && !b.hidden && b.due <= soon)
        .take(4)
        .toList();

    double totalBudget = 0, budgetSpent = 0;
    budgets.forEach((c, l) {
      totalBudget += l;
      budgetSpent += byCat[c] ?? 0;
    });

    final selAmount = selected == null
        ? 0.0
        : chartData.firstWhere((e) => e.key == selected).value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('FinTrack',
            style: TextStyle(fontWeight: FontWeight.w800)),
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
                  tooltip: 'Check for new SMS / notifications',
                  icon: const Icon(Icons.sync),
                  onPressed: _sync),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => openTxn(context),
        icon: const Icon(Icons.add),
        label: const Text('Add expense'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          // ---- month switcher
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _shift(-1)),
              Text(monthStr(month),
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _shift(1)),
            ],
          ),
          // ---- summary
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [Color(0xFF0F9D7A), Color(0xFF0B6E8F)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x330F9D7A),
                    blurRadius: 16,
                    offset: Offset(0, 6))
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Spent this month',
                    style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 4),
                Text(money(spent),
                    style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                        color: Colors.white)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _stat(Icons.south_west, 'Income', money(income)),
                    _stat(Icons.savings_outlined, 'Saved',
                        money(income - spent)),
                    _stat(Icons.receipt_long, 'Entries', '${txns.length}'),
                  ],
                ),
                if (moved > 0) ...[
                  const SizedBox(height: 10),
                  Text(
                      '${money(moved)} moved between your own accounts is not counted',
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 12)),
                ],
                if (totalBudget > 0) ...[
                  const SizedBox(height: 14),
                  Text(
                      'Budget: ${money(budgetSpent)} of ${money(totalBudget)}',
                      style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: (budgetSpent / totalBudget)
                          .clamp(0.0, 1.0)
                          .toDouble(),
                      minHeight: 8,
                      color: budgetSpent > totalBudget
                          ? const Color(0xFFFFAB91)
                          : Colors.white,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // ---- cash + accounts quick tiles
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: _quickTile(
                    icon: Icons.payments_outlined,
                    color: const Color(0xFF43A047),
                    title: 'Cash in hand',
                    value: money(cash),
                    onTap: _openAccounts,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _quickTile(
                    icon: Icons.account_balance_outlined,
                    color: const Color(0xFF3949AB),
                    title: 'Bank balance',
                    value: money(bankTotal),
                    onTap: _openAccounts,
                  ),
                ),
              ],
            ),
          ),

          // ---- donut chart
          SectionTitle('Where your money went',
              trailing: SegmentedButton<bool>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(value: false, label: Text('Category')),
                  ButtonSegment(value: true, label: Text('Account')),
                ],
                selected: {byAccount},
                onSelectionChanged: (s) => setState(() {
                  byAccount = s.first;
                  selected = null;
                }),
              )),
          AppCard(
            child: chartData.isEmpty
                ? const EmptyState(
                    icon: Icons.donut_large,
                    text: 'No spending recorded for this month yet.')
                : Column(
                    children: [
                      Center(
                        child: DonutChart(
                          data: chartData,
                          total: spent,
                          selected: selected,
                          colorOf: colorOf,
                          onSelect: (c) => setState(
                              () => selected = (c == selected) ? null : c),
                          centerTop: selected ?? 'Total spent',
                          centerMain: money(selected == null ? spent : selAmount),
                          centerBottom: selected == null
                              ? 'Tap a colour for details'
                              : '${(selAmount / spent * 100).toStringAsFixed(0)}% of spending',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final e in chartData)
                            ChoiceChip(
                              avatar: CircleAvatar(
                                  radius: 6, backgroundColor: colorOf(e.key)),
                              label: Text(e.key,
                                  style: const TextStyle(fontSize: 12)),
                              selected: selected == e.key,
                              onSelected: (_) => setState(() =>
                                  selected = selected == e.key ? null : e.key),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                      if (selected != null) ...[
                        const SizedBox(height: 10),
                        FilledButton.tonalIcon(
                          onPressed: _viewSelected,
                          icon: const Icon(Icons.list_alt),
                          label: Text('See $selected transactions'),
                        ),
                      ],
                    ],
                  ),
          ),

          // ---- trend
          SectionTitle(selected == null ? 'Monthly spending' : '$selected trend',
              trailing: Text('6 months: ${money(trendTotal)}',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12))),
          AppCard(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
            child: TrendChart(
              labels: labels,
              values: values,
              selected: monthIdx.clamp(0, 5).toInt(),
              color: selected == null ? cs.primary : colorOf(selected!),
              onSelect: (i) {
                setState(() {
                  month = DateTime(start.year, start.month + i);
                });
                load();
              },
            ),
          ),

          // ---- category cards
          if (cats.isNotEmpty) ...[
            const SectionTitle('By category'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LayoutBuilder(
                builder: (context, box) {
                  final w = (box.maxWidth - 12) / 2;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final e in cats)
                        SizedBox(
                          width: w,
                          child: _catCard(e.key, e.value, spent),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],

          // ---- bills (can be hidden)
          if (showBills && dueBills.isNotEmpty) ...[
            SectionTitle('Upcoming bills',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                        onPressed: widget.onOpenBills,
                        child: const Text('Open')),
                    IconButton(
                      tooltip: 'Hide bills from Home',
                      icon: const Icon(Icons.visibility_off_outlined),
                      onPressed: _hideBills,
                    ),
                  ],
                )),
            for (final b in dueBills)
              AppCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                onTap: widget.onOpenBills,
                child: ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    backgroundColor:
                        b.due < now ? cs.errorContainer : cs.secondaryContainer,
                    child: Icon(Icons.receipt_long,
                        color: b.due < now ? cs.error : cs.secondary),
                  ),
                  title: Text(b.name),
                  subtitle: Text(b.due < now
                      ? 'Overdue since ${dateStr(b.due)}'
                      : 'Due ${dateStr(b.due)}'),
                  trailing: Text(b.amount > 0 ? money(b.amount) : '—',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
          ],

          if (merchants.isNotEmpty) ...[
            const SectionTitle('Top merchants'),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final e in merchants.take(5))
                    ListTile(
                      dense: true,
                      title: Text(e.key,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Text(money(e.value),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
            ),
          ],

          SectionTitle('Recent',
              trailing: TextButton(
                  onPressed: widget.onSeeAll, child: const Text('See all'))),
          if (txns.isEmpty)
            const EmptyState(
                icon: Icons.receipt_long,
                text:
                    'Nothing here yet. Add a cash expense or enable SMS tracking in Settings.')
          else
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final t in txns.take(6))
                    TxnTile(t: t, onTap: () => openTxn(context, t)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _quickTile({
    required IconData icon,
    required Color color,
    required String title,
    required String value,
    required VoidCallback onTap,
  }) {
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color.withAlpha(35),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _catCard(String name, double value, double total) {
    final c = catOf(name);
    final pct = total <= 0 ? 0.0 : value / total;
    final isSel = !byAccount && selected == name;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _viewCategory(name),
        onLongPress: () => setState(() {
          byAccount = false;
          selected = isSel ? null : name;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: c.color.withAlpha(isSel ? 60 : 28),
            border: Border.all(
                color: isSel ? c.color : Colors.transparent, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: c.color,
                    child: Icon(c.icon, size: 18, color: Colors.white),
                  ),
                  const Spacer(),
                  Text('${(pct * 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                          fontWeight: FontWeight.w700, color: c.color)),
                ],
              ),
              const SizedBox(height: 10),
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 2),
              Text(money(value),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: pct.clamp(0.0, 1.0).toDouble(),
                  minHeight: 5,
                  color: c.color,
                  backgroundColor: c.color.withAlpha(40),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(IconData icon, String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 13, color: Colors.white70),
            const SizedBox(width: 4),
            Text(label,
                style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ]),
          const SizedBox(height: 2),
          Text(value,
              style: const TextStyle(
                  fontWeight: FontWeight.w700, color: Colors.white)),
        ],
      ),
    );
  }
}
