import 'package:flutter/material.dart';
import 'package:valey/core/motion/valey_haptics.dart';
import 'package:valey/core/preferences.dart';
import 'package:valey/core/security/auto_lock_guard.dart';
import 'package:valey/core/theme/valey_logo.dart';
import '../../../core/format/duration_text.dart';
import '../../../core/security/biometric_key_store.dart';
import '../../../core/security/vault_security_manager.dart';
import '../../backup/screens/backup_settings_screen.dart';
import '../../onboarding/screens/recovery_code_screen.dart';

/// Fingerprint unlock, passcode change and recovery code replacement.
/// (The full Settings screen arrives in Phase 8.)
class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  final _vault = VaultSecurityManager.instance;
  bool? _biometricEnabled;
  BiometricAvailability? _availability;
  bool _busy = false;
  bool _wipeEnabled = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final enabled = await _vault.isBiometricEnabled();
    final avail = await _vault.biometricAvailability();
    final wipe = await _vault.isWipeEnabled();
    if (mounted) {
      setState(() {
        _biometricEnabled = enabled;
        _availability = avail;
        _wipeEnabled = wipe;
      });
    }
  }

  void _toast(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _toggleBiometrics(bool on) async {
    setState(() => _busy = true);
    try {
      if (on) {
        await _vault.enableBiometrics();
        ValeyHaptics.medium();
        _toast('Fingerprint unlock is on.');
      } else {
        await _vault.disableBiometrics();
        _toast('Fingerprint unlock is off.');
      }
    } on BiometricFailure catch (e) {
      if (e.message != null) _toast(e.message!);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _toggleWipe(bool on) async {
    if (on) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Erase after 30 wrong passcodes?'),
          content: const Text(
            'If someone gets the passcode wrong 30 times, Valey will permanently erase everything on this '
            'phone: cards, bank details and documents. You can restore from your backup with your '
            'passcode or recovery code.\n\n'
            'This also happens if someone else (a child, for example) keeps guessing, so make sure your '
            'backup is up to date.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Turn on', style: TextStyle(color: Colors.redAccent)),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      await _vault.setWipeEnabled(on);
      _toast(on ? 'Erase after 30 wrong passcodes is on.' : 'Erase after 30 wrong passcodes is off.');
    } on StateError catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _changePasscode() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => const _PasscodeDialog(mode: _PasscodeDialogMode.change),
    );
    if (changed == true && mounted) _toast('Passcode changed.');
  }

  Future<void> _newRecoveryCode() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Make a new recovery code?'),
        content: const Text(
          'Your current recovery code will stop working. You\'ll need to write down the new one.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await showDialog<bool>(
      context: context,
      builder: (_) => const _PasscodeDialog(mode: _PasscodeDialogMode.newRecoveryCode),
    );
  }

  Future<void> _setAutoLock(int? seconds) async {
    if (seconds == null) return;
    await AppPreferences.setAutoLock(seconds);
    if (mounted) setState(() {});
  }

  /// Tapping anywhere on the row offers the same choices as the dropdown.
  Future<void> _pickAutoLock() async {
    final seconds = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Lock after leaving the app'),
        children: [
          for (final (value, label) in const [(20, '20 seconds'), (60, '1 minute'), (300, '5 minutes')])
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, value), child: Text(label)),
        ],
      ),
    );
    await _setAutoLock(seconds);
  }

  @override
  Widget build(BuildContext context) {
    final avail = _availability;
    final canUseBiometrics = avail == BiometricAvailability.available;
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, title: const Text('Security')),
      body: ListView(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint, color: Colors.lightBlueAccent),
            title: const Text('Fingerprint unlock'),
            subtitle: Text(
              canUseBiometrics || avail == null
                  ? 'Unlock Valey with your fingerprint. The key stays in your phone\'s secure hardware.'
                  : avail.message!,
            ),
            value: _biometricEnabled ?? false,
            onChanged: _biometricEnabled == null || _busy || (!canUseBiometrics && _biometricEnabled != true)
                ? null
                : _toggleBiometrics,
          ),
          ListTile(
            leading: const Icon(Icons.cloud_upload_outlined, color: Colors.lightBlueAccent),
            title: const Text('Backup'),
            subtitle: const Text('Save or import an encrypted backup file'),
            trailing: const Icon(Icons.chevron_right, color: Colors.white38),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BackupSettingsScreen()),
            ),
          ),
          const Divider(color: Colors.white10),
          ListTile(
            leading: const Icon(Icons.password_rounded, color: Colors.lightBlueAccent),
            title: const Text('Change passcode'),
            onTap: _busy ? null : _changePasscode,
          ),
          ListTile(
            leading: const Icon(Icons.key_rounded, color: Colors.amberAccent),
            title: const Text('Make a new recovery code'),
            subtitle: const Text('If you lost your written copy. The old code stops working.'),
            onTap: _busy ? null : _newRecoveryCode,
          ),
          const Divider(color: Colors.white10),
          ListTile(
            leading: const Icon(Icons.timer_outlined, color: Colors.lightBlueAccent),
            title: const Text('Lock after leaving the app'),
            subtitle: const Text('Shorter is safer'),
            onTap: _pickAutoLock,
            trailing: DropdownButton<int>(
              value: AutoLockGuard.configured.inSeconds,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: 20, child: Text('20 seconds')),
                DropdownMenuItem(value: 60, child: Text('1 minute')),
                DropdownMenuItem(value: 300, child: Text('5 minutes')),
              ],
              onChanged: (v) => _setAutoLock(v),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.vibration_rounded, color: Colors.lightBlueAccent),
            title: const Text('Vibration feedback'),
            value: ValeyHaptics.enabled,
            onChanged: (v) async {
              await AppPreferences.setHaptics(v);
              if (mounted) setState(() {});
            },
          ),
          const Divider(color: Colors.white10),
          ListTile(
            leading: const ValeyLogo(size: 24),
            title: const Text('About Valey'),
            subtitle: const Text('Open source, privacy, licenses'),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'Valey',
              applicationIcon: const ValeyLogo(size: 40),
              applicationLegalese:
                  'Free software under the GNU GPL v3. No server, no account, no Valey analytics. '
                  'The card scanner is Google\u2019s ML Kit: it does not send your card image or its text, '
                  'but it does send Google usage and performance metrics.',
            ),
          ),
          const Divider(color: Colors.white10),
          SwitchListTile(
            secondary: const Icon(Icons.delete_forever_rounded, color: Colors.redAccent),
            title: const Text('Erase after 30 wrong passcodes'),
            subtitle: Text(
              _vault.hasBackup() || _wipeEnabled
                  ? 'Permanently erases this phone\'s vault. Restore it from your backup.'
                  : 'Needs Google Drive backup, which is coming in the next release. Until then, wrong passcodes only cause waits.',
            ),
            value: _wipeEnabled,
            onChanged: _busy || !(_wipeEnabled || _vault.hasBackup()) ? null : _toggleWipe,
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Text(
              'How wrong passcodes are handled: after 5 wrong tries you wait 1 hour, then 3, 6, 12 and 24 hours, '
              'and longer after that (never more than 7 days). Your fingerprint and recovery code still work '
              'during a wait, and the wait can\'t be shortened by changing the phone\'s date.',
              style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

enum _PasscodeDialogMode { change, newRecoveryCode }

class _PasscodeDialog extends StatefulWidget {
  const _PasscodeDialog({required this.mode});
  final _PasscodeDialogMode mode;

  @override
  State<_PasscodeDialog> createState() => _PasscodeDialogState();
}

class _PasscodeDialogState extends State<_PasscodeDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  bool get _isChange => widget.mode == _PasscodeDialogMode.change;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<String> _wrongPasscodeMessage() async {
    final wait = await VaultSecurityManager.instance.lockoutRemaining();
    if (wait > Duration.zero) return 'Too many wrong tries. Try again in ${formatWait(wait)}.';
    return 'Current passcode is incorrect.';
  }

  Future<void> _submit() async {
    final vault = VaultSecurityManager.instance;
    final current = _current.text.trim();
    if (_isChange) {
      final next = _next.text.trim();
      final problem = VaultSecurityManager.validatePasscode(next);
      if (problem != null) return setState(() => _error = problem);
      if (next != _confirm.text.trim()) return setState(() => _error = 'New passcodes do not match');
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    if (_isChange) {
      final ok = await vault.changePasscode(current, _next.text.trim());
      if (!mounted) return;
      if (ok) return Navigator.pop(context, true);
      final msg = await _wrongPasscodeMessage();
      if (mounted) {
        setState(() {
          _busy = false;
          _error = msg;
        });
      }
      return;
    }

    final code = await vault.regenerateRecoveryCode(current);
    if (!mounted) return;
    if (code == null) {
      final msg = await _wrongPasscodeMessage();
      if (mounted) {
        setState(() {
          _busy = false;
          _error = msg;
        });
      }
      return;
    }
    final navigator = Navigator.of(context);
    navigator.pop(true);
    await navigator.push<bool>(
      MaterialPageRoute(builder: (_) => RecoveryCodeScreen(code: code, isReplacement: true)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isChange ? 'Change passcode' : 'Confirm your passcode'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _current,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Current passcode'),
            ),
            if (_isChange) ...[
              TextField(
                controller: _next,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New passcode'),
              ),
              TextField(
                controller: _confirm,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Confirm new passcode'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
            ],
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(color: Colors.lightBlueAccent),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(onPressed: _busy ? null : _submit, child: Text(_isChange ? 'Change' : 'Continue')),
      ],
    );
  }
}
