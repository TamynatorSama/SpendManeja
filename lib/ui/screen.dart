import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../data/repository.dart';
import '../money/models.dart';
import 'theme.dart';
import 'widgets.dart';

/// A scrolling screen of budget numbers, with its loading and error states.
class BudgetScreen extends ConsumerWidget {
  const BudgetScreen({super.key, required this.builder, this.back = false, this.actions = const []});
  final List<Widget> Function(BuildContext context, WidgetRef ref, Budget b) builder;

  /// Pushed screens have a Back button and no floating nav below them.
  final bool back;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = ref.watch(budgetProvider);
    final body = SafeArea(
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (back) BackBar(actions: actions),
        Expanded(
          child: switch (budget) {
            AsyncValue(:final value?) => SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(D.margin, back ? 4 : 12, D.margin, back ? 40 : D.bottomPadding + MediaQuery.viewPaddingOf(context).bottom),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: builder(context, ref, value)),
              ),
            AsyncValue(error: != null) => ErrorPanel(onRetry: () => ref.invalidate(dataProvider)),
            _ => const LoadingPanel(),
          },
        ),
      ]),
    );
    return back ? Scaffold(body: body) : body;
  }
}

class BackBar extends StatelessWidget {
  const BackBar({super.key, this.label = 'Back', this.onBack, this.actions = const []});
  final String label;
  final VoidCallback? onBack;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(children: [
          LinkButton(label, onPressed: onBack ?? () => Navigator.of(context).maybePop()),
          const Spacer(),
          ...actions,
        ]),
      );
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.onRetry, this.message = 'Something went wrong while loading your numbers.'});
  final VoidCallback onRetry;
  final String message;
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(D.margin),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_rounded, size: 44, color: C.textMuted),
            const SizedBox(height: 16),
            Text(message, style: T.body, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            AppButton('Retry', onPressed: onRetry, expand: false),
          ]),
        ),
      );
}

class LoadingPanel extends StatelessWidget {
  const LoadingPanel({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(D.margin),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
            Skeleton(width: 180, height: 22),
            SizedBox(height: 16),
            Skeleton(width: 220, height: 72),
            SizedBox(height: 24),
            Skeleton(height: 220),
            SizedBox(height: 16),
            Skeleton(height: 96),
            SizedBox(height: 16),
            Skeleton(height: 96),
          ]),
        ),
      );
}

class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width = double.infinity, required this.height});
  final double width, height;
  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(height > 40 ? D.cardRadius : 10)),
      );
}

/// Saves, and says so when it didn't work.
Future<bool> saveRecords(BuildContext context, WidgetRef ref, List<Record> records, {List<Record> remove = const []}) async {
  try {
    await ref.read(repositoryProvider).save(records, remove: remove);
    return true;
  } on SaveFailed catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return false;
  }
}
