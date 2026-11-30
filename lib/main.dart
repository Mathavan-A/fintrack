import 'package:flutter/material.dart';

import 'bills_page.dart';
import 'budget_page.dart';
import 'db.dart';
import 'home_page.dart';
import 'native.dart';
import 'onboarding_page.dart';
import 'reminders.dart';
import 'settings_page.dart';
import 'transfers.dart';
import 'txn_pages.dart';
import 'util.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final theme = await Db.getKv('theme');
    themeNotifier.value = theme == 'dark'
        ? ThemeMode.dark
        : theme == 'system'
            ? ThemeMode.system
            : ThemeMode.light; // light is the default
    onboardedNotifier.value = (await Db.getKv('onboarded')) == '1';
    hideAmounts.value = (await Db.getKv('hideAmounts')) == '1';
    await CatRegistry.load();
  } catch (_) {
    onboardedNotifier.value = true;
  }
  runApp(const FinTrackApp());
}

ThemeData _buildTheme(Brightness b) {
  const seed = Color(0xFF0F9D7A);
  final light = b == Brightness.light;
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: b),
    scaffoldBackgroundColor: light ? const Color(0xFFF6F8F7) : null,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: light ? Colors.white : null,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 64,
      labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
    ),
    dividerTheme: const DividerThemeData(space: 1),
    snackBarTheme:
        const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
  );
}

class FinTrackApp extends StatelessWidget {
  const FinTrackApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, mode, _) => MaterialApp(
        title: 'FinTrack',
        debugShowCheckedModeBanner: false,
        theme: _buildTheme(Brightness.light),
        darkTheme: _buildTheme(Brightness.dark),
        themeMode: mode,
        home: ValueListenableBuilder<bool>(
          valueListenable: onboardedNotifier,
          builder: (context, done, _) => done
              ? const Shell()
              : OnboardingPage(onDone: () {}),
        ),
      ),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int index = 0;
  int _lastVersion = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pendingFilter.addListener(_onFilter);
    Db.version.addListener(_onData);
    _sync();
  }

  @override
  void dispose() {
    pendingFilter.removeListener(_onFilter);
    Db.version.removeListener(_onData);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Jump to the Activity tab when a filter is handed over from Home.
  void _onFilter() {
    if (pendingFilter.value != null && index != 1) {
      setState(() => index = 1);
    }
  }

  // Keep reminder alarms in step with bills / subscriptions.
  void _onData() {
    final v = Db.version.value;
    if (v == _lastVersion) return;
    _lastVersion = v;
    Reminders.sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  Future<void> _sync() async {
    final n = await Sync.run();
    await Transfers.applyNames();
    await Transfers.pair();
    await Reminders.sync();
    if (n > 0 && mounted) {
      snack(context, '$n new transaction(s) captured');
    }
    final act = await Native.takeAction();
    if (act != null && act.startsWith('addCash|') && mounted) {
      final amt = act.split('|').last;
      openTxn(context, null, 'Cash withdrawn ₹$amt');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      HomePage(
        onSeeAll: () => setState(() => index = 1),
        onOpenBills: () => setState(() => index = 3),
      ),
      const TxnListPage(),
      const BudgetPage(),
      const BillsPage(),
      const SettingsPage(),
    ];
    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => index = 0);
      },
      child: Scaffold(
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'Activity'),
          NavigationDestination(
              icon: Icon(Icons.pie_chart_outline),
              selectedIcon: Icon(Icons.pie_chart),
              label: 'Budgets'),
          NavigationDestination(
              icon: Icon(Icons.event_repeat_outlined),
              selectedIcon: Icon(Icons.event_repeat),
              label: 'Bills'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Settings'),
        ],
      ),
    ));
  }
}
