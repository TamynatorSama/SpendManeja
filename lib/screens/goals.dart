import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../data/repository.dart';
import '../money/day.dart';
import '../money/engine.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'expenses.dart' show effectLine;
import 'plan.dart' show goalsSince;

class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) => BudgetScreen(
        builder: (context, ref, b) => [
          Row(children: [
            Expanded(child: Text('Goals', style: T.title)),
            LinkButton('Add goal', onPressed: () => _showGoalSheet(context, null)),
          ]),
          const SizedBox(height: 16),
          if (b.data.goals.isEmpty)
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const PictureView(Picture.coins, color: C.held, shade: Color(0xFF654A22)),
                const SizedBox(height: 12),
                Text('Save for something', style: T.section),
                const SizedBox(height: 4),
                Text('Money you put in a goal stays in your bank, but leaves your daily number.', style: T.body),
                const SizedBox(height: 16),
                AppButton('Add a goal', onPressed: () => _showGoalSheet(context, null)),
              ]),
            )
          else ...[
            if (b.money.spendable >= 100) ...[
              AppCard(
                color: C.accent,
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${formatWhole(b.money.spendable)} to spend', style: T.tabular(T.w(T.section, 700, C.text))),
                      Text('Want to save some of it?', style: T.w(T.body, 400, C.text)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  AppButton('Save', height: 44, expand: false, onPressed: () => showSaveSheet(context)),
                ]),
              ),
              const SizedBox(height: 12),
            ],
            for (final (i, g) in b.data.goals.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              _GoalCard(g, b, C.goals[i % C.goals.length]),
            ],
          ],
        ],
      );
}

class _GoalCard extends StatefulWidget {
  const _GoalCard(this.g, this.b, this.tone);
  final Goal g;
  final Budget b;
  final ({Color card, Color accent, Color track}) tone;
  @override
  State<_GoalCard> createState() => _GoalCardState();
}

class _GoalCardState extends State<_GoalCard> {
  bool history = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.g, tone = widget.tone;
    final saved = widget.b.money.goalSaved[g.id] ?? 0;
    final int added = goalsSince(widget.b.data, widget.b.money.today, g.id).clamp(0, max<int>(0, saved));
    final entries = widget.b.data.goalEntries.where((e) => e.goalId == g.id).toList()..sort((a, c) => c.at.compareTo(a.at));
    final target = max(1, g.target);
    return AppCard(
      color: tone.card,
      radius: 32,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.w(T.cardTitle, 700, C.text)),
              const SizedBox(height: 4),
              MoneyText(saved, style: T.title.copyWith(color: tone.accent)),
              Text('of ${formatMoney(g.target)}${g.by == null ? '' : ' by ${shortDay(g.by!)}, ${g.by!.year}'}', style: T.tabular(T.w(T.body, 400, C.textBody))),
            ]),
          ),
          PictureView(pictureFor(g), color: tone.accent, shade: tone.track, size: 76),
        ]),
        const SizedBox(height: 14),
        ProgressBar(value: (saved - added) / target, extra: added / target, color: tone.accent, track: tone.track, height: 14),
        const SizedBox(height: 8),
        Text(
          [
            saved >= g.target ? 'You reached it' : '${formatMoney(g.target - saved)} to go',
            if (added > 0) '${formatMoney(added)} added this month',
          ].join(', '),
          style: T.tabular(T.w(T.caption, 500, C.textBody)),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: AppButton('Add money', height: 48, onPressed: () => showSaveSheet(context, goal: g))),
          const SizedBox(width: 4),
          LinkButton('History', color: tone.accent, onPressed: () => setState(() => history = !history)),
          LinkButton('Edit', color: tone.accent, onPressed: () => _showGoalSheet(context, g)),
        ]),
        if (history) ...[
          const SizedBox(height: 8),
          if (entries.isEmpty) Text('Nothing added yet.', style: T.caption),
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(child: Text('${e.amount < 0 ? 'Taken out' : 'Added'} ${shortDay(Day.of(e.at))}', style: T.w(T.body, 400, C.textBody))),
                MoneyText(e.amount, plus: true, style: T.w(T.body, 600, C.text)),
              ]),
            ),
          if (saved > 0) LinkButton('Take money out', color: tone.accent, onPressed: () => showSaveSheet(context, goal: g, takeOut: true)),
        ],
      ]),
    );
  }
}

Future<void> _showGoalSheet(BuildContext context, Goal? goal) => showAppSheet(context, (_) => _GoalSheet(goal));

class _GoalSheet extends ConsumerStatefulWidget {
  const _GoalSheet(this.goal);
  final Goal? goal;
  @override
  ConsumerState<_GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends ConsumerState<_GoalSheet> {
  late final name = TextEditingController(text: widget.goal?.name);
  late final target = TextEditingController(text: widget.goal == null ? '' : formatMoney(widget.goal!.target).replaceAll(RegExp(r'[$,]'), ''));
  late Day? by = widget.goal?.by;
  bool confirmDelete = false;

  @override
  void dispose() {
    name.dispose();
    target.dispose();
    super.dispose();
  }

  Future<void> _done(List<Record> save, [List<Record> remove = const []]) async {
    if (await saveRecords(context, ref, save, remove: remove) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.goal;
    final b = ref.read(budgetProvider).requireValue;
    final saved = g == null ? 0 : b.money.goalSaved[g.id] ?? 0;
    final cents = parseMoney(target.text) ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetHeader(g == null ? 'Add goal' : 'Edit goal'),
      AppField(label: 'Name', controller: name, hint: 'Emergency fund', onChanged: (_) => setState(() {})),
      const SizedBox(height: 14),
      AppField(label: 'Target', controller: target, money: true, onChanged: (_) => setState(() {})),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: Text(by == null ? 'No date set' : 'By ${dayLabel(by!)}, ${by!.year}', style: T.body)),
        if (by != null) LinkButton('Clear', onPressed: () => setState(() => by = null)),
        LinkButton(by == null ? 'Add a date' : 'Change', onPressed: () async {
          final today = ref.read(todayProvider);
          // Otherwise the keyboard comes back afterwards and covers Save.
          FocusManager.instance.primaryFocus?.unfocus();
          final d = await showDatePicker(
            context: context,
            initialDate: (by != null && by! > today ? by! : today + 90).toDateTime(),
            firstDate: today.toDateTime(),
            lastDate: (today + 3650).toDateTime(),
            currentDate: today.toDateTime(),
          );
          if (d != null) setState(() => by = Day(d.year, d.month, d.day));
        }),
      ]),
      const SizedBox(height: 16),
      if (confirmDelete)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(saved > 0 ? '${formatMoney(saved)} goes back into your budget. Tap Delete again to confirm.' : 'Tap Delete again to confirm.', style: T.w(T.body, 500, C.bad)),
        ),
      Row(children: [
        if (g != null) ...[
          Expanded(
            child: AppButton('Delete', color: C.badFill, textColor: C.bad, onPressed: () {
              if (!confirmDelete) return setState(() => confirmDelete = true);
              _done([if (saved != 0) GoalEntry(id: newId(), goalId: g.id, amount: -saved, at: ref.read(nowProvider)())], [g]);
            }),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: AppButton(
            'Save',
            onPressed: name.text.trim().isEmpty || cents <= 0
                ? null
                : () => _done([Goal(id: g?.id ?? newId(), name: name.text.trim(), target: cents, by: by, position: g?.position ?? b.data.goals.fold(0, (p, x) => max(p, x.position + 1)))]),
          ),
        ),
      ]),
    ]);
  }
}

/// Put money into goals, or take it out of one.
Future<void> showSaveSheet(BuildContext context, {Goal? goal, bool takeOut = false, int suggested = 0}) =>
    showAppSheet(context, (_) => _SaveSheet(goal: goal, takeOut: takeOut, suggested: suggested));

class _SaveSheet extends ConsumerStatefulWidget {
  const _SaveSheet({this.goal, required this.takeOut, required this.suggested});
  final Goal? goal;
  final bool takeOut;
  final int suggested;
  @override
  ConsumerState<_SaveSheet> createState() => _SaveSheetState();
}

class _SaveSheetState extends ConsumerState<_SaveSheet> {
  late final Budget b = ref.read(budgetProvider).requireValue;
  late final goals = widget.goal == null ? b.data.goals : [widget.goal!];
  late final int available = max(0, widget.takeOut ? b.money.goalSaved[widget.goal!.id] ?? 0 : b.money.spendable);
  late final cents = {for (final g in goals) g.id: 0};
  late final fields = {for (final g in goals) g.id: TextEditingController()};
  bool percent = false;

  @override
  void initState() {
    super.initState();
    if (widget.suggested > 0 && goals.isNotEmpty) _set(goals.first.id, min(widget.suggested, available));
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  int get total => cents.values.fold(0, (s, v) => s + v);

  void _set(String id, int value, {bool field = true}) {
    cents[id] = value;
    if (field) fields[id]!.text = _text(value);
  }

  String _text(int value) {
    if (value == 0) return '';
    if (!percent) return formatMoney(value).replaceAll(RegExp(r'[$,]'), '');
    return available == 0 ? '' : '${(value * 100 / available).round()}';
  }

  List<Record> get _entries => [
        for (final e in cents.entries)
          if (e.value > 0) GoalEntry(id: newId(), goalId: e.key, amount: widget.takeOut ? -e.value : e.value, at: ref.read(nowProvider)()),
      ];

  @override
  Widget build(BuildContext context) {
    final after = computeMoney(applyChanges(b.data, _entries, const []), b.money.today);
    final tooMuch = total > available;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetHeader(widget.takeOut ? 'Take money out' : (widget.goal == null ? 'Save some of it' : 'Add to ${widget.goal!.name}')),
      Text(
        widget.takeOut ? '${formatMoney(available)} is saved in ${widget.goal!.name}.' : '${formatWhole(available)} is free to save through ${shortDay(b.money.end)}.',
        style: T.tabular(T.body),
      ),
      const SizedBox(height: 14),
      Segmented(
        track: C.background,
        options: const {false: 'Dollars', true: 'Percent'},
        value: percent,
        onChanged: (v) => setState(() {
          percent = v;
          cents.forEach((id, value) => fields[id]!.text = _text(value));
        }),
      ),
      for (final g in goals) ...[
        const SizedBox(height: 18),
        AppField(
          label: g.name,
          controller: fields[g.id],
          money: !percent,
          digits: percent,
          suffix: percent ? '%' : null,
          onChanged: (t) => setState(() => _set(g.id, percent ? available * (int.tryParse(t) ?? 0) ~/ 100 : parseMoney(t) ?? 0, field: false)),
        ),
        Slider(
          value: cents[g.id]!.clamp(0, available).toDouble(),
          max: max(1, available).toDouble(),
          semanticFormatterCallback: (x) => formatWhole(x.round()),
          onChanged: available == 0 ? null : (x) => setState(() => _set(g.id, x.round() >= available ? available : floorDollars(x.round()))),
        ),
      ],
      const SizedBox(height: 8),
      Semantics(
        liveRegion: true,
        child: Text(
          tooMuch ? 'That is more than the ${formatMoney(available)} you have for this.' : effectLine(b.money, after),
          key: const ValueKey('effect'),
          style: T.tabular(tooMuch ? T.w(T.body, 500, C.bad) : T.body),
        ),
      ),
      const SizedBox(height: 16),
      AppButton(
        total == 0 ? 'Enter an amount' : '${widget.takeOut ? 'Take out' : 'Save'} ${formatMoney(total)}',
        onPressed: total == 0 || tooMuch
            ? null
            : () async {
                if (await saveRecords(context, ref, _entries) && context.mounted) Navigator.of(context).pop();
              },
      ),
    ]);
  }
}
