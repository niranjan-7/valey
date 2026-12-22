import 'dart:async';
import 'package:flutter/material.dart';
import 'package:valey/core/theme/valey_logo.dart';
import '../../../core/format/duration_text.dart';
import '../../../core/security/biometric_key_store.dart';
import '../../../core/security/vault_security_manager.dart';
import '../widgets/vault_lock_dial.dart';
import 'recover_vault_screen.dart';

class UnlockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;

  /// Called if too many wrong passcodes erased the vault (only when the
  /// user switched that on).
  final VoidCallback? onWiped;

  const UnlockScreen({super.key, required this.onUnlocked, this.onWiped});

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _passcodeController = TextEditingController();
  String? _error;
  bool _isAuthenticating = false;
  VaultDialState _dialState = VaultDialState.locked;
  Timer? _errorResetTimer;
  bool _biometricEnabled = false;

  /// Passcode cooldown, ticking down on screen. The real check is always
  /// re-done by the vault when a passcode is tried.
  Duration _cooldown = Duration.zero;
  DateTime? _cooldownEnds;
  Timer? _ticker;

  bool get _inCooldown => _cooldown > Duration.zero;

  @override
  void initState() {
    super.initState();
    _refreshCooldown();
    _initBiometrics();
  }

  Future<void> _refreshCooldown() async {
    final left = await VaultSecurityManager.instance.lockoutRemaining();
    if (!mounted) return;
    _ticker?.cancel();
    setState(() {
      _cooldown = left;
      _cooldownEnds = left > Duration.zero ? DateTime.now().add(left) : null;
    });
    if (left > Duration.zero) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        final ends = _cooldownEnds;
        if (!mounted || ends == null) return;
        final remaining = ends.difference(DateTime.now());
        if (remaining <= Duration.zero) {
          _ticker?.cancel();
          _refreshCooldown(); // the vault decides whether it's really over
        } else {
          setState(() => _cooldown = remaining);
        }
      });
    }
  }

  Future<void> _initBiometrics() async {
    final vault = VaultSecurityManager.instance;
    final enabled = await vault.isBiometricEnabled();
    // Fingerprint unlock may have been switched off earlier, when nobody was
    // looking; make sure the user still gets told why.
    final notice = !enabled && await vault.hasBiometricInvalidatedNotice();
    if (!mounted) return;
    setState(() {
      _biometricEnabled = enabled;
      if (notice) _error = const BiometricFailure(BiometricFailureReason.keyInvalidated).message;
    });
    if (enabled) await _attemptBiometricUnlock();
  }

  Future<void> _openRecovery() async {
    final recovered = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const RecoverVaultScreen()),
    );
    if (recovered == true) await _completeUnlock();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _errorResetTimer?.cancel();
    _passcodeController.dispose();
    super.dispose();
  }

  Future<void> _completeUnlock() async {
    if (!mounted) return;
    // The user has been through this screen (and its explanation), so stop showing it.
    unawaited(VaultSecurityManager.instance.clearBiometricNotice());
    setState(() {
      _dialState = VaultDialState.unlocked;
      _isAuthenticating = false;
    });
    if (!MediaQuery.disableAnimationsOf(context)) {
      await Future.delayed(const Duration(milliseconds: 280));
    }
    if (mounted) {
      widget.onUnlocked();
    }
  }

  Future<void> _attemptBiometricUnlock() async {
    setState(() {
      _error = null;
      _dialState = VaultDialState.authenticating;
    });
    try {
      await VaultSecurityManager.instance.unlockWithBiometrics();
      await _completeUnlock();
    } on BiometricFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _dialState = VaultDialState.locked;
        _error = e.message; // null when the user just cancelled
        if (e.reason == BiometricFailureReason.keyInvalidated) _biometricEnabled = false;
      });
    }
  }

  Future<void> _unlockWithPasscode() async {
    final pass = _passcodeController.text.trim();
    if (pass.isEmpty) return;

    _errorResetTimer?.cancel();
    setState(() {
      _error = null;
      _isAuthenticating = true;
      _dialState = VaultDialState.authenticating;
    });

    final attempt = await VaultSecurityManager.instance.attemptPasscodeUnlock(pass);
    if (!mounted) return;
    if (attempt.succeeded) {
      await _completeUnlock();
      return;
    }
    if (attempt.wiped) {
      widget.onWiped?.call();
      return;
    }

    await _refreshCooldown();
    if (!mounted) return;
    setState(() {
      _error = _wrongMessage(attempt);
      _isAuthenticating = false;
      _dialState = VaultDialState.error;
    });
    _errorResetTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted && _dialState == VaultDialState.error) {
        setState(() => _dialState = VaultDialState.locked);
      }
    });
  }

  /// What to tell the user after a passcode that didn't work.
  String _wrongMessage(PasscodeAttempt a) {
    // Already in a cooldown: the passcode wasn't even checked.
    if (a.nextCooldown == null) {
      return 'Passcode is locked. Try again in ${formatWait(a.lockedOutFor)}.';
    }
    final b = StringBuffer('Incorrect passcode. ');
    if (a.isLockedOut) {
      b.write('Too many wrong tries. Try again in ${formatWait(a.lockedOutFor)}.');
    } else {
      final n = a.attemptsLeft;
      b.write('$n ${n == 1 ? 'try' : 'tries'} left before a ${formatWait(a.nextCooldown!)} wait.');
    }
    final wipe = a.attemptsUntilWipe;
    if (wipe != null && wipe <= 10) {
      b.write(' Warning: after $wipe more wrong ${wipe == 1 ? 'try' : 'tries'} this vault will be erased.');
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 48,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    VaultLockDial(state: _dialState, size: 112),
                    const SizedBox(height: 18),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ValeyLogo(size: 26),
                        SizedBox(width: 10),
                        Text(
                          'VALEY',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 3.0,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _biometricEnabled
                          ? 'Use your fingerprint or Master Passcode'
                          : 'Enter your Master Passcode',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 32),
                    TextField(
                      controller: _passcodeController,
                      enabled: !_inCooldown,
                      obscureText: true,
                      style: const TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                      decoration: InputDecoration(
                        hintText: 'Master Passcode',
                        hintStyle: const TextStyle(color: Colors.white24),
                        filled: true,
                        fillColor: const Color(0xFF131D31),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 16,
                        ),
                      ),
                      onSubmitted: (_) => _unlockWithPasscode(),
                    ),
                    if (_inCooldown) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'Passcode locked for ${formatWait(_cooldown)}',
                              style: const TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _biometricEnabled
                                  ? 'Your fingerprint still works.'
                                  : 'Your recovery code still works ("Forgot passcode?").',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.lightBlueAccent.shade700,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed:
                            _isAuthenticating || _inCooldown ? null : _unlockWithPasscode,
                        child: _isAuthenticating
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text(
                                'Unlock Vault',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                      ),
                    ),
                    if (_biometricEnabled) ...[
                      const SizedBox(height: 16),
                      IconButton(
                        icon: const Icon(
                          Icons.fingerprint,
                          color: Colors.lightBlueAccent,
                          size: 36,
                        ),
                        tooltip: 'Unlock with fingerprint',
                        onPressed: _isAuthenticating ? null : _attemptBiometricUnlock,
                      ),
                    ],
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _isAuthenticating ? null : _openRecovery,
                      child: const Text(
                        'Forgot passcode?',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
