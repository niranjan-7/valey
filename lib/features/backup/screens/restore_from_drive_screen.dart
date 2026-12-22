import 'package:valey/core/motion/valey_haptics.dart';
import 'package:flutter/material.dart';
import '../../../core/backup/backup_codec.dart';
import '../../../core/backup/backup_engine.dart';
import '../../../core/backup/backup_service.dart';
import '../../../core/backup/backup_storage.dart';
import '../../../core/backup/drive_backup_storage.dart';
import '../../../core/backup/google_drive_auth.dart';
import '../../../core/format/duration_text.dart';
import '../../../core/security/recovery_code.dart';

/// Restore a vault from Google Drive on a new phone (or after reinstalling).
///
/// Signing in to Google only lets Valey *download* the encrypted backup. It
/// takes the passcode (or the recovery code) to open it, so nobody who gets
/// into the Google account can read the data.
class RestoreFromDriveScreen extends StatefulWidget {
  const RestoreFromDriveScreen({super.key, required this.onRestored});

  /// Called once the vault is restored and unlocked.
  final VoidCallback onRestored;

  @override
  State<RestoreFromDriveScreen> createState() => _RestoreFromDriveScreenState();
}

class _RestoreFromDriveScreenState extends State<RestoreFromDriveScreen> {
  static const _surface = Color(0xFF131D31);

  BackupEngine? _engine;
  String? _email;
  List<BackupHeader> _backups = const [];
  BackupHeader? _selected;
  bool _useRecoveryCode = false;
  bool _busy = false;
  String? _error;
  final _passcode = TextEditingController();
  final _recovery = TextEditingController();

  @override
  void dispose() {
    _passcode.dispose();
    _recovery.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = await GoogleDriveAuth.instance.signIn();
      final engine = BackupEngine(storage: DriveBackupStorage(headers: GoogleDriveAuth.instance.headers));
      final backups = await engine.listBackups();
      if (!mounted) return;
      setState(() {
        _email = email;
        _engine = engine;
        _backups = backups;
        _selected = backups.isEmpty ? null : backups.first;
        if (backups.isEmpty) _error = 'No Valey backup was found in $email. Try a different Google account.';
      });
    } on BackupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final header = _selected;
    final engine = _engine;
    if (header == null || engine == null) return;
    final text = (_useRecoveryCode ? _recovery.text : _passcode.text).trim();
    if (text.isEmpty) {
      setState(() => _error = _useRecoveryCode ? 'Enter your 24-word recovery code.' : 'Enter your passcode.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await engine.restoreOnNewPhone(
        header,
        passcode: _useRecoveryCode ? null : text,
        recoveryPhrase: _useRecoveryCode ? text : null,
      );
      await BackupService.instance.continueAfterRestore(account: _email!, backupTime: header.createdAt);
      ValeyHaptics.medium();
      if (mounted) widget.onRestored();
    } on BackupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on RecoveryCodeException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _field(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60),
        filled: true,
        fillColor: _surface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      );

  Widget _primary(String label, VoidCallback? onPressed) => SizedBox(
        height: 50,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.lightBlueAccent.shade700,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: onPressed,
          child: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, title: const Text('Restore from Google Drive')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        children: [
          if (_engine == null || _selected == null) ..._signInStep() else ..._restoreStep(),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13, height: 1.4)),
          ],
        ],
      ),
    );
  }

  List<Widget> _signInStep() => [
        Text(
          'Sign in with the Google account you used for Valey backups. '
          'Valey only downloads your encrypted backup. It can\'t be opened without your passcode or recovery code.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14, height: 1.45),
        ),
        const SizedBox(height: 24),
        if (!GoogleDriveAuth.isConfigured)
          const Text(
            'Google Drive restore is coming in the next release of Valey.',
            style: TextStyle(color: Colors.amberAccent, fontSize: 13),
          )
        else
          _primary('Sign in with Google', _busy ? null : _signIn),
      ];

  List<Widget> _restoreStep() {
    final b = _selected!;
    return [
      Text('Signed in as $_email', style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13)),
      const SizedBox(height: 14),
      for (final v in _backups)
        ListTile(
          onTap: _busy ? null : () => setState(() => _selected = v),
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            v == b ? Icons.radio_button_checked : Icons.radio_button_off,
            color: v == b ? Colors.lightBlueAccent : Colors.white38,
          ),
          title: Text(formatAgo(v.createdAt, DateTime.now()) + (v == _backups.first ? ' (latest)' : '')),
          subtitle: Text('${v.cardCount} cards • ${v.counts['institutions'] ?? 0} bank houses • ${v.documentFiles.length} documents'),
        ),
      const SizedBox(height: 16),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Passcode')),
          ButtonSegment(value: true, label: Text('Recovery code')),
        ],
        selected: {_useRecoveryCode},
        onSelectionChanged: _busy ? null : (s) => setState(() {
          _useRecoveryCode = s.first;
          _error = null;
        }),
      ),
      const SizedBox(height: 14),
      if (_useRecoveryCode)
        TextField(
          controller: _recovery,
          minLines: 3,
          maxLines: 5,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.visiblePassword,
          style: const TextStyle(color: Colors.white, fontFamily: 'monospace'),
          decoration: _field('24-word recovery code'),
        )
      else
        TextField(
          controller: _passcode,
          obscureText: true,
          style: const TextStyle(color: Colors.white),
          decoration: _field('Your Valey passcode'),
          onSubmitted: (_) => _busy ? null : _restore(),
        ),
      const SizedBox(height: 8),
      Text(
        _useRecoveryCode
            ? 'The passcode you set at the time of this backup is also fine. Use the recovery code if you\'ve forgotten it.'
            : 'Use the passcode you had when this backup was made.',
        style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12),
      ),
      const SizedBox(height: 20),
      _primary('Restore', _busy ? null : _restore),
      if (_busy)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            'Restoring… with many documents this can take a minute.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 12),
          ),
        ),
    ];
  }
}
