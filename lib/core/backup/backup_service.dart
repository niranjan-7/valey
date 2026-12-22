import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import '../../data/database/database_helper.dart';
import '../security/vault_security_manager.dart';
import 'backup_engine.dart';
import 'backup_storage.dart';
import 'drive_backup_storage.dart';
import 'google_drive_auth.dart';

enum BackupState { off, idle, running, failed }

/// What the screen shows.
class BackupStatus {
  const BackupStatus({
    required this.state,
    this.lastSuccess,
    this.lastError,
    this.needsSignIn = false,
    this.account,
    this.stale = false,
  });

  final BackupState state;
  final DateTime? lastSuccess;
  final String? lastError;
  final bool needsSignIn;

  /// The Google account the backups go to.
  final String? account;

  /// Backups are on, but none has worked for 3 days.
  final bool stale;

  static const off = BackupStatus(state: BackupState.off);
}

/// Decides when to back up, and remembers how it went.
///
/// * A minute after the last change (so a burst of edits is one upload).
/// * When the app is unlocked and the last backup is over a day old.
/// * Only on Wi-Fi unless the user allows mobile data.
/// * Retries every 15 minutes after a failure, while the app is open.
///
/// Backups need the vault unlocked (the data can't be read or sealed
/// otherwise), so they happen while Valey is open. Changes made while it
/// can't back up are remembered and sent at the next opportunity.
class BackupService {
  BackupService({
    DatabaseHelper? db,
    VaultSecurityManager? vault,
    Future<DateTime> Function()? runner,
    Future<bool> Function(bool wifiOnly)? networkOk,
    DateTime Function()? now,
    this.debounce = const Duration(minutes: 1),
    this.retryAfter = const Duration(minutes: 15),
    this.maxAge = const Duration(hours: 24),
    this.staleAfter = const Duration(days: 3),
  })  : _db = db ?? DatabaseHelper.instance,
        _vault = vault ?? VaultSecurityManager.instance,
        _runner = runner ?? _defaultRunner,
        _networkOk = networkOk ?? _defaultNetworkOk,
        _now = now ?? DateTime.now;

  static final BackupService instance = BackupService();

  final Duration debounce;
  final Duration retryAfter;
  final Duration maxAge;
  final Duration staleAfter;

  final DatabaseHelper _db;
  final VaultSecurityManager _vault;
  final Future<DateTime> Function() _runner;
  final Future<bool> Function(bool wifiOnly) _networkOk;
  final DateTime Function() _now;

  static const _kEnabled = 'backup_enabled';
  static const _kWifiOnly = 'backup_wifi_only';
  static const _kLastSuccess = 'backup_last_success';
  static const _kDirty = 'backup_dirty';
  static const _kAccount = 'backup_account';

  final ValueNotifier<BackupStatus> status = ValueNotifier(BackupStatus.off);

  bool _enabled = false;
  bool _wifiOnly = true;
  bool _dirty = false;
  bool _running = false;
  int _changeCount = 0;
  DateTime? _lastSuccess;
  String? _lastError;
  bool _needsSignIn = false;
  String? _account;
  Timer? _debounceTimer;
  Timer? _retryTimer;
  Timer? _hourly;

  bool get enabled => _enabled;
  bool get wifiOnly => _wifiOnly;
  DateTime? get lastSuccess => _lastSuccess;

  /// Whether at least one backup has worked. Erase-after-failures needs this.
  bool get hasSuccessfulBackup => _lastSuccess != null;

  /// A backup is due: never made, changes waiting, or over a day old.
  bool get isDue {
    final last = _lastSuccess;
    return _dirty || last == null || _now().difference(last) > maxAge;
  }

  // --- Settings ----------------------------------------------------------------

  /// Loads what was saved. Call once at app start.
  Future<void> init() async {
    _enabled = await _db.getSetting(_kEnabled) == 'true';
    _wifiOnly = await _db.getSetting(_kWifiOnly) != 'false';
    _dirty = await _db.getSetting(_kDirty) == 'true';
    _account = await _db.getSetting(_kAccount);
    _lastSuccess = DateTime.tryParse(await _db.getSetting(_kLastSuccess) ?? '');
    _publish();
    _hourly?.cancel();
    _hourly = Timer.periodic(const Duration(hours: 1), (_) {
      if (_enabled && _vault.isUnlocked && isDue) unawaited(_run(manual: false));
    });
  }

  /// Turns backups on or off. [account] is the Google account to show.
  Future<void> setEnabled(bool on, {String? account}) async {
    _enabled = on;
    if (account != null) {
      _account = account;
      await _db.setSetting(_kAccount, account);
    }
    await _db.setSetting(_kEnabled, on ? 'true' : 'false');
    if (!on) {
      _debounceTimer?.cancel();
      _retryTimer?.cancel();
    }
    _publish();
  }

  Future<void> setWifiOnly(bool value) async {
    _wifiOnly = value;
    await _db.setSetting(_kWifiOnly, value ? 'true' : 'false');
    _publish();
  }

  /// The backups were deleted from Drive: forget that one ever worked.
  Future<void> forgetBackups() async {
    _lastSuccess = null;
    _lastError = null;
    await _db.setSetting(_kLastSuccess, '');
    _publish();
  }

  /// After restoring on a new phone: keep backing up to the same account.
  Future<void> continueAfterRestore({required String account, required DateTime backupTime}) async {
    _lastSuccess = backupTime;
    await _db.setSetting(_kLastSuccess, backupTime.toUtc().toIso8601String());
    await setEnabled(true, account: account);
  }

  // --- Triggers ------------------------------------------------------------------

  /// Something in the vault changed. Cheap; called on every save.
  void markChanged() {
    if (!_enabled) return;
    _changeCount++;
    _dirty = true;
    unawaited(_db.setSetting(_kDirty, 'true'));
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () => unawaited(_run(manual: false)));
  }

  /// The vault was just unlocked: catch up if a backup is due.
  Future<void> onUnlocked() async {
    if (_enabled && isDue) await _run(manual: false);
  }

  /// "Back up now". Ignores the Wi-Fi-only rule, because the user asked.
  Future<void> backupNow() => _run(manual: true);

  // --- Running ---------------------------------------------------------------------

  Future<void> _run({required bool manual}) async {
    if (!_enabled || _running) return;
    if (!_vault.isUnlocked) return; // changes stay marked; sent after the next unlock
    if (!manual && !await _networkOk(_wifiOnly)) {
      _scheduleRetry();
      return;
    }

    _running = true;
    final changesAtStart = _changeCount;
    _publish(running: true);
    try {
      final at = await _runner();
      _lastSuccess = at;
      _lastError = null;
      _needsSignIn = false;
      await _db.setSetting(_kLastSuccess, at.toUtc().toIso8601String());
      if (_changeCount == changesAtStart) {
        _dirty = false;
        await _db.setSetting(_kDirty, 'false');
      } else {
        // More changes arrived while uploading.
        _debounceTimer?.cancel();
        _debounceTimer = Timer(debounce, () => unawaited(_run(manual: false)));
      }
    } on BackupException catch (e) {
      _lastError = e.message;
      _needsSignIn = e.needsSignIn;
      if (!e.needsSignIn) _scheduleRetry();
    } catch (_) {
      _lastError = 'The backup didn\'t finish. Valey will try again.';
      _scheduleRetry();
    } finally {
      _running = false;
      _publish();
    }
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(retryAfter, () => unawaited(_run(manual: false)));
  }

  void _publish({bool running = false}) {
    if (!_enabled) {
      status.value = BackupStatus.off;
      return;
    }
    final last = _lastSuccess;
    status.value = BackupStatus(
      state: running
          ? BackupState.running
          : (_lastError != null ? BackupState.failed : BackupState.idle),
      lastSuccess: last,
      lastError: _lastError,
      needsSignIn: _needsSignIn,
      account: _account,
      stale: last == null ? _dirty : _now().difference(last) > staleAfter,
    );
  }

  @visibleForTesting
  void dispose() {
    _debounceTimer?.cancel();
    _retryTimer?.cancel();
    _hourly?.cancel();
  }

  // --- Real-world defaults -------------------------------------------------------

  static Future<DateTime> _defaultRunner() async {
    if (!GoogleDriveAuth.isConfigured) {
      throw const BackupException('Google backup isn\'t set up in this build of Valey.');
    }
    final storage = DriveBackupStorage(headers: GoogleDriveAuth.instance.headers);
    return BackupEngine(storage: storage).backupNow();
  }

  static Future<bool> _defaultNetworkOk(bool wifiOnly) async {
    final results = await Connectivity().checkConnectivity();
    final wifi = results.contains(ConnectivityResult.wifi) || results.contains(ConnectivityResult.ethernet);
    if (wifiOnly) return wifi;
    return wifi || results.contains(ConnectivityResult.mobile) || results.contains(ConnectivityResult.vpn);
  }
}
