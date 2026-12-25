import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../data/remote.dart';
import '../ui/pictures.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final email = TextEditingController(), password = TextEditingController();
  bool welcome = true, busy = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(remoteProvider)!.signIn(email.text.trim(), password.text);
    } on RemoteFailure catch (e) {
      error = e.message;
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: welcome,
        onPopInvokedWithResult: (popped, _) => popped ? null : setState(() => welcome = true),
        child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.all(D.margin),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight - 2 * D.margin),
                child: IntrinsicHeight(child: welcome ? _welcome() : _form()),
              ),
            ),
          ),
        ),
        ),
      );

  Widget _welcome() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Spacer(),
        const Center(child: PictureView(Picture.wallet, color: C.chart, shade: C.accentDeep, size: 160)),
        const Spacer(),
        Text('Know what you can spend today', style: T.title),
        const SizedBox(height: 12),
        Text('SpendManeja reads your banks, holds back what your bills need, and gives you one number a day.', style: T.body),
        const SizedBox(height: 28),
        if (ref.watch(remoteProvider) == null)
          Text('This build has no Supabase project. See "Run the app" in the README.', style: T.w(T.body, 500, C.bad))
        else
          AppButton('Get started', onPressed: () => setState(() => welcome = false)),
        if (kDebugMode) ...[
          const SizedBox(height: 12),
          AppButton('Use demo data', kind: ButtonKind.secondary, onPressed: () => ref.read(demoModeProvider.notifier).set(true)),
        ],
      ]);

  Widget _form() => AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(alignment: Alignment.centerLeft, child: LinkButton('Back', onPressed: () => setState(() => welcome = true))),
          const SizedBox(height: 12),
          Text('Sign in', style: T.title),
          const SizedBox(height: 24),
          AppField(
            label: 'Email',
            controller: email,
            fill: C.surface,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            onChanged: (_) => setState(() => error = null),
          ),
          const SizedBox(height: 16),
          AppField(
            label: 'Password',
            controller: password,
            fill: C.surface,
            obscure: true,
            autofillHints: const [AutofillHints.password],
            onChanged: (_) => setState(() => error = null),
            error: error,
          ),
          const Spacer(),
          const SizedBox(height: 24),
          AppButton('Sign in', busy: busy, onPressed: email.text.trim().isEmpty || password.text.isEmpty ? null : _signIn),
        ]),
      );
}
