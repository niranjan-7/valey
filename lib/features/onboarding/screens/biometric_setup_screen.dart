import 'package:valey/core/motion/valey_haptics.dart';
import 'package:flutter/material.dart';
import '../../../core/security/biometric_key_store.dart';
import '../../../core/security/vault_security_manager.dart';

/// Optional onboarding step: offer fingerprint unlock. Pops when done,
/// whether or not it was turned on.
class BiometricSetupScreen extends StatefulWidget {
  const BiometricSetupScreen({super.key});

  @override
  State<BiometricSetupScreen> createState() => _BiometricSetupScreenState();
}

class _BiometricSetupScreenState extends State<BiometricSetupScreen> {
  BiometricAvailability? _availability;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    VaultSecurityManager.instance.biometricAvailability().then((a) {
      if (mounted) setState(() => _availability = a);
    });
  }

  Future<void> _turnOn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await VaultSecurityManager.instance.enableBiometrics();
      ValeyHaptics.medium();
      if (mounted) Navigator.of(context).pop();
    } on BiometricFailure catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } on StateError {
      // The vault auto-locked while this screen was in the background.
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Valey locked while you were away. You can turn this on later in Security settings.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final avail = _availability;
    final available = avail == BiometricAvailability.available;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF090D16),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.fingerprint, color: Colors.lightBlueAccent, size: 56),
                const SizedBox(height: 20),
                const Text(
                  'Unlock with your fingerprint?',
                  style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Text(
                  'Your phone\'s secure hardware keeps Valey\'s key and only releases it for '
                  'your fingerprint. Your passcode always works too. You can change this later '
                  'in Security settings.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14, height: 1.45),
                ),
                const SizedBox(height: 20),
                if (avail == null)
                  const LinearProgressIndicator(color: Colors.lightBlueAccent)
                else if (!available)
                  Text(avail.message!, style: const TextStyle(color: Colors.amberAccent, fontSize: 13)),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
                ],
                const Spacer(),
                if (available)
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.lightBlueAccent.shade700,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _busy ? null : _turnOn,
                      child: const Text('Turn on fingerprint unlock', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: Text(
                      available ? 'Not now' : 'Continue',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
