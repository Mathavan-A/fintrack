import 'package:flutter/material.dart';

import 'bar_chart.dart';
import 'db.dart';
import 'insights_page.dart';
import 'txn_pages.dart';
import 'util.dart';
import 'widgets.dart';

const List<Color> _avatarColors = [
  Color(0xFFC94040),
  Color(0xFFD6762B),
  Color(0xFF1F8F57),
  Color(0xFF2F55A4),
  Color(0xFFD99A0B),
  Color(0xFF7B3FA0),
  Color(0xFF00838F),
];

Color _avatarColor(String s) =>
    _avatarColors[s.codeUnits.fold<int>(0, (a, b) => a + b) % _avatarColors.length];

String _initials(String s) {
  final w = s.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (w.isEmpty) return '?';
  if (w.length == 1) {
    return w[0].substring(0, w[0].length < 2 ? 1 : 2).toUpperCase();
  }
  return (w[0][0] + w[1][0]).toUpperCase();
}

bool _isSpend(Txn t) => t.expense && t.counts && t.category != selfCat;

Color _pillColor(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? Theme.of(c).colorScheme.surfaceContainerHigh
    : const Color(0xFFF0F1F4);

/// Outlined circle with the category icon, like the rows in the summary.
Widget ringIcon(Cat c, {double size = 44}) {
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: c.color, width: 2),
    ),
    child: Icon(c.icon, color: c.color, size: size * 0.5),
  );
}

// ============================================================ monthly summary

class MonthlySummaryPage extends StatefulWidget {
  final DateTime month;
  const MonthlySummaryPage({super.key, required this.month});
  @override
  State<MonthlySummaryPage> createState() => _MonthlySummaryPageState();
}

class _MonthlySummaryPageState extends State<MonthlySummaryPage>
    with Reloader<MonthlySummaryPage> {
  late DateTime month = widget.month;
  List<Txn> txns = [];
  List<Txn> prev = [];

  @override
  Future<void> load() async {
    final from = month.millisecondsSinceEpoch;
    final to = DateTime(month.year, month.month + 1).millisecondsSinceEpoch;
    final t = await Db.txnsBetween(from, to);
    final p = await Db.txnsBetween(
        DateTime(month.year, month.month - 1).millisecondsSinceEpoch, from);
    if (!mounted) return;
    setState(() {
      txns = t;
      prev = p;
    });
  }

  void _open(String? cat) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CategoryDetailPage(category: cat, month: month)));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final current = month.year == now.year && month.month == now.month;

    double spent = 0;
    final byCat = <String, double>{};
    for (final t in txns.where(_isSpend)) {
      spent += t.amount;
      byCat[t.category] = (byCat[t.category] ?? 0) + t.amount;
    }
    final cats = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // same stretch of last month
    final cutoff = current
        ? DateTime(month.year, month.month - 1, now.day, 23, 59, 59)
            .millisecondsSinceEpoch
        : null;
    final prevSpent = prev
        .where(_isSpend)
        .where((t) => cutoff == null || t.ts <= cutoff)
        .fold<double>(0, (s, t) => s + t.amount);
    final diff = spent - prevSpent;
    final prevName = monthStr(DateTime(month.year, month.month - 1)).split(' ').first;
    final less = diff <= 0;
    final bannerColor = less ? const Color(0xFF1B8A3E) : const Color(0xFFC0392B);

    final months = [
      for (var i = 0; i < 12; i++) DateTime(now.year, now.month - i)
    ];

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Donut chart',
            icon: const Icon(Icons.donut_large_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => InsightsPage(month: month))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 16, 14),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Monthly summary',
                      style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4)),
                ),
                PopupMenuButton<DateTime>(
                  onSelected: (m) {
                    setState(() => month = m);
                    load();
                  },
                  itemBuilder: (_) => [
                    for (final m in months)
                      PopupMenuItem(value: m, child: Text(monthStr(m))),
                  ],
                  child: Row(
                    children: [
                      Text(
                          '${monthShort(month)[0]}${monthShort(month).substring(1).toLowerCase()} ${month.year}',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                      const Icon(Icons.keyboard_arrow_down),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                if (prevSpent > 0)
                  Container(
                    width: double.infinity,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: _pillColor(context),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(less ? Icons.south : Icons.north,
                            size: 18, color: bannerColor),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${money(diff.abs())} Spent ${less ? 'less' : 'more'} vs $prevName${current ? ' this time' : ''}',
                            style: TextStyle(
                                color: bannerColor,
                                fontWeight: FontWeight.w600,
                                fontSize: 15),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _open(null),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _pillColor(context)),
                          child: Icon(Icons.currency_rupee,
                              color: cs.onSurface, size: 22),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Text('Total spends',
                              style: TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w700)),
                        ),
                        Text(money(spent),
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 4),
                        Icon(Icons.chevron_right, color: cs.onSurface),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (cats.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: _pillColor(context),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        for (var i = 0; i < cats.length; i++)
                          Expanded(
                            flex: (cats[i].value / spent * 1000)
                                .round()
                                .clamp(8, 1000)
                                .toInt(),
                            child: Container(
                              height: 14,
                              margin: EdgeInsets.only(
                                  right: i == cats.length - 1 ? 0 : 3),
                              decoration: BoxDecoration(
                                color: catOf(cats[i].key).color,
                                borderRadius: BorderRadius.circular(7),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                if (cats.isEmpty)
                  const EmptyState(
                      icon: Icons.insights,
                      text: 'No spending recorded for this month.')
                else
                  for (var i = 0; i < cats.length; i++) ...[
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _open(cats[i].key),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Row(
                          children: [
                            ringIcon(catOf(cats[i].key)),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(cats[i].key,
                                  style: const TextStyle(fontSize: 17)),
                            ),
                            Text(money(cats[i].value),
                                style: const TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.w800)),
                            const SizedBox(width: 4),
                            Icon(Icons.chevron_right, color: cs.onSurface),
                          ],
                        ),
                      ),
                    ),
                    if (i != cats.length - 1)
                      Divider(color: cs.outlineVariant.withAlpha(140)),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================ category detail

class CategoryDetailPage extends StatefulWidget {
  final String? category;
  final DateTime month;
  const CategoryDetailPage({super.key, this.category, required this.month});
  @override
  State<CategoryDetailPage> createState() => _CategoryDetailPageState();
}

class _CategoryDetailPageState extends State<CategoryDetailPage>
    with Reloader<CategoryDetailPage> {
  late String? category = widget.category;
  late DateTime month = widget.month;
  String? account;
  int range = 6;
  bool highestFirst = false;
  List<Txn> window = [];

  DateTime get _end {
    final n = DateTime.now();
    final cur = DateTime(n.year, n.month);
    return month.isAfter(cur) ? DateTime(month.year, month.month) : cur;
  }

  DateTime get _start => DateTime(_end.year, _end.month - (range - 1));

  @override
  Future<void> load() async {
    if (month.isBefore(_start) && range == 6) range = 12;
    final t = await Db.txnsBetween(_start.millisecondsSinceEpoch,
        DateTime(_end.year, _end.month + 1).millisecondsSinceEpoch);
    if (!mounted) return;
    setState(() => window = t.where(_isSpend).toList());
  }

  bool _match(Txn t) =>
      (category == null || t.category == category) &&
      (account == null || accountLabel(t) == account);

  Widget _pill(Widget child) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: _pillColor(context),
          borderRadius: BorderRadius.circular(22),
        ),
        child: child,
      );

  Widget _outlinePill(String text) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
      decoration: BoxDecoration(
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: const TextStyle(fontSize: 14)),
          const Icon(Icons.keyboard_arrow_down, size: 18),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final start = _start;
    final n = range;
    final labels = [
      for (var i = 0; i < n; i++)
        monthShort(DateTime(start.year, start.month + i))
    ];
    final values = List<double>.filled(n, 0);
    final accounts = <String>{};
    final catsHere = <String>{};
    for (final t in window) {
      catsHere.add(t.category);
      if (category == null || t.category == category) {
        accounts.add(accountLabel(t));
      }
      if (!_match(t)) continue;
      final d = DateTime.fromMillisecondsSinceEpoch(t.ts);
      final idx = (d.year - start.year) * 12 + d.month - start.month;
      if (idx >= 0 && idx < n) values[idx] += t.amount;
    }
    final sel = ((month.year - start.year) * 12 + month.month - start.month)
        .clamp(0, n - 1)
        .toInt();

    final list = window.where(_match).where((t) {
      final d = DateTime.fromMillisecondsSinceEpoch(t.ts);
      return d.year == month.year && d.month == month.month;
    }).toList();
    if (highestFirst) {
      list.sort((a, b) => b.amount.compareTo(a.amount));
    } else {
      list.sort((a, b) => b.ts.compareTo(a.ts));
    }

    final cat = category == null ? null : catOf(category!);
    final accent = cat?.color ?? cs.primary;
    final catNames = [
      ...expenseCats.map((c) => c.name).where(catsHere.contains),
    ];

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          // ---- icon + category picker
          Center(
            child: Container(
              width: 62,
              height: 62,
              decoration:
                  BoxDecoration(shape: BoxShape.circle, color: _pillColor(context)),
              child: Icon(cat?.icon ?? Icons.currency_rupee,
                  size: 30, color: cs.onSurface),
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: PopupMenuButton<String>(
              onSelected: (v) {
                setState(() {
                  category = v == '__all__' ? null : v;
                  account = null;
                });
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: '__all__', child: Text('All spends')),
                for (final c in catNames)
                  PopupMenuItem(value: c, child: Text(c)),
              ],
              child: _pill(Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(category ?? 'All spends',
                      style: const TextStyle(
                          fontSize: 19, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 4),
                  const Icon(Icons.keyboard_arrow_down),
                ],
              )),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('Total spend  |  ',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 16)),
              PopupMenuButton<String>(
                onSelected: (v) =>
                    setState(() => account = v == '__all__' ? null : v),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                      value: '__all__', child: Text('All accounts')),
                  for (final a in accounts.toList()..sort())
                    PopupMenuItem(value: a, child: Text(a)),
                ],
                child: Row(
                  children: [
                    Icon(Icons.account_balance_outlined,
                        size: 20, color: cs.onSurface),
                    const SizedBox(width: 6),
                    Text(account ?? 'All accounts',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                    const Icon(Icons.keyboard_arrow_down),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(money(values[sel]),
                style: const TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1)),
          ),
          const SizedBox(height: 34),

          // ---- past spends
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Past spends',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                ),
                PopupMenuButton<int>(
                  onSelected: (v) {
                    setState(() => range = v);
                    load();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 6, child: Text('Last 6 months')),
                    PopupMenuItem(value: 12, child: Text('Last 12 months')),
                  ],
                  child: _outlinePill('Last $range months'),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<int>(
                  onSelected: (i) =>
                      setState(() => month = DateTime(start.year, start.month + i)),
                  itemBuilder: (_) => [
                    for (var i = 0; i < n; i++)
                      PopupMenuItem(
                          value: i,
                          child: Text(
                              monthStr(DateTime(start.year, start.month + i)))),
                  ],
                  child: _outlinePill(
                      '${labels[sel][0]}${labels[sel].substring(1).toLowerCase()}'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: BarTrend(
              labels: labels,
              values: values,
              selected: sel,
              color: accent,
              onSelect: (i) =>
                  setState(() => month = DateTime(start.year, start.month + i)),
            ),
          ),
          const SizedBox(height: 22),

          // ---- transactions
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Transactions involved',
                      style:
                          TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                ),
                InkWell(
                  onTap: () => setState(() => highestFirst = !highestFirst),
                  child: Row(
                    children: [
                      Text(highestFirst ? 'Highest first' : 'Recent first',
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 4),
                      const Icon(Icons.swap_vert, size: 20),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (list.isEmpty)
            const EmptyState(
                icon: Icons.receipt_long,
                text: 'No transactions in this month.')
          else
            for (var i = 0; i < list.length; i++) ...[
              _txnRow(list[i]),
              if (i != list.length - 1)
                Divider(
                    height: 1,
                    indent: 20,
                    endIndent: 20,
                    color: cs.outlineVariant.withAlpha(140)),
            ],
        ],
      ),
    );
  }

  Widget _txnRow(Txn t) {
    final cs = Theme.of(context).colorScheme;
    final acc = accountLabel(t);
    final bank = acc.split(' ').first;
    return InkWell(
      onTap: () => openTxn(context, t),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 25,
              backgroundColor: _avatarColor(t.merchant),
              child: Text(_initials(t.merchant),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(t.merchant,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 8),
                      Text(money(t.amount),
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: _pillColor(context),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(t.category,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(dateTimeStr(t.ts),
                            style: TextStyle(
                                color: cs.onSurfaceVariant, fontSize: 13)),
                      ),
                      Text('Paid from ',
                          style: TextStyle(
                              color: cs.onSurfaceVariant, fontSize: 13)),
                      CircleAvatar(
                        radius: 10,
                        backgroundColor: _avatarColor(bank),
                        child: Text(bank.isEmpty ? '?' : bank[0].toUpperCase(),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(width: 4),
                      Text(bank,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
