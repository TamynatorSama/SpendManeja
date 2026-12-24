import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../data/repository.dart';
import '../money/engine.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../money/tips.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'tips.dart';

/// "How much of this is yours?" for one deposit, then the saved screen.
class DepositScreen extends ConsumerStatefulWidget {
  const DepositScreen({super.key, required this.txnId});
  final String txnId;
  @override
  ConsumerState<DepositScreen> createState() => _DepositScreenState();
}

class _DepositScreenState extends ConsumerState<DepositScreen> {
  bool ready = false, all = true, saved = false, saving = false;
  int mine = 0;
  final amount = TextEditingController(), name = TextEditingController();

  @override
  void dispose() {
    amount.dispose();
    name.dispose();
    super.dispose();
  }

  void _start(TxnView v) {
    if (ready) return;
    ready = true;
    final total = -v.txn.amount;
    final d = v.decision;
    all = d == null || d.mine >= total;
    // Half is only a place for the slider to start.
    mine = d != null && d.mine < total ? d.mine : total ~/ 200 * 100;
    name.text = d?.heldFor ?? '';
    amount.text = _plain(mine);
  }

  String _plain(int cents) => formatMoney(cents).replaceAll(RegExp(r'[$,]'), '');

  @override
  Widget build(BuildContext context) {
    final b = ref.watch(budgetProvider).value;
    final v = b?.money.view(widget.txnId);
    if (b == null) return const Scaffold(body: SafeArea(child: LoadingPanel()));
    if (v == null || v.kind != TxnKind.deposit) {
      return Scaffold(
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const BackBar(),
            Padding(padding: const EdgeInsets.all(D.margin), child: Text('This money no longer needs a decision.', style: T.body)),
          ]),
        ),
      );
    }
    _start(v);
    return saved ? _saved(context, b, v) : _choose(context, b, v);
  }

  Widget _choose(BuildContext context, Budget b, TxnView v) {
    final total = -v.txn.amount;
    final part = all ? total : mine.clamp(0, total);
    final rest = total - part;
    final decision = DepositDecision(txnId: v.decision?.txnId ?? v.txn.id, mine: part, heldFor: rest == 0 ? '' : name.text.trim(), sentOn: rest == 0 ? null : v.decision?.sentOn);
    final undecided = b.data.copyWith(decisions: [for (final d in b.data.decisions) if (d.key != decision.key) d]);
    final before = computeMoney(undecided, b.money.today), after = computeMoney(applyChanges(undecided, [decision], const []), b.money.today);
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const BackBar(label: 'Cancel'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(D.margin, 4, D.margin, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${formatMoney(total)} from ${v.txn.title}, ${dayLabel(v.txn.day)}', style: T.label),
                const SizedBox(height: 6),
                Text('How much of this is yours?', style: T.title),
                const SizedBox(height: 20),
                Segmented(
                  options: const {true: 'All of it', false: 'Part of it'},
                  value: all,
                  onChanged: (x) => setState(() => all = x),
                ),
                const SizedBox(height: 20),
                if (all)
                  HeroAmount(total)
                else ...[
                  AppField(
                    label: 'Yours',
                    controller: amount,
                    money: true,
                    fill: C.surface,
                    onChanged: (t) => setState(() => mine = (parseMoney(t) ?? 0).clamp(0, total)),
                    error: (parseMoney(amount.text) ?? 0) > total ? 'Only ${formatMoney(total)} came in.' : null,
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    label: 'How much is yours',
                    child: Slider(
                      value: mine.toDouble().clamp(0, total.toDouble()),
                      max: total.toDouble(),
                      semanticFormatterCallback: (x) => formatWhole(x.round()),
                      onChanged: (x) => setState(() {
                        mine = x.round() >= total ? total : floorDollars(x.round());
                        amount.text = _plain(mine);
                      }),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _SplitBar(mine: part, rest: rest),
                if (!all) ...[
                  const SizedBox(height: 20),
                  AppField(label: 'The rest is for', controller: name, hint: 'A name, if you like', fill: C.surface, onChanged: (_) => setState(() {})),
                ],
                const SizedBox(height: 20),
                AppCard(
                  child: Column(children: [
                    _change('Each day', before.share, after.share),
                    const SizedBox(height: 12),
                    _change('This week', before.weekLeft, after.weekLeft),
                    if (after.isShort) ...[
                      const SizedBox(height: 12),
                      Text('You would still be ${formatMoney(after.short)} short through ${shortDay(after.end)}.', style: T.w(T.body, 400, C.bad)),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(D.margin, 8, D.margin, 16),
            child: AppButton(
              part == 0 ? "None of it's mine" : 'Add ${formatMoney(part)} to my budget',
              busy: saving,
              onPressed: !all && (parseMoney(amount.text) ?? 0) > total
                  ? null
                  : () async {
                      setState(() => saving = true);
                      final ok = await saveRecords(context, ref, [decision]);
                      if (mounted) {
                        setState(() {
                          saving = false;
                          saved = ok;
                        });
                      }
                    },
            ),
          ),
        ]),
      ),
    );
  }

  Widget _change(String label, int before, int after) => MergeSemantics(
        child: Row(children: [
          Expanded(child: Text(label, style: T.label)),
          MoneyText(before, whole: true, style: T.w(T.cardTitle, 500, C.textMuted)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Icon(Icons.arrow_forward_rounded, size: 18, color: C.textMuted, semanticLabel: 'becomes'),
          ),
          MoneyText(after, whole: true, style: T.w(T.section, 700)),
        ]),
      );

  Widget _saved(BuildContext context, Budget b, TxnView v) {
    final part = v.pool, rest = -v.txn.amount - part;
    final who = v.decision!.heldFor.isEmpty ? 'someone else' : v.decision!.heldFor;
    final m = b.money;
    final sentence = [
      if (rest > 0) '${formatMoney(rest)} is set aside for $who.',
      m.isShort ? 'You are ${formatMoney(m.short)} short through ${shortDay(m.end)}.' : 'You can spend ${formatWhole(m.share)} a day through ${shortDay(m.end)}.',
    ].join(' ');
    return Scaffold(
      backgroundColor: C.accent,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(D.margin),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  child: Column(children: [
                    const PictureView(Picture.wallet, color: Color(0xFFDCE8FF), shade: C.accentDeep, size: 150),
                    const SizedBox(height: 28),
                    Text(
                      part == 0 ? "None of it's in your budget" : '${formatMoney(part)} is in your budget',
                      textAlign: TextAlign.center,
                      style: T.tabular(T.title),
                    ),
                    const SizedBox(height: 12),
                    Text(sentence, textAlign: TextAlign.center, style: T.w(T.cardTitle, 400, C.text)),
                  ]),
                ),
              ),
            ),
            if (savingFrom(b.data, b.money, part) case final x? when x >= 100) ...[SavingCard(amount: x, of: 'this', dark: true), const SizedBox(height: 16)],
            AppButton('Done', onPressed: () => Navigator.of(context).pop()),
            const SizedBox(height: 12),
            AppButton('Change it', kind: ButtonKind.accent, onPressed: () => setState(() => saved = false)),
          ]),
        ),
      ),
    );
  }
}

class _SplitBar extends StatelessWidget {
  const _SplitBar({required this.mine, required this.rest});
  final int mine, rest;

  @override
  Widget build(BuildContext context) => Column(children: [
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              height: 18,
              child: Row(children: [
                if (mine > 0) Expanded(flex: mine, child: const ColoredBox(color: C.accent, child: SizedBox.expand())),
                if (mine > 0 && rest > 0) const SizedBox(width: 3),
                if (rest > 0) Expanded(flex: rest, child: const ColoredBox(color: C.held, child: SizedBox.expand())),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('Yours ${formatMoney(mine)}', style: T.tabular(T.w(T.caption, 600, C.link)))),
          if (rest > 0) Text('Not yours ${formatMoney(rest)}', style: T.tabular(T.w(T.caption, 600, C.held))),
        ]),
      ]);
}
