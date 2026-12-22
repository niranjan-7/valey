import 'package:valey/core/motion/valey_haptics.dart';
import 'package:flutter/material.dart';
import '../../../core/security/recovery_code.dart';
import '../../../core/security/vault_security_manager.dart';

/// "Forgot passcode?": enter the 24-word recovery code and choose a new
/// passcode. Pops with `true` once the vault is unlocked.
class RecoverVaultScreen extends StatefulWidget {
  const RecoverVaultScreen({super.key});

  @override
  State<RecoverVaultScreen> createState() => _RecoverVaultScreenState();
}

class _RecoverVaultScreenState extends State<RecoverVaultScreen> {
  static const _surface = Color(0xFF131D31);

  final _codeCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _codeCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _recover() async {
    final pass = _passCtrl.text.trim();
    final problem = VaultSecurityManager.validatePasscode(pass);
    if (problem != null) return setState(() => _error = problem);
    if (pass != _confirmCtrl.text.trim()) {
      return setState(() => _error = 'New passcodes do not match');
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await VaultSecurityManager.instance.recoverWithCode(_codeCtrl.text, pass);
      ValeyHaptics.medium();
      if (mounted) Navigator.of(context).pop(true);
    } on RecoveryCodeException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  InputDecoration _field(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60),
        filled: true,
        fillColor: _surface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Recover your vault'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        children: [
          Text(
            'Enter the 24-word recovery code you wrote down when you set up Valey, '
            'then choose a new passcode. The first 4 letters of each word are enough.',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14, height: 1.45),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _codeCtrl,
            minLines: 4,
            maxLines: 6,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            style: const TextStyle(color: Colors.white, fontFamily: 'monospace'),
            decoration: _field('Recovery code (24 words)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _passCtrl,
            obscureText: true,
            style: const TextStyle(color: Colors.white),
            decoration: _field('New passcode'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirmCtrl,
            obscureText: true,
            style: const TextStyle(color: Colors.white),
            decoration: _field('Confirm new passcode'),
            onSubmitted: (_) => _busy ? null : _recover(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
          ],
          const SizedBox(height: 24),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.lightBlueAccent.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _busy ? null : _recover,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Text('Recover vault', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            ),
          ),
        ],
      ),
    );
  }
}
