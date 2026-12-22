import 'package:flutter/material.dart';
import '../file_backup.dart';
import '../../../core/security/recovery_code.dart';
import '../../../core/backup/backup_codec.dart';
import '../../../core/backup/backup_engine.dart';
import '../../../core/backup/backup_service.dart';
import '../../../core/backup/backup_storage.dart';
import '../../../core/backup/drive_backup_storage.dart';
import '../../../core/backup/google_drive_auth.dart';
import '../../../core/format/duration_text.dart';
import '../../../main.dart' show valeyLockRequests;

/// Turn Google Drive backup on or off, see how it's going, back up now, and
/// merge an earlier backup into this vault.
class BackupSettingsScreen extends StatefulWidget {
  const BackupSettingsScreen({super.key});

  @override
  State<BackupSettingsScreen> createState() => _BackupSettingsScreenState();
}

class _BackupSettingsScreenState extends State<BackupSettingsScreen> {
  final _service = BackupService.instance;
  bool _busy = false;

  DriveBackupStorage _drive() => DriveBackupStorage(headers: GoogleDriveAuth.instance.headers);

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on BackupException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInAndEnable() => _guard(() async {
        final email = await GoogleDriveAuth.instance.signIn();
        await _service.setEnabled(true, account: email);
        await _service.backupNow();
        final s = _service.status.value;
        _toast(s.lastError ?? 'Backup complete.');
      });

  Future<void> _turnOff() async {
    final ok = await _confirm(
      title: 'Turn off Google Drive backup?',
      body: 'Valey stops backing up. Backups already in your Drive stay there until you delete them.',
      action: 'Turn off',
    );
    if (ok) await _guard(() => _service.setEnabled(false));
  }

  Future<void> _deleteFromDrive() async {
    final ok = await _confirm(
      title: 'Delete your backups from Google Drive?',
      body: 'This removes every Valey backup from your Google Drive and turns backup off. Your vault on this phone is not affected. '
          'You can\'t restore from them afterwards.',
      action: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    await _guard(() async {
      final storage = _drive();
      for (final o in await storage.list()) {
        await storage.delete(o.name);
      }
      await _service.setEnabled(false);
      await _service.forgetBackups();
      await GoogleDriveAuth.instance.signOut();
      _toast('Backups deleted from Google Drive.');
    });
  }

  Future<void> _mergeFromBackup() => _guard(() async {
        final engine = BackupEngine(storage: _drive());
        final backups = await engine.listBackups();
        if (backups.isEmpty) {
          _toast('No backups found in Google Drive.');
          return;
        }
        if (!mounted) return;
        final chosen = await showModalBottomSheet<BackupHeader>(
          context: context,
          backgroundColor: const Color(0xFF131D31),
          builder: (ctx) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
                  child: Text('Choose a backup to merge', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                for (final b in backups)
                  ListTile(
                    leading: const Icon(Icons.cloud_done_outlined, color: Colors.lightBlueAccent),
                    title: Text(formatAgo(b.createdAt, DateTime.now())),
                    subtitle: Text('${b.cardCount} cards • ${b.counts['institutions'] ?? 0} bank houses • ${b.documentFiles.length} documents'),
                    onTap: () => Navigator.pop(ctx, b),
                  ),
              ],
            ),
          ),
        );
        if (chosen == null) return;
        final ok = await _confirm(
          title: 'Merge this backup into Valey?',
          body: 'Items from the backup are added, and where both have the same item, the newer one wins. '
              'Items you deleted after this backup stay deleted.',
          action: 'Merge',
        );
        if (!ok) return;
        final summary = await engine.mergeIntoThisVault(chosen);
        _toast('Merged. Now ${summary.cards} cards, ${summary.bankHouses} bank houses, ${summary.documents} documents. Unlock Valey again to see them.');
        valeyLockRequests.value++; // lock so every screen reloads
      });

  Future<void> _saveFile() => _guard(() async {
        final shared = await FileBackup.exportAndShare();
        if (shared) _toast('Backup file ready. Keep it somewhere safe; it needs your passcode or recovery code to open.');
      });

  /// Imports a backup file into this vault. Whoever does this has to enter the
  /// passcode the backup was made with, even though the vault is unlocked.
  Future<void> _importFile() => _guard(() async {
        final opened = await FileBackup.pick();
        if (opened == null || !mounted) return;
        final h = opened.header;
        final controller = TextEditingController();
        final passcode = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: const Text('Enter the backup\'s passcode'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${h.cardCount} cards • ${h.counts['institutions'] ?? 0} bank houses • ${h.documentFiles.length} documents',
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  obscureText: true,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Passcode'),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Continue')),
            ],
          ),
        );
        if (passcode == null || passcode.isEmpty) return;
        bool ok;
        try {
          ok = await opened.engine.canOpen(h, passcode: passcode);
        } on RecoveryCodeException catch (e) {
          _toast(e.message);
          return;
        }
        if (!ok) {
          _toast('That passcode doesn\'t open this backup.');
          return;
        }
        final go = await _confirm(
          title: 'Merge this backup into Valey?',
          body: 'Items from the file are added, and where both have the same item, the newer one wins. '
              'Items you deleted after this backup stay deleted.',
          action: 'Merge',
        );
        if (!go) return;
        final summary = await opened.engine.mergeIntoThisVault(h);
        _toast('Merged. Now ${summary.cards} cards, ${summary.bankHouses} bank houses, ${summary.documents} documents. Unlock Valey again to see them.');
        valeyLockRequests.value++;
      });

  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
    bool destructive = false,
  }) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action, style: TextStyle(color: destructive ? Colors.redAccent : Colors.lightBlueAccent)),
          ),
        ],
      ),
    );
    return r == true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, title: const Text('Backup')),
      body: ValueListenableBuilder<BackupStatus>(
        valueListenable: _service.status,
        builder: (context, status, _) {
          final on = status.state != BackupState.off;
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text('Backup file', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              ),
              ListTile(
                leading: const Icon(Icons.save_alt_rounded, color: Colors.lightBlueAccent),
                title: const Text('Save a backup file'),
                subtitle: const Text('One encrypted file with everything. Needs your passcode or recovery code to open. Use a long passcode.'),
                onTap: _busy ? null : _saveFile,
              ),
              ListTile(
                leading: const Icon(Icons.file_open_outlined, color: Colors.lightBlueAccent),
                title: const Text('Import a backup file'),
                subtitle: const Text('Asks for the passcode the backup was made with.'),
                onTap: _busy ? null : _importFile,
              ),
              const Divider(color: Colors.white10),
              if (!GoogleDriveAuth.isConfigured) _notConfigured() else _statusCard(status),
              SwitchListTile(
                secondary: const Icon(Icons.cloud_upload_outlined, color: Colors.lightBlueAccent),
                title: const Text('Back up to Google Drive'),
                subtitle: const Text('Encrypted before it leaves your phone. Only your passcode or recovery code can open it.'),
                value: on,
                onChanged: _busy || !GoogleDriveAuth.isConfigured ? null : (v) => v ? _signInAndEnable() : _turnOff(),
              ),
              if (on) ...[
                SwitchListTile(
                  secondary: const Icon(Icons.wifi, color: Colors.lightBlueAccent),
                  title: const Text('Only on Wi-Fi'),
                  subtitle: const Text('Saves mobile data. Backups wait until you\'re on Wi-Fi.'),
                  value: _service.wifiOnly,
                  onChanged: _busy ? null : (v) => _guard(() => _service.setWifiOnly(v)),
                ),
                ListTile(
                  leading: const Icon(Icons.backup_outlined, color: Colors.lightBlueAccent),
                  title: const Text('Back up now'),
                  trailing: status.state == BackupState.running
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : null,
                  onTap: _busy || status.state == BackupState.running ? null : () => _guard(_service.backupNow),
                ),
                ListTile(
                  leading: const Icon(Icons.call_merge_rounded, color: Colors.lightBlueAccent),
                  title: const Text('Merge an earlier backup'),
                  subtitle: const Text('Adds items from a backup. Newer items win.'),
                  onTap: _busy ? null : _mergeFromBackup,
                ),
                const Divider(color: Colors.white10),
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  title: const Text('Delete my backups from Google Drive', style: TextStyle(color: Colors.redAccent)),
                  onTap: _busy ? null : _deleteFromDrive,
                ),
              ],
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  'To restore on a new phone, install Valey and choose "Restore from a backup file" or "Restore from Google Drive". '
                  'You\'ll need your passcode, or the recovery code if you forgot it. '
                  'Backups happen while Valey is open and unlocked, and keep the last 7 versions.',
                  style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.45),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _notConfigured() => Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
        ),
        child: const Text(
          'Google Drive backup is coming in the next release of Valey. Until then, use "Save a backup file" '
          'to keep an encrypted copy of your vault.',
          style: TextStyle(color: Colors.amberAccent, fontSize: 13, height: 1.4),
        ),
      );

  Widget _statusCard(BackupStatus s) {
    final (IconData icon, Color color, String title, String detail) = switch (s) {
      BackupStatus(state: BackupState.off) => (Icons.cloud_off_outlined, Colors.white38, 'Backup is off', 'Your data is only on this phone.'),
      BackupStatus(state: BackupState.running) => (Icons.cloud_sync_outlined, Colors.lightBlueAccent, 'Backing up…', s.account ?? ''),
      BackupStatus(needsSignIn: true) => (Icons.error_outline, Colors.amberAccent, 'Sign in again', s.lastError ?? 'Your Google sign-in has expired.'),
      BackupStatus(state: BackupState.failed) => (
          Icons.cloud_off_outlined,
          Colors.amberAccent,
          'Last backup didn\'t finish',
          '${s.lastError ?? ''}${s.lastSuccess == null ? '' : '\nLast good backup: ${formatAgo(s.lastSuccess!, DateTime.now())}'}'
        ),
      _ when s.stale => (
          Icons.warning_amber_rounded,
          Colors.amberAccent,
          'No recent backup',
          s.lastSuccess == null ? 'Nothing has been backed up yet.' : 'Last backup: ${formatAgo(s.lastSuccess!, DateTime.now())}'
        ),
      _ => (
          Icons.cloud_done_outlined,
          Colors.greenAccent,
          s.lastSuccess == null ? 'Waiting for the first backup' : 'Last backup: ${formatAgo(s.lastSuccess!, DateTime.now())}',
          s.account ?? ''
        ),
    };
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF131D31),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(detail, style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 12.5)),
                ],
                if (s.needsSignIn) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busy ? null : _signInAndEnable,
                    child: const Text('Sign in with Google'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
