import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:plaid_link_flutter/plaid_link_flutter.dart';

import 'providers.dart';
import 'remote.dart';

typedef Linked = ({String publicToken, String bankName});

/// Opens Plaid Link. Null when I close it without finishing.
typedef OpenLink = Future<Linked?> Function(String linkToken);

/// Replaced in tests, where Plaid's own screens can't run.
final openLinkProvider = Provider<OpenLink>((ref) => _openPlaidLink);

Future<Linked?> _openPlaidLink(String linkToken) async {
  final done = Completer<Linked?>();
  final session = await createPlaidLinkSession(LinkTokenConfiguration(
    token: linkToken,
    onSuccess: (s) => done.complete((publicToken: s.publicToken, bankName: s.metadata.institution?.name ?? 'Bank')),
    onExit: (e) => e.error == null
        ? done.complete(null)
        : done.completeError(RemoteFailure(FailureKind.other, e.error!.displayMessage ?? "Your bank didn't connect. Check your bank username and password, then try again.")),
    onEvent: (_) {},
  ));
  await session.open();
  return done.future;
}

/// Links a new bank, or signs in again to [bankId]. True when it worked.
Future<bool> linkBank(WidgetRef ref, {String? bankId}) async {
  final remote = ref.read(remoteProvider)!;
  final open = ref.read(openLinkProvider);
  final token = (await remote.call('link-token', {'bank_id': ?bankId}))['link_token'] as String;
  final Linked? linked;
  try {
    linked = await open(token);
  } on PlaidLinkException {
    throw const RemoteFailure(FailureKind.other, "Plaid couldn't open. Try again.");
  }
  if (linked == null) return false;
  // In update mode the bank keeps its saved connection.
  if (bankId == null) await remote.call('exchange', {'public_token': linked.publicToken, 'name': linked.bankName});
  return true;
}
