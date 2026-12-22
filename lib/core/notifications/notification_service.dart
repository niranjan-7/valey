import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import '../../data/database/database_helper.dart';
import '../../data/models/card_item.dart';
import 'expiry_reminder_plan.dart';

/// Schedules private card-expiry reminders.
///
/// Notifications never name a card (see [ReminderKind.body]) and are marked
/// secret, so they stay hidden on the lock screen. They're scheduled with
/// inexact alarms, which need no special permission, and may fire a little
/// late when the phone is dozing.
class NotificationService {
  NotificationService._({DatabaseHelper? db}) : _db = db ?? DatabaseHelper.instance;
  static final NotificationService instance = NotificationService._();

  @visibleForTesting
  factory NotificationService.forTesting({DatabaseHelper? db}) => NotificationService._(db: db);

  @visibleForTesting
  static bool isAndroid = !kIsWeb && Platform.isAndroid;

  static const String _permissionAskedKey = 'notification_permission_asked';
  static const String _channelId = 'valey_card_expiry';

  final DatabaseHelper _db;
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    _initialized = true;
  }

  /// Replaces all pending reminders with the ones [cards] need. Call after
  /// unlocking and whenever cards change. Never throws.
  Future<void> syncExpiryReminders(List<CardItem> cards, {DateTime? now}) async {
    if (!isAndroid) return;
    try {
      await initialize();
      await _plugin.cancelAll();
      if (cards.isEmpty) return;

      await _askPermissionOnce();

      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Card expiry reminders',
          channelDescription: 'A private heads-up before a card in your vault expires',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          category: AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.secret,
        ),
      );

      final plan = ExpiryReminderPlan.build(cards, now: now ?? DateTime.now());
      for (final r in plan) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: 'Valey',
          body: r.kind.body,
          scheduledDate: tz.TZDateTime.from(r.at, tz.UTC), // an exact instant; no time zone database needed
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (_) {
      // Reminders are a convenience; never let them break the vault.
    }
  }

  /// Android 13+ needs the user's OK to show notifications. Ask once, the
  /// first time there's a card to remind about.
  Future<void> _askPermissionOnce() async {
    final asked = await _db.getSetting(_permissionAskedKey);
    if (asked == 'true') return;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (await android?.areNotificationsEnabled() != true) {
      await android?.requestNotificationsPermission();
    }
    await _db.setSetting(_permissionAskedKey, 'true');
  }
}
