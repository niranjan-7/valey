import 'package:valey/core/motion/valey_haptics.dart';
import 'package:flutter/material.dart';
import '../../backup/screens/restore_from_file_screen.dart';
import 'package:valey/core/theme/valey_logo.dart';
import '../../../core/motion/valey_motion_widgets.dart';
import '../../../data/models/region_config.dart';
import '../../../data/database/database_helper.dart';
import '../../../core/security/vault_security_manager.dart';
import '../../../core/backup/google_drive_auth.dart';
import '../../backup/screens/backup_offer_screen.dart';
import '../../backup/screens/restore_from_drive_screen.dart';
import 'biometric_setup_screen.dart';
import 'recovery_code_screen.dart';

class OnboardingCountryScreen extends StatefulWidget {
  final VoidCallback onComplete;

  const OnboardingCountryScreen({super.key, required this.onComplete});

  @override
  State<OnboardingCountryScreen> createState() => _OnboardingCountryScreenState();
}

class _OnboardingCountryScreenState extends State<OnboardingCountryScreen> {
  CountryRegion _selectedRegion = CountryRegion.india;
  int _currentStep = 0;

  final _passcodeController = TextEditingController();
  final _confirmPasscodeController = TextEditingController();
  String? _passcodeError;
  bool _isSettingUp = false;

  Future<void> _finishSetup() async {
    final pass = _passcodeController.text.trim();
    final confirm = _confirmPasscodeController.text.trim();

    final problem = VaultSecurityManager.validatePasscode(pass);
    if (problem != null) {
      setState(() => _passcodeError = problem);
      return;
    }
    if (pass != confirm) {
      setState(() => _passcodeError = 'Passcodes do not match');
      return;
    }

    setState(() {
      _passcodeError = null;
      _isSettingUp = true;
    });

    try {
      // 1. Create the vault: random data key, passcode slot, recovery slot
      final recoveryCode = await VaultSecurityManager.instance.setupVault(pass);

      // 2. Save selected country preset
      await DatabaseHelper.instance.setSetting('primary_region', _selectedRegion.name);
      await DatabaseHelper.instance.setSetting('is_onboarded', 'true');

      // 3. No banks are pre-added: pick yours from the catalog on the Banks tab.

      // 4. Show the recovery code once (must be confirmed), then offer
      //    fingerprint unlock.
      if (!mounted) return;
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => RecoveryCodeScreen(code: recoveryCode)),
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const BiometricSetupScreen()),
      );
      if (!mounted) return;
      if (GoogleDriveAuth.isConfigured) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const BackupOfferScreen()),
        );
      }

      widget.onComplete();
    } catch (e) {
      if (mounted) {
        setState(() {
          _passcodeError = 'Setup failed: $e';
          _isSettingUp = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              // Brand Tagline
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.lightBlueAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const ValeyLogo(size: 26),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'VALEY',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2.0,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final isPasscodeStep =
                        child.key == const ValueKey('onboarding-step-1');
                    final beginOffset = isPasscodeStep
                        ? const Offset(0.12, 0.0)
                        : const Offset(-0.12, 0.0);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: beginOffset,
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: _currentStep == 0
                      ? _buildRegionStep(context)
                      : _buildPasscodeStep(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRegionStep(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      key: const ValueKey('onboarding-step-0'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Select Your Primary Region',
          style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'Valey adapts routing codes, accounts, and bank templates to match your local banking system.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
        ),
        const SizedBox(height: 24),
        Expanded(
          child: ListView.builder(
            itemCount: CountryRegion.values.length,
            itemBuilder: (context, index) {
              final reg = CountryRegion.values[index];
              final isSelected = reg == _selectedRegion;

              return ValeyStaggeredReveal(
                index: index,
                child: Semantics(
                  button: true,
                  selected: isSelected,
                  child: GestureDetector(
                  onTap: () {
                    ValeyHaptics.select();
                    setState(() => _selectedRegion = reg);
                  },
                  child: AnimatedContainer(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? Colors.lightBlueAccent.withValues(alpha: 0.14)
                          : const Color(0xFF131D31),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected ? Colors.lightBlueAccent : Colors.white10,
                        width: isSelected ? 1.6 : 1,
                      ),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: Colors.lightBlueAccent.withValues(alpha: 0.18),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : const [],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                reg.displayName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${reg.routingCodeLabel} • ${reg.secondaryIdentifierLabel}',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.5),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        AnimatedScale(
                          scale: isSelected ? 1.0 : 0.0,
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          child: const Icon(
                            Icons.check_circle,
                            color: Colors.lightBlueAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.lightBlueAccent.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () {
              ValeyHaptics.select();
              setState(() => _currentStep = 1);
            },
            child: const Text(
              'Continue to Passcode',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ),
        Center(
          child: TextButton.icon(
            icon: const Icon(Icons.folder_open_outlined, size: 18),
            label: const Text('Restore from a backup file'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => RestoreFromFileScreen(onRestored: _finishRestore)),
            ),
          ),
        ),
        if (GoogleDriveAuth.isConfigured)
          Center(
            child: TextButton.icon(
              icon: const Icon(Icons.cloud_download_outlined, size: 18),
              label: const Text('Restore from Google Drive'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => RestoreFromDriveScreen(onRestored: _finishRestore)),
              ),
            ),
          ),
      ],
    );
  }

  /// A vault was restored from a backup: leave the restore screen and open it.
  void _finishRestore() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    widget.onComplete();
  }

  Widget _buildPasscodeStep(BuildContext context) {
    return LayoutBuilder(
      key: const ValueKey('onboarding-step-1'),
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Create Master Passcode',
                    style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your passcode protects everything on this phone. Valey has no server and no account, so nobody can reset it for you. Next you get a recovery code; keep it safe.',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
                  ),
                  const SizedBox(height: 28),
                  TextField(
                    controller: _passcodeController,
                    obscureText: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Master Passcode',
                      hintText: 'Choose a strong passcode',
                      labelStyle: const TextStyle(color: Colors.white60),
                      filled: true,
                      fillColor: const Color(0xFF131D31),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _confirmPasscodeController,
                    obscureText: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Confirm Master Passcode',
                      labelStyle: const TextStyle(color: Colors.white60),
                      filled: true,
                      fillColor: const Color(0xFF131D31),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  if (_passcodeError != null) ...[
                    const SizedBox(height: 12),
                    Text(_passcodeError!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                  ],
                  const Spacer(),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setState(() => _currentStep = 0),
                        child: const Text('Back', style: TextStyle(color: Colors.white60)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.lightBlueAccent.shade700,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: _isSettingUp ? null : _finishSetup,
                            child: _isSettingUp
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : const Text('Open Vault', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
