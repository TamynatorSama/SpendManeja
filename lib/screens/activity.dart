import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import '../data/sync.dart';
import '../money/day.dart';
import '../money/engine.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});
  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

const _all = 'All', _moneyIn = 'Money in';

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  final search = TextEditingController();
  String filter = _all;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final budget = ref.watch(budgetProvider);
    final b = budget.value;
    if (b == null) {
      return SafeArea(
        child: budget.hasError ? ErrorPanel(error: budget.error, onRetry: () => ref.invalidate(dataProvider)) : const LoadingPanel(),
      );
    }
    final accounts = {for (final a in b.data.accounts) a.id: a};
    final banks = {for (final a in b.data.accounts) a.bankName}.where((n) => n.isNotEmpty).toList();
    final query = search.text.trim().toLowerCase();
    final rows = <Object>[]; // A day header, then its transactions.
    final shown = b.money.views.reversed.where((v) {
      final account = accounts[v.txn.accountId]!;
      if (filter == _moneyIn && !(v.kind == TxnKind.deposit || v.kind == TxnKind.refund)) return false;
      if (filter != _all && filter != _moneyIn && account.bankName != filter) return false;
      return query.isEmpty || '${v.txn.title} ${v.txn.name} ${v.category.label} ${account.name} ${formatMoney(v.txn.amount.abs())}'.toLowerCase().contains(query);
    });
    for (final v in shown) {
      if (rows.isEmpty || (rows.last as TxnView).txn.day != v.txn.day) {
        final day = shown.where((x) => x.txn.day == v.txn.day);
        rows.add((day: v.txn.day, total: day.fold(0, (s, x) => s + x.spending)));
      }
      rows.add(v);
    }
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: ref.read(syncProvider.notifier).syncNow,
        color: C.text,
        backgroundColor: C.raised,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(0, 12, 0, D.bottomPadding + MediaQuery.viewPaddingOf(context).bottom),
          itemCount: rows.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) return _top(b, banks, empty: rows.isEmpty, query: query, hasAny: b.money.views.isNotEmpty);
            final row = rows[i - 1];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: D.margin),
              child: row is TxnView
                  ? _TxnRow(row, accounts[row.txn.accountId]!)
                  : () {
                      final h = row as ({Day day, int total});
                      return Padding(
                        padding: const EdgeInsets.only(top: 22, bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Semantics(header: true, child: Text(relativeDay(h.day, b.money.today), style: T.w(T.label, 600))),
                            ),
                            if (h.total != 0) Text(h.total > 0 ? '${formatMoney(h.total)} spent' : '${formatMoney(-h.total)} back', style: T.tabular(T.caption)),
                          ],
                        ),
                      );
                    }(),
            );
          },
        ),
      ),
    );
  }

  Widget _top(Budget b, List<String> banks, {required bool empty, required String query, required bool hasAny}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: D.margin),
        child: StatusBanner(b),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: D.margin),
        child: Text('Activity', style: T.title),
      ),
      const SizedBox(height: 16),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: D.margin),
        child: Semantics(
          label: 'Search transactions',
          child: TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            style: T.w(T.cardTitle, 500),
            cursorColor: C.link,
            decoration: InputDecoration(
              filled: true,
              fillColor: C.surface,
              hintText: 'Search',
              hintStyle: T.w(T.cardTitle, 400, C.textMuted),
              prefixIcon: const Icon(Icons.search_rounded, color: C.textMuted),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded, color: C.textMuted),
                      onPressed: () => setState(search.clear),
                    ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: D.margin),
        child: Row(
          children: [
            for (final f in [_all, _moneyIn, ...banks])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoicePill(f, selected: filter == f, onTap: () => setState(() => filter = f)),
              ),
          ],
        ),
      ),
      if (empty)
        Padding(
          padding: const EdgeInsets.fromLTRB(D.margin, 40, D.margin, 0),
          child: Text(
            !hasAny
                ? 'Transactions show up here once a bank is linked.'
                : query.isEmpty
                ? 'Nothing here for $filter.'
                : 'Nothing matches "${search.text.trim()}".',
            textAlign: TextAlign.center,
            style: T.body,
          ),
        ),
    ],
  );
}

/// What a row says under the name.
String txnStatus(TxnView v, Money m) => switch (v.kind) {
  TxnKind.spending => v.label ?? v.category.label,
  TxnKind.refund => 'Refund, ${v.category.label}',
  TxnKind.planned => v.occurrence?.name.isNotEmpty == true ? 'Paid ${v.occurrence!.name}' : 'Planned',
  TxnKind.deposit =>
    v.history
        ? 'Money in'
        : v.undecided
        ? 'Needs a decision'
        : v.pool == -v.txn.amount
        ? 'All yours'
        : '${formatMoney(v.pool)} is yours',
  TxnKind.debtPayment => v.label!,
  TxnKind.movedToSavings || TxnKind.passedOn => v.label!,
  TxnKind.transfer => v.label ?? 'Between your accounts',
  TxnKind.excluded => 'Not counted',
};

bool _isIn(TxnView v) => v.kind == TxnKind.deposit || v.kind == TxnKind.refund;
bool _isGrey(TxnView v) =>
    v.kind == TxnKind.transfer || v.kind == TxnKind.excluded || v.kind == TxnKind.movedToSavings || v.kind == TxnKind.debtPayment || v.kind == TxnKind.passedOn;

(IconData, Color) _look(TxnView v) => switch (v.kind) {
  TxnKind.deposit => (Icons.south_west_rounded, C.goodFill),
  TxnKind.planned => (typeIcon(v.occurrence?.type ?? 'Other'), C.raised),
  TxnKind.debtPayment => (Icons.credit_card_rounded, C.raised),
  TxnKind.movedToSavings || TxnKind.transfer => (Icons.swap_horiz_rounded, C.raised),
  TxnKind.passedOn => (Icons.person_rounded, C.raised),
  _ when v.label == 'Cash' => (Icons.payments_rounded, categoryColor(v.category)),
  _ when v.label == 'Sent to someone' => (Icons.person_rounded, categoryColor(v.category)),
  _ => (categoryIcon(v.category), v.kind == TxnKind.excluded ? C.raised : categoryColor(v.category)),
};

class _TxnRow extends ConsumerWidget {
  const _TxnRow(this.v, this.account);
  final TxnView v;
  final Account account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (icon, color) = _look(v);
    final m = ref.read(budgetProvider).requireValue.money;
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => v.undecided ? context.push('/deposit/${v.txn.id}') : showAppSheet<void>(context, (_) => _TxnSheet(v.txn.id)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              IconTile(icon, color: color, ink: v.kind == TxnKind.deposit ? C.good : C.text),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.txn.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.cardTitle),
                    Text(
                      '${v.txn.pending ? 'Pending, ' : ''}${txnStatus(v, m)}, ${account.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.caption.copyWith(color: v.undecided ? C.link : null),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _amount(v, T.cardTitle),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _amount(TxnView v, TextStyle style) => MoneyText(
  _isIn(v) ? -v.txn.amount : v.txn.amount.abs(),
  plus: _isIn(v),
  style: style.copyWith(color: _isIn(v) ? C.good : (_isGrey(v) ? C.textMuted : C.text)),
);

class _TxnSheet extends ConsumerWidget {
  const _TxnSheet(this.txnId);
  final String txnId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(budgetProvider).requireValue;
    final v = b.money.view(txnId);
    if (v == null) return Text('This transaction is gone.', style: T.body);
    final account = b.data.accounts.firstWhere((a) => a.id == v.txn.accountId);
    final override = b.data.overrides.where((o) => o.txnId == v.txn.id || o.txnId == v.txn.pendingId).firstOrNull;
    final key = override?.txnId ?? v.txn.id;
    final (icon, color) = _look(v);
    final counted = v.kind == TxnKind.spending || v.kind == TxnKind.refund;
    final switchable =
        (account.isBudget || account.kind == AccountKind.card) && v.kind != TxnKind.deposit && (v.txn.amount > 0 || v.kind == TxnKind.refund || v.kind == TxnKind.excluded);

    void count(bool on) {
      // Turning a switch back to what the rules say clears my change.
      final cleared = TxnOverride(txnId: key, category: override?.category);
      if (override?.counts != null) {
        final byRules = computeMoney(b.data.copyWith(overrides: [for (final o in b.data.overrides) o.txnId == key ? cleared : o]), b.money.today).view(v.txn.id)!;
        if ((byRules.kind == TxnKind.spending || byRules.kind == TxnKind.refund) == on) {
          saveRecords(context, ref, [if (cleared.category != null) cleared], remove: [if (cleared.category == null) override!]);
          return;
        }
      }
      saveRecords(context, ref, [TxnOverride(txnId: key, counts: on, category: override?.category)]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconTile(icon, color: color, size: 56, ink: v.kind == TxnKind.deposit ? C.good : C.text),
            const Spacer(),
            LinkButton('Done', onPressed: () => Navigator.of(context).pop()),
          ],
        ),
        const SizedBox(height: 14),
        Text(v.txn.title, style: T.section),
        _amount(v, T.title),
        const SizedBox(height: 12),
        _line('Status', '${v.txn.pending ? 'Pending' : 'Posted'}, ${dayLabel(v.txn.day)}'),
        _line('Counts as', txnStatus(v, b.money)),
        _line('Account', account.name),
        _line('Bank wrote', v.txn.name),
        if (v.kind == TxnKind.deposit && !v.history) ...[
          const SizedBox(height: 16),
          AppButton(
            v.undecided ? 'Choose how much is yours' : 'Change how much is yours',
            onPressed: () {
              final router = GoRouter.of(context);
              Navigator.of(context).pop();
              router.push('/deposit/${v.txn.id}');
            },
          ),
        ],
        if (counted) ...[
          const SizedBox(height: 16),
          Text('Category', style: T.w(T.caption, 500, C.textSoft)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in Category.values)
                ChoicePill(
                  c.label,
                  icon: categoryIcon(c),
                  color: categoryColor(c),
                  fill: C.background,
                  selected: v.category == c,
                  onTap: () => saveRecords(context, ref, [TxnOverride(txnId: key, counts: override?.counts, category: c)]),
                ),
            ],
          ),
        ],
        if (switchable) ...[
          const SizedBox(height: 12),
          SwitchRow(title: 'Count as spending', subtitle: v.kind == TxnKind.planned ? 'Already held back for this' : null, value: counted, onChanged: count),
        ],
      ],
    );
  }

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 104, child: Text(label, style: T.caption)),
        Expanded(child: Text(value, style: T.w(T.body, 500, C.text))),
      ],
    ),
  );
}
