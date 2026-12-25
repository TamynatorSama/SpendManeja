import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/providers.dart';
import '../data/supabase_repository.dart';
import '../data/sync.dart';
import '../data/tables.dart';
import '../money/day.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'plan.dart' show CategoryBudgets;

/// Hands a file to Android's share sheet. Replaced in tests.
final shareFileProvider = Provider<Future<void> Function(String name, String text)>((ref) => (name, text) async {
      final file = File('${(await getTemporaryDirectory()).path}/$name');
      await file.writeAsString(text);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/json')]));
    });

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => BudgetScreen(
        back: true,
        builder: (context, ref, b) => [
          Text('Settings', style: T.title),
          if (ref.watch(signedInProvider) case final email?) _Account(email),
          _Banks(b),
          _BudgetAccounts(b),
          _PlanUntil(b),
          CategoryBudgets(b),
          const SectionTitle('Setup'),
          AppButton('Run setup again', kind: ButtonKind.secondary, onPressed: () => showAppSheet<void>(context, (_) => const _RunAgain())),
          const SectionTitle('Your data'),
          Text("A JSON file with everything you've entered. Supabase's free plan has no backups, so keep a copy.", style: T.caption),
          const SizedBox(height: 12),
          AppButton(
            'Export my data',
            kind: ButtonKind.secondary,
            onPressed: () {
              final now = ref.read(nowProvider)();
              ref.read(shareFileProvider)('spendmaneja-${Day.of(now)}.json', const JsonEncoder.withIndent('  ').convert(exportData(b.data, now)));
            },
          ),
          if (kDebugMode) const _Demo(),
        ],
      );
}

class _RunAgain extends StatelessWidget {
  const _RunAgain();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SheetHeader('Run setup again?'),
        Text(
          'This replaces your starting amount and starts counting from today. Expenses it finds again are updated, and ones you turn off are removed. '
          'Your goals, your own debts and other expenses stay. Nothing changes until you finish.',
          style: T.body,
        ),
        const SizedBox(height: 20),
        AppButton('Run setup again', onPressed: () {
          final router = GoRouter.of(context);
          Navigator.of(context).pop();
          router.push('/setup');
        }),
      ]);
}

class _Account extends ConsumerWidget {
  const _Account(this.email);
  final String email;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionTitle('Account'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Signed in as', style: T.caption),
                Text(email, style: T.cardTitle, overflow: TextOverflow.ellipsis),
              ]),
            ),
            LinkButton('Sign out', onPressed: () async {
              final repository = ref.read(repositoryProvider);
              if (repository is SupabaseRepository) await repository.forget();
              await ref.read(remoteProvider)?.signOut();
            }),
          ]),
        ),
      ]);
}

class _Banks extends ConsumerStatefulWidget {
  const _Banks(this.b);
  final Budget b;
  @override
  ConsumerState<_Banks> createState() => _BanksState();
}

class _BanksState extends ConsumerState<_Banks> {
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final banks = widget.b.data.banks;
    final real = ref.watch(remoteProvider) != null && !ref.watch(demoModeProvider);
    final sync = ref.watch(syncProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle('Banks', action: real && banks.isNotEmpty ? (sync.busy ? 'Syncing' : 'Sync now') : null, onAction: sync.busy ? null : ref.read(syncProvider.notifier).syncNow),
      if (banks.isEmpty)
        Text('No banks linked yet.', style: T.body)
      else
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            for (final bank in banks)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(bank.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.cardTitle),
                      Text(
                        bank.status == BankStatus.needsSignIn
                            ? 'Needs you to sign in again'
                            : bank.syncedAt == null
                                ? 'Not synced yet'
                                : 'Updated ${ago(bank.syncedAt!, ref.read(nowProvider)())}',
                        style: T.caption.copyWith(color: bank.status == BankStatus.needsSignIn ? C.bad : null),
                      ),
                    ]),
                  ),
                  if (bank.status == BankStatus.needsSignIn) LinkButton('Sign in again', onPressed: () => signInAgain(context, ref, bank.id)),
                ]),
              ),
          ]),
        ),
      if (real) ...[
        const SizedBox(height: 12),
        AppButton('Add a bank', kind: ButtonKind.secondary, busy: busy, onPressed: () async {
          setState(() => busy = true);
          await connectBank(context, ref);
          if (mounted) setState(() => busy = false);
        }),
      ],
    ]);
  }
}

class _BudgetAccounts extends ConsumerWidget {
  const _BudgetAccounts(this.b);
  final Budget b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = b.data.accounts.where((a) => a.isDeposit).toList();
    if (accounts.isEmpty) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Budget accounts'),
      Text('Spending from these accounts changes your number. Cards always count.', style: T.caption),
      const SizedBox(height: 12),
      BudgetAccountList(accounts, onChanged: (a, on) => saveRecords(context, ref, [a.withBudget(on)])),
    ]);
  }
}

class BudgetAccountList extends StatelessWidget {
  const BudgetAccountList(this.accounts, {super.key, required this.onChanged});
  final List<Account> accounts;
  final void Function(Account, bool) onChanged;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(children: [
          for (final a in accounts)
            SwitchRow(
              title: a.name,
              subtitle: [a.bankName, if (a.mask.isNotEmpty) a.mask, formatMoney(a.available ?? a.balance)].join(', '),
              value: a.inBudget,
              onChanged: (on) => onChanged(a, on),
            ),
        ]),
      );
}

class _PlanUntil extends ConsumerWidget {
  const _PlanUntil(this.b);
  final Budget b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = b.data.settings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Plan until'),
      Segmented(
        options: const {PlanUntil.endOfMonth: 'End of month', PlanUntil.nextPayday: 'Next payday'},
        value: s.planUntil,
        onChanged: (v) => saveRecords(context, ref, [s.copyWith(planUntil: v)]),
      ),
      const SizedBox(height: 8),
      Text(
        s.planUntil == PlanUntil.nextPayday && s.paycheck == null
            ? 'No paycheck found yet, so this uses the end of the month.'
            : 'Your money has to last through ${shortDay(b.money.end)}.',
        style: T.caption,
      ),
    ]);
  }
}

class _Demo extends ConsumerWidget {
  const _Demo();
  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionTitle('Debug'),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SwitchRow(
            title: 'Demo data',
            subtitle: 'Sample numbers on Dec 21, 2026',
            value: ref.watch(demoModeProvider),
            onChanged: ref.read(demoModeProvider.notifier).set,
          ),
        ),
      ]);
}
