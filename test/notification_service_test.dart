import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valey/core/notifications/expiry_reminder_plan.dart';
import 'package:valey/core/notifications/notification_service.dart';
import 'package:valey/data/database/database_helper.dart';
import 'package:valey/data/models/card_item.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final originalIsAndroid = NotificationService.isAndroid;
  late DatabaseHelper db;
  late NotificationService service;
  late List<MethodCall> calls;
  late bool notificationsEnabled;

  CardItem futureCard() {
    final futureYear = DateTime.now().year + 2;
    return CardItem(
      cardLabel: 'HDFC Regalia',
      cardNumber: '4111111111111111',
      expiryMonth: 6,
      expiryYear: futureYear,
      cvv: '123',
    );
  }

  setUp(() {
    calls = [];
    notificationsEnabled = false;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    NotificationService.isAndroid = true;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'initialize':
          return true;
        case 'areNotificationsEnabled':
          return notificationsEnabled;
        case 'requestNotificationsPermission':
          return true;
        default:
          return null;
      }
    });
    db = DatabaseHelper.forTesting(path: inMemoryDatabasePath);
    service = NotificationService.forTesting(db: db);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    NotificationService.isAndroid = originalIsAndroid;
    debugDefaultTargetPlatformOverride = null;
    await db.close();
  });

  test('initialize passes Android settings and runs once', () async {
    await service.initialize();
    await service.initialize();

    expect(calls.map((c) => c.method), ['initialize']);
    expect(calls.single.arguments, {'defaultIcon': '@mipmap/ic_launcher'});
  });

  test('syncExpiryReminders schedules private UTC reminders and asks permission once', () async {
    final card = futureCard();
    final now = DateTime.now();
    final expectedPlan = ExpiryReminderPlan.build([card], now: now);

    await service.syncExpiryReminders([card], now: now);

    expect(calls.where((c) => c.method == 'initialize'), hasLength(1));
    expect(calls.where((c) => c.method == 'cancelAll'), hasLength(1));
    expect(calls.where((c) => c.method == 'areNotificationsEnabled'), hasLength(1));
    expect(calls.where((c) => c.method == 'requestNotificationsPermission'), hasLength(1));

    final scheduled = calls.where((c) => c.method == 'zonedSchedule').toList();
    expect(scheduled, hasLength(expectedPlan.length));

    for (var i = 0; i < scheduled.length; i++) {
      final args = Map<String, Object?>.from(scheduled[i].arguments as Map);
      final expected = expectedPlan[i];
      final expectedUtc = expected.at.toUtc();
      String two(int n) => n.toString().padLeft(2, '0');
      final expectedDateStr =
          '${expectedUtc.year}-${two(expectedUtc.month)}-${two(expectedUtc.day)}'
          'T${two(expectedUtc.hour)}:${two(expectedUtc.minute)}:${two(expectedUtc.second)}';

      expect(args['id'], expected.id);
      expect(args['title'], 'Valey');
      expect(args['body'], expected.kind.body);
      expect(args['body'].toString(), isNot(contains('Regalia')));
      expect(args['body'].toString(), isNot(contains('4111')));
      expect(args['timeZoneName'], 'Etc/UTC');
      expect(args['scheduledDateTime'], expectedDateStr);

      final specifics = Map<String, Object?>.from(args['platformSpecifics'] as Map);
      expect(specifics['channelId'], 'valey_card_expiry');
      expect(specifics['scheduleMode'], 'inexactAllowWhileIdle');
      expect(specifics['visibility'], NotificationVisibility.secret.index);
    }

    calls.clear();
    await service.syncExpiryReminders([card], now: now);

    expect(calls.where((c) => c.method == 'initialize'), isEmpty);
    expect(calls.where((c) => c.method == 'cancelAll'), hasLength(1));
    expect(calls.where((c) => c.method == 'areNotificationsEnabled'), isEmpty);
    expect(calls.where((c) => c.method == 'requestNotificationsPermission'), isEmpty);
    expect(calls.where((c) => c.method == 'zonedSchedule'), hasLength(expectedPlan.length));
  });

  test('syncExpiryReminders cancels existing reminders when vault has no cards', () async {
    await service.syncExpiryReminders([]);

    expect(calls.map((c) => c.method), ['initialize', 'cancelAll']);
  });
}
