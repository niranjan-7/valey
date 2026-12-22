import '../../../data/models/card_item.dart';
import 'card_number.dart';
import 'card_text_parser.dart';

/// What a finished scan found. Anything missing is left for the user to type.
class ScanResult {
  const ScanResult({required this.number, required this.network, this.expiryMonth, this.expiryYear, this.name});

  final String number;
  final CardNetwork network;
  final int? expiryMonth;

  /// Four digits.
  final int? expiryYear;
  final String? name;
}

/// How far a scan has got, for the on-screen checklist.
class ScanProgress {
  const ScanProgress({this.numberSeen = false, this.numberConfirmed = false, this.expiryConfirmed = false, this.nameFound = false});

  /// A plausible number was seen, but not often enough yet to trust.
  final bool numberSeen;
  final bool numberConfirmed;
  final bool expiryConfirmed;
  final bool nameFound;
}

/// Decides when a live scan has seen enough to trust.
///
/// A single camera frame can misread a digit and still pass the checksum by
/// luck, so nothing is accepted from one frame. A number counts only once the
/// *same* number has been read in several frames; the expiry likewise. After
/// the number is confirmed, the scan waits a few seconds for the expiry, then
/// finishes without it and leaves that for the user to type.
class ScanSession {
  ScanSession({
    this.numberHitsNeeded = 3,
    this.expiryHitsNeeded = 2,
    this.expiryGrace = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final int numberHitsNeeded;
  final int expiryHitsNeeded;
  final Duration expiryGrace;
  final DateTime Function() _now;

  final Map<String, int> _numberHits = {};
  final Map<ExpiryCandidate, int> _expiryHits = {};
  final Map<String, int> _nameHits = {};
  DateTime? _numberConfirmedAt;
  ScanResult? _result;

  ScanResult? get result => _result;
  bool get isDone => _result != null;

  /// Counts what one frame found. Returns the result once the scan is done.
  ScanResult? add(CardTextReading reading) {
    if (_result != null) return _result;

    for (final n in reading.numbers.toSet()) {
      _numberHits[n] = (_numberHits[n] ?? 0) + 1;
    }
    for (final e in reading.expiries.toSet()) {
      // Dates next to "VALID THRU" count double against "member since" dates.
      _expiryHits[e] = (_expiryHits[e] ?? 0) + (e.labelled ? 2 : 1);
    }
    final name = reading.name;
    if (name != null) _nameHits[name] = (_nameHits[name] ?? 0) + 1;

    final number = _confirmedNumber();
    if (number != null) _numberConfirmedAt ??= _now();
    if (number == null) return null;

    final expiry = _confirmedExpiry();
    final waitedLongEnough = _now().difference(_numberConfirmedAt!) >= expiryGrace;
    if (expiry == null && !waitedLongEnough) return null;

    _result = ScanResult(
      number: number,
      network: CardNumber.detectNetwork(number),
      expiryMonth: expiry?.month,
      expiryYear: expiry?.year,
      name: _confirmedName(),
    );
    return _result;
  }

  /// If the grace period has run out since the number was confirmed, finish
  /// now. Lets a screen call this on a timer when frames have stopped
  /// arriving.
  ScanResult? tick() => _result ?? add(const CardTextReading());

  ScanProgress get progress => ScanProgress(
        numberSeen: _numberHits.isNotEmpty,
        numberConfirmed: _confirmedNumber() != null,
        expiryConfirmed: _confirmedExpiry() != null,
        nameFound: _confirmedName() != null,
      );

  /// The most-seen number, once it has been seen enough times.
  String? _confirmedNumber() {
    String? best;
    var bestHits = 0;
    for (final e in _numberHits.entries) {
      if (e.value > bestHits) {
        best = e.key;
        bestHits = e.value;
      }
    }
    return bestHits >= numberHitsNeeded ? best : null;
  }

  ExpiryCandidate? _confirmedExpiry() {
    ExpiryCandidate? best;
    var bestHits = 0;
    for (final e in _expiryHits.entries) {
      if (e.value > bestHits) {
        best = e.key;
        bestHits = e.value;
      }
    }
    return bestHits >= expiryHitsNeeded ? best : null;
  }

  String? _confirmedName() {
    String? best;
    var bestHits = 0;
    for (final e in _nameHits.entries) {
      if (e.value > bestHits) {
        best = e.key;
        bestHits = e.value;
      }
    }
    return bestHits >= 2 ? best : null;
  }
}
