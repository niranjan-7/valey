import 'package:flutter/material.dart';
import '../../../core/backup/backup_storage.dart';
import '../../../core/format/duration_text.dart';
import '../../../core/motion/valey_haptics.dart';
import '../../../core/security/recovery_code.dart';
import '../file_backup.dart';

/// Restore a vault from a `.valeybackup` file on a phone with no vault yet.
/// The file is encrypted: nothing opens without the passcode (or recovery
/// code) the backup was made with.
class RestoreFromFileScreen extends StatefulWidget {
  const RestoreFromFileScreen({super.key, required this.onRestored});

  /// Called once the vault is restored and unlocked.
  final VoidCallback onRestored;

  @override
  State<RestoreFromFileScreen> createState() => _RestoreFromFileScreenState();
}

class _RestoreFromFileScreenState extends State<RestoreFromFileScreen> {
  static const _surface = Color(0xFF131D31);

  OpenedBackupFile? _opened;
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

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final opened = await FileBackup.pick();
      if (mounted && opened != null) setState(() => _opened = opened);
    } on BackupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final opened = _opened;
    if (opened == null) return;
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
      await opened.engine.restoreOnNewPhone(
        opened.header,
        passcode: _useRecoveryCode ? null : text,
        recoveryPhrase: _useRecoveryCode ? text : null,
      );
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
    final opened = _opened;
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, title: const Text('Restore from a backup file')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        children: [
          if (opened == null) ..._pickStep() else ..._unlockStep(opened),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13, height: 1.4)),
          ],
        ],
      ),
    );
  }

  List<Widget> _pickStep() => [
        Text(
          'Choose the .valeybackup file you saved from Valey. It is encrypted, '
          'so it can\'t be opened without your passcode or recovery code.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14, height: 1.45),
        ),
        const SizedBox(height: 24),
        _primary('Choose backup file', _busy ? null : _pick),
      ];

  List<Widget> _unlockStep(OpenedBackupFile opened) {
    final h = opened.header;
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.inventory_2_outlined, color: Colors.lightBlueAccent),
        title: Text('Backup from ${formatAgo(h.createdAt, DateTime.now())}'),
        subtitle: Text('${h.cardCount} cards • ${h.counts['institutions'] ?? 0} bank houses • ${h.documentFiles.length} documents'),
        trailing: TextButton(onPressed: _busy ? null : _pick, child: const Text('Change')),
      ),
      const SizedBox(height: 12),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Passcode')),
          ButtonSegment(value: true, label: Text('Recovery code')),
        ],
        selected: {_useRecoveryCode},
        onSelectionChanged: _busy
            ? null
            : (s) => setState(() {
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
          decoration: _field('Passcode this backup was made with'),
          onSubmitted: (_) => _busy ? null : _restore(),
        ),
      const SizedBox(height: 20),
      _primary('Restore', _busy ? null : _restore),
    ];
  }
}
