import 'package:flutter/material.dart';

import 'db.dart';
import 'native.dart';
import 'reminders.dart';
import 'util.dart';
import 'widgets.dart';

/// First-run guide that walks through the three permissions.
class OnboardingPage extends StatefulWidget {
  final VoidCallback onDone;
  final bool isGuide;
  const OnboardingPage({super.key, required this.onDone, this.isGuide = false});
  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage>
    with WidgetsBindingObserver {
  bool sms = false, notif = false, post = false;
  bool triedSms = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final s = await Native.status();
    if (!mounted) return;
    setState(() {
      sms = s['sms'] == true;
      notif = s['notif'] == true;
      post = s['post'] == true;
    });
  }

  Future<void> _finish() async {
    setState(() => busy = true);
    await Db.setKv('onboarded', '1');
    if (sms && !widget.isGuide) {
      await Sync.run(importDays: 30);
    }
    await Reminders.sync();
    onboardedNotifier.value = true;
    if (!mounted) return;
    setState(() => busy = false);
    widget.onDone();
  }

  Widget _step(
      {required int n,
      required IconData icon,
      required String title,
      required String body,
      required bool done,
      required String button,
      required VoidCallback onPressed}) {
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            backgroundColor: done ? const Color(0xFF2E7D32) : cs.primaryContainer,
            child: done
                ? const Icon(Icons.check, color: Colors.white)
                : Icon(icon, color: cs.onPrimaryContainer),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$n. $title',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 4),
                Text(body, style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 10),
                done
                    ? const Text('Done',
                        style: TextStyle(
                            color: Color(0xFF2E7D32),
                            fontWeight: FontWeight.w600))
                    : FilledButton(onPressed: onPressed, child: Text(button)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: widget.isGuide ? AppBar(title: const Text('Permission setup')) : null,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (!widget.isGuide) ...[
              const SizedBox(height: 28),
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: const LinearGradient(
                        colors: [Color(0xFF0F9D7A), Color(0xFF0B6E8F)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight),
                  ),
                  child: const Icon(Icons.account_balance_wallet,
                      color: Colors.white, size: 44),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text('Welcome to FinTrack',
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(32, 8, 32, 16),
                child: Text(
                  'Three quick steps so FinTrack can track your money automatically. Everything stays on this phone.',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            _step(
              n: 1,
              icon: Icons.sms,
              title: 'Allow SMS access',
              body: 'To read bank and UPI messages and add them for you.',
              done: sms,
              button: 'Allow SMS',
              onPressed: () async {
                final ok = await Native.requestSms();
                if (!mounted) return;
                setState(() => triedSms = true);
                if (ok) await _refresh();
              },
            ),
            if (triedSms && !sms)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Android is blocking the permission',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: cs.error)),
                    const SizedBox(height: 6),
                    const Text(
                        'Apps installed from a file are restricted by Android. Do this once:\n'
                        '1. Tap "Open App info" below.\n'
                        '2. Tap the ⋮ menu at the top right.\n'
                        '3. Choose "Allow restricted settings".\n'
                        '4. Come back here and tap Allow SMS again.'),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                        onPressed: Native.openAppSettings,
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Open App info')),
                  ],
                ),
              ),
            _step(
              n: 2,
              icon: Icons.notifications_active,
              title: 'Allow notification access',
              body:
                  'So payments from GPay, PhonePe, Paytm and bank apps are captured. Find FinTrack in the list and switch it on.',
              done: notif,
              button: 'Open settings',
              onPressed: Native.openNotifAccess,
            ),
            _step(
              n: 3,
              icon: Icons.alarm,
              title: 'Allow reminders',
              body: 'To alert you before your Wi-Fi, recharge, rent or EMI dates.',
              done: post,
              button: 'Allow notifications',
              onPressed: () async {
                await Native.requestNotifPermission();
                await _refresh();
              },
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton(
                onPressed: busy ? null : _finish,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(widget.isGuide
                          ? 'Done'
                          : (sms ? 'Import last 30 days & start' : 'Start')),
                ),
              ),
            ),
            if (!widget.isGuide)
              TextButton(
                  onPressed: busy ? null : _finish,
                  child: const Text('Skip for now')),
          ],
        ),
      ),
    );
  }
}
