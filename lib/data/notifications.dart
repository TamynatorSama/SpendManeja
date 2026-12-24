import 'package:flutter_local_notifications/flutter_local_notifications.dart' hide Day;

import '../money/alerts.dart';
import '../money/day.dart';
import '../money/engine.dart';
import 'supabase_repository.dart';

/// The phone's notifications.
class PhoneNotifications {
  PhoneNotifications._(this._plugin);
  final FlutterLocalNotificationsPlugin _plugin;

  /// Where a tapped notification goes.
  void Function(String route)? onOpen;

  /// Set when tapping a notification started the app.
  String? launchRoute;

  static Future<PhoneNotifications> start() async {
    final plugin = FlutterLocalNotificationsPlugin();
    final phone = PhoneNotifications._(plugin);
    await plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notification')),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload != null) phone.onOpen?.call(r.payload!);
      },
    );
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) phone.launchRoute = launch!.notificationResponse?.payload;
    return phone;
  }

  /// Asks Android to allow notifications. Does nothing once I've answered.
  Future<void> ask() async => _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();

  Future<void> show(Alert a) => _plugin.show(
        id: _idOf(a.id),
        title: a.title,
        body: a.body,
        payload: a.route,
        notificationDetails: const NotificationDetails(
          // Private: the lock screen hides the amounts when I hide sensitive content.
          android: AndroidNotificationDetails('alerts', 'Alerts', channelDescription: 'Deposits, payments due and banks to sign in to', importance: Importance.high, priority: Priority.high, visibility: NotificationVisibility.private),
        ),
      );

  /// The same number for the same alert, also after a restart.
  static int _idOf(String id) => id.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x7fffffff);
}

/// The alerts, plus one when the history that setup waits for is ready.
List<Alert> phoneAlerts(SupabaseRepository repository, bool ready) {
  final d = repository.data;
  if (d.settings.startedAt == null) {
    return [
      if (ready && d.banks.isNotEmpty) const Alert(AlertKind.numbers, id: 'setup-ready', title: 'Your history is ready', body: 'Come back to finish setting up.', route: '/setup'),
    ];
  }
  return findAlerts(d, computeMoney(d, Day.of(DateTime.now())));
}

/// Shows each alert once. With no [phone], only remembers them, because the app is on screen.
Future<void> announce(SupabaseRepository repository, bool ready, PhoneNotifications? phone) async {
  const name = '_notified';
  final alerts = phoneAlerts(repository, ready);
  final seen = await repository.store.readSet(name);
  for (final a in alerts) {
    if (!seen.contains(a.id)) await phone?.show(a);
  }
  // Forgetting the ones that are over lets them come back later.
  await repository.store.writeSet(name, {for (final a in alerts) a.id});
}
