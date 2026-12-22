import '../../data/models/card_item.dart';

/// How far ahead of a card's expiry a reminder fires.
enum ReminderKind {
  thirtyDays(30, 'A card in your vault expires within 30 days. Open Valey to review.'),
  sevenDays(7, 'A card in your vault expires within 7 days. Open Valey to review.'),
  expiryDay(0, 'A card in your vault expires today. Open Valey to review.');

  const ReminderKind(this.daysBefore, this.body);

  final int daysBefore;

  /// Deliberately generic: no card name, bank or digits, so nothing
  /// sensitive appears on the lock screen or in notification history.
  final String body;
}

class PlannedReminder {
  const PlannedReminder({required this.id, required this.at, required this.kind});

  final int id;

  /// Local wall-clock time the notification should appear.
  final DateTime at;
  final ReminderKind kind;

  @override
  String toString() => 'PlannedReminder($id, $at, ${kind.name})';
}

/// Decides which expiry reminders to schedule. Pure, so it's easy to test.
class ExpiryReminderPlan {
  const ExpiryReminderPlan._();

  /// Hour of day (local) reminders fire at.
  static const int fireHour = 9;

  /// Android allows a limited number of pending alarms per app.
  static const int maxReminders = 60;

  /// Reminders for [cards] that are still in the future at [now].
  ///
  /// Cards expiring on the same day share one notification, and each
  /// notification's text says only that *a* card is expiring.
  static List<PlannedReminder> build(Iterable<CardItem> cards, {required DateTime now}) {
    final byId = <int, PlannedReminder>{};
    for (final card in cards) {
      final expiry = card.expiryDate; // last day of the expiry month
      for (final kind in ReminderKind.values) {
        final at = DateTime(expiry.year, expiry.month, expiry.day - kind.daysBefore, fireHour);
        if (!at.isAfter(now)) continue;
        final id = _idFor(kind, at);
        byId.putIfAbsent(id, () => PlannedReminder(id: id, at: at, kind: kind));
      }
    }
    final list = byId.values.toList()..sort((a, b) => a.at.compareTo(b.at));
    return list.length > maxReminders ? list.sublist(0, maxReminders) : list;
  }

  /// Stable id per (kind, date), well inside the 32-bit range Android needs.
  static int _idFor(ReminderKind kind, DateTime at) =>
      (kind.index + 1) * 100000000 + (at.year % 100) * 10000 + at.month * 100 + at.day;
}
