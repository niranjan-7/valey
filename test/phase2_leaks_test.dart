import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/notifications/expiry_reminder_plan.dart';
import 'package:valey/core/security/auto_lock_guard.dart';
import 'package:valey/core/security/clipboard_butler.dart';
import 'package:valey/core/security/secure_pdf.dart';
import 'package:valey/data/models/card_item.dart';
import 'package:valey/features/documents/attachment_picker.dart';
import 'package:valey/main.dart';

CardItem _card(int month, int year, {String label = 'Regalia'}) => CardItem(
      cardLabel: label,
      cardNumber: '4111111111111111',
      expiryMonth: month,
      expiryYear: year,
      cvv: '123',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('attachments', () {
    test('file type is detected from the content, not the name', () {
      Uint8List b(List<int> v) => Uint8List.fromList(v);
      expect(AttachmentPicker.detectMime(b([0x25, 0x50, 0x44, 0x46, 0x2D])), 'application/pdf');
      expect(AttachmentPicker.detectMime(b([0x89, 0x50, 0x4E, 0x47, 0x0D])), 'image/png');
      expect(AttachmentPicker.detectMime(b([0xFF, 0xD8, 0xFF, 0xE0])), 'image/jpeg');
      expect(AttachmentPicker.detectMime(b([0x50, 0x4B, 0x03, 0x04])), isNull); // a zip
      expect(AttachmentPicker.detectMime(b([])), isNull);
      expect(AttachmentPicker.maxBytes, 25 * 1024 * 1024);
    });
  });

  group('auto-lock grace', () {
    test('is 20s normally and 3 minutes while a system screen is open; always restored', () async {
      expect(AutoLockGuard.currentGrace, const Duration(seconds: 20));
      await AutoLockGuard.runExtended(() async {
        expect(AutoLockGuard.currentGrace, const Duration(minutes: 3));
        await AutoLockGuard.runExtended(() async {
          expect(AutoLockGuard.currentGrace, const Duration(minutes: 3));
        });
        expect(AutoLockGuard.currentGrace, const Duration(minutes: 3)); // outer still active
      });
      expect(AutoLockGuard.currentGrace, const Duration(seconds: 20));

      await expectLater(
        AutoLockGuard.runExtended<void>(() async => throw StateError('picker failed')),
        throwsStateError,
      );
      expect(AutoLockGuard.currentGrace, const Duration(seconds: 20)); // even after an error
    });
  });

  group('expiry reminders', () {
    final now = DateTime(2026, 11, 25, 12);

    test('a card expiring in months gets 30-day, 7-day and expiry-day reminders at 9am', () {
      // Expires end of March 2027.
      final plan = ExpiryReminderPlan.build([_card(3, 2027)], now: now);
      expect(plan.map((r) => r.kind), [ReminderKind.thirtyDays, ReminderKind.sevenDays, ReminderKind.expiryDay]);
      expect(plan[0].at, DateTime(2027, 3, 1, 9));
      expect(plan[1].at, DateTime(2027, 3, 24, 9));
      expect(plan[2].at, DateTime(2027, 3, 31, 9));
    });

    test('reminders already in the past are skipped; an expired card gets none', () {
      // Expires end of Nov 2026, 5 days from now: only the expiry-day one is left.
      final soon = ExpiryReminderPlan.build([_card(11, 2026)], now: now);
      expect(soon.map((r) => r.kind), [ReminderKind.expiryDay]);

      final expired = ExpiryReminderPlan.build([_card(1, 2026)], now: now);
      expect(expired, isEmpty);
    });

    test('cards expiring the same month share notifications; texts never reveal card details', () {
      final plan = ExpiryReminderPlan.build(
        [_card(6, 2027, label: 'HDFC Regalia'), _card(6, 2027, label: 'Amex Gold')],
        now: now,
      );
      expect(plan, hasLength(3)); // not 6
      for (final r in plan) {
        final text = r.kind.body;
        expect(text, isNot(contains('HDFC')));
        expect(text, isNot(contains('Amex')));
        expect(text, isNot(contains('4111')));
        expect(text, isNot(contains('1111')));
      }
    });

    test('ids are unique and fit in 32 bits; output is time-ordered and capped', () {
      final cards = [for (var m = 1; m <= 12; m++) _card(m, 2027), for (var m = 1; m <= 12; m++) _card(m, 2028)];
      final plan = ExpiryReminderPlan.build(cards, now: now);
      expect(plan.map((r) => r.id).toSet(), hasLength(plan.length));
      expect(plan.every((r) => r.id > 0 && r.id < 2147483647), isTrue);
      for (var i = 1; i < plan.length; i++) {
        expect(plan[i].at.isBefore(plan[i - 1].at), isFalse);
      }
      expect(plan.length, lessThanOrEqualTo(ExpiryReminderPlan.maxReminders));
    });
  });

  group('clipboard (native Android path)', () {
    const channel = MethodChannel('io.github.niranjan_7.valey/clipboard');
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      ClipboardButler.useNativeChannel = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'clearIfMine' ? true : null;
      });
    });

    tearDown(() async {
      await ClipboardButler.instance.clearIfUnchanged();
      ClipboardButler.useNativeChannel = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    test('copies through the sensitive channel and clears only Valey\'s own clip', () async {
      await ClipboardButler.instance.copySensitive(text: '4111 1111 1111 1111', label: 'Card number');
      expect(calls.map((c) => c.method), ['copySensitive']);
      expect(calls.single.arguments, {'text': '4111 1111 1111 1111'});
      expect(ClipboardButler.instance.hasActiveSensitiveClip, isTrue);

      await ClipboardButler.instance.clearIfUnchanged();
      expect(calls.map((c) => c.method), ['copySensitive', 'clearIfMine']);
      expect(ClipboardButler.instance.hasActiveSensitiveClip, isFalse);
    });

    test('a wipe that came due while the app was asleep happens on resume', () async {
      await ClipboardButler.instance.copySensitive(text: 'secret', timeoutSeconds: 0);
      // The timer may not have run (app asleep); resuming must still clear.
      await ClipboardButler.instance.onAppResumed();
      await ClipboardButler.instance.onAppResumed(); // idempotent
      expect(calls.where((c) => c.method == 'clearIfMine'), isNotEmpty);
      expect(ClipboardButler.instance.clearAt, isNull);
    });

    test('resuming before the deadline leaves the clip alone', () async {
      await ClipboardButler.instance.copySensitive(text: 'secret', timeoutSeconds: 600);
      await ClipboardButler.instance.onAppResumed();
      expect(calls.where((c) => c.method == 'clearIfMine'), isEmpty);
      expect(ClipboardButler.instance.hasActiveSensitiveClip, isTrue);
    });

    test('falls back to the plain clipboard if the native side is missing', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      String? plain;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') plain = (call.arguments as Map)['text'] as String?;
        return null;
      });
      await ClipboardButler.instance.copySensitive(text: 'fallback');
      expect(plain, 'fallback');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
  });

  group('secure PDF channel', () {
    const channel = MethodChannel('io.github.niranjan_7.valey/pdf');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    test('open, render and close go through the native channel', () async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'open':
            return {'id': 7, 'pageCount': 3};
          case 'render':
            expect((call.arguments as Map)['id'], 7);
            return Uint8List.fromList([1, 2, 3]);
          default:
            return null;
        }
      });
      final s = await SecurePdfSession.open(Uint8List.fromList([0x25, 0x50, 0x44, 0x46]));
      expect(s.pageCount, 3);
      expect(await s.renderPage(1, 800), [1, 2, 3]);
      await s.close();
      await s.close(); // idempotent
      expect(() => s.renderPage(0, 800), throwsStateError);
      expect(calls, ['open', 'render', 'close']);
    });

    test('an unreadable PDF gives a friendly message', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'PDF', message: 'bad xref'),
      );
      await expectLater(
        SecurePdfSession.open(Uint8List(4)),
        throwsA(isA<PdfOpenException>().having((e) => e.message, 'message', contains('can\'t be opened'))),
      );
    });
  });

  testWidgets('while a system screen is open the vault waits longer, but still locks', (tester) async {
    await tester.pumpWidget(const ValeyApp());
    await tester.pump(const Duration(milliseconds: 300));
    valeyNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('HELD SCREEN'))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final binding = tester.binding;
    await AutoLockGuard.runExtended(() async {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 60)); // would have locked at 20s
      expect(valeyNavigatorKey.currentState!.canPop(), isTrue, reason: 'still open during the extended grace');
      await tester.pump(const Duration(minutes: 3)); // now past the extended grace
      expect(valeyNavigatorKey.currentState!.canPop(), isFalse, reason: 'locked once the extended grace ends');
    });
  });

  testWidgets('locking the vault closes every open screen and dialog', (tester) async {
    await tester.pumpWidget(const ValeyApp());
    await tester.pump(const Duration(milliseconds: 300));

    // A screen holding "sensitive" content, pushed on top of the home screen.
    valeyNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('SECRET CARD DETAILS'))),
    );
    await tester.pump(); // build the pushed route before time advances
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('SECRET CARD DETAILS'), findsOneWidget);

    // Send the app to the background and wait out the grace period.
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 21)); // grace period ends: vault locks
    expect(valeyNavigatorKey.currentState!.canPop(), isFalse, reason: 'only the home route should remain');

    // Flutter draws no frames while paused, so the closing animation finishes
    // once the user comes back, exactly as on a real phone.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('SECRET CARD DETAILS', skipOffstage: false), findsNothing);
  });
}
