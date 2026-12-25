import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../data/link.dart';
import '../data/remote.dart';
import '../data/repository.dart';
import '../data/sync.dart';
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (back) BackBar(actions: actions),
          Expanded(
            child: switch (budget) {
              AsyncValue(:final value?) => RefreshIndicator(
                onRefresh: ref.read(syncProvider.notifier).syncNow,
                color: C.text,
                backgroundColor: C.raised,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(D.margin, back ? 4 : 12, D.margin, back ? 40 : D.bottomPadding + MediaQuery.viewPaddingOf(context).bottom),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (!back) StatusBanner(value), ...builder(context, ref, value)]),
                ),
              ),
              AsyncValue(error: final e?) => ErrorPanel(error: e, onRetry: () => ref.invalidate(dataProvider)),
              _ => const LoadingPanel(),
            },
          ),
        ],
      ),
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
    child: Row(
      children: [
        LinkButton(label, onPressed: onBack ?? () => Navigator.of(context).maybePop()),
        const Spacer(),
        ...actions,
      ],
    ),
  );
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.onRetry, this.error});
  final VoidCallback onRetry;
  final Object? error;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(D.margin),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 44, color: C.textMuted),
          const SizedBox(height: 16),
          Text(error is RemoteFailure ? '$error' : 'Something went wrong while loading your numbers.', style: T.body, textAlign: TextAlign.center),
          const SizedBox(height: 20),
          AppButton('Retry', onPressed: onRetry, expand: false),
        ],
      ),
    ),
  );
}

/// One line above every tab when something about the data needs saying:
/// syncing, offline, a bank to sign in to, a failed sync, or old data.
class StatusBanner extends ConsumerWidget {
  const StatusBanner(this.b, {super.key});
  final Budget b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(demoModeProvider)) return const SizedBox();
    final sync = ref.watch(syncProvider);
    final last = lastSynced(b.data);
    final updated = last == null ? null : 'Updated ${ago(last, ref.read(nowProvider)())}';
    final waiting = b.data.banks.where((x) => x.status == BankStatus.needsSignIn).firstOrNull;
    if (sync.busy) return _line(null, 'Syncing your banks', busy: true);
    if (sync.failure != null) {
      final offline = sync.failure!.kind == FailureKind.offline;
      return _line(
        offline ? Icons.cloud_off_rounded : Icons.error_rounded,
        [offline ? "You're offline" : sync.failure!.message, ?updated].join('. ').replaceAll('..', '.'),
        action: 'Retry',
        onAction: ref.read(syncProvider.notifier).syncNow,
      );
    }
    if (waiting != null) {
      return _line(Icons.lock_rounded, 'Sign in again to ${waiting.name}', action: 'Sign in', onAction: () => signInAgain(context, ref, waiting.id));
    }
    if (last != null && ref.read(nowProvider)().difference(last).inHours >= 1) return _line(Icons.schedule_rounded, updated!);
    return const SizedBox();
  }

  Widget _line(IconData? icon, String text, {bool busy = false, String? action, VoidCallback? onAction}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Container(
      key: const ValueKey('status-banner'),
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(18)),
      child: Row(
        children: [
          if (busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: C.link)) else Icon(icon, size: 18, color: C.textSoft),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(liveRegion: true, child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis, style: T.w(T.caption, 500, C.textBody))),
          ),
          if (action != null) LinkButton(action, onPressed: onAction),
        ],
      ),
    ),
  );
}

/// Plaid Link in update mode, then a sync.
Future<void> signInAgain(BuildContext context, WidgetRef ref, String bankId) => connectBank(context, ref, bankId: bankId);

/// Links a bank (or signs in to [bankId] again) and syncs. Says what went wrong if it didn't work.
Future<bool> connectBank(BuildContext context, WidgetRef ref, {String? bankId}) async {
  final sync = ref.read(syncProvider.notifier);
  try {
    if (!await linkBank(ref, bankId: bankId)) return false;
    await sync.syncNow();
    return true;
  } on RemoteFailure catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return false;
  }
}

class LoadingPanel extends StatelessWidget {
  const LoadingPanel({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(D.margin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Skeleton(width: 180, height: 22),
          SizedBox(height: 16),
          Skeleton(width: 220, height: 72),
          SizedBox(height: 24),
          Skeleton(height: 220),
          SizedBox(height: 16),
          Skeleton(height: 96),
          SizedBox(height: 16),
          Skeleton(height: 96),
        ],
      ),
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
