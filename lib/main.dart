import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core/motion/card_shader_cache.dart';
import 'core/backup/backup_service.dart';
import 'core/preferences.dart';
import 'core/security/auto_lock_guard.dart';
import 'core/theme/valey_logo.dart';
import 'core/theme/valey_theme.dart';
import 'core/security/clipboard_butler.dart';
import 'core/security/temp_file_hygiene.dart';
import 'core/security/vault_security_manager.dart';
import 'data/database/database_helper.dart';
import 'data/database/document_store.dart';
import 'features/onboarding/screens/onboarding_country_screen.dart';
import 'features/onboarding/screens/unlock_screen.dart';
import 'features/cards/screens/vault_home_screen.dart';

/// Lets the app close every open screen when the vault locks.
final GlobalKey<NavigatorState> valeyNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> valeyMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Increase to ask the app to lock itself (for example after a backup was
/// merged in, so every screen reloads from the new data).
final ValueNotifier<int> valeyLockRequests = ValueNotifier<int>(0);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Remove plaintext/staged file copies left in the cache by earlier sessions.
  unawaited(TempFileHygiene.sweep());

  // If too many wrong passcodes erase the vault, remove the data files too.
  VaultSecurityManager.instance.wipeHooks.addAll([
    DatabaseHelper.instance.wipeAll,
    DocumentStore.instance.wipeAll,
    TempFileHygiene.sweep,
  ]);

  // Back up after changes, and let "erase after 30 wrong passcodes" know
  // whether a backup exists to restore from.
  final backup = BackupService.instance;
  DatabaseHelper.instance.onDataChanged = backup.markChanged;
  VaultSecurityManager.instance.onKeysChanged = backup.markChanged;
  VaultSecurityManager.instance.hasBackup = () => backup.hasSuccessfulBackup;
  unawaited(backup.init());

  // Set system UI overlay style
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF0F172A),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  runApp(const ValeyApp());
}

class ValeyApp extends StatefulWidget {
  const ValeyApp({super.key});

  @override
  State<ValeyApp> createState() => _ValeyAppState();
}

class _ValeyAppState extends State<ValeyApp> with WidgetsBindingObserver {
  bool _isInitialized = false;
  bool _isLoading = true;
  bool _isUnlocked = false;

  /// Hides app content in the task switcher / during system prompts.
  bool _obscured = false;
  Timer? _lockTimer;
  DateTime? _backgroundedAt;
  Duration _grace = AutoLockGuard.normalGrace;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(CardShaderCache.instance.ensureLoaded());
    valeyLockRequests.addListener(_lockVault);
    _checkVaultStatus();
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    valeyLockRequests.removeListener(_lockVault);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
        // Fires for the biometric prompt, share sheet, app switcher, etc.
        // Cover the content but don't lock yet.
        if (mounted) setState(() => _obscured = true);
        break;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (mounted) setState(() => _obscured = true);
        if (_backgroundedAt == null) {
          _backgroundedAt = DateTime.now();
          // Read the grace on the way out: by the time Valey resumes, a picker
          // or share sheet has already given up its extended allowance.
          _grace = AutoLockGuard.currentGrace;
        }
        _lockTimer ??= Timer(_grace, _lockVault);
        break;
      case AppLifecycleState.resumed:
        unawaited(ClipboardButler.instance.onAppResumed());
        final since = _backgroundedAt;
        _backgroundedAt = null;
        _lockTimer?.cancel();
        _lockTimer = null;
        if (since != null &&
            DateTime.now().difference(since) >= _grace) {
          _lockVault();
        }
        if (mounted) setState(() => _obscured = false);
        break;
      case AppLifecycleState.detached:
        VaultSecurityManager.instance.lock();
        break;
    }
  }

  void _lockVault() {
    _lockTimer?.cancel();
    _lockTimer = null;
    VaultSecurityManager.instance.lock();
    // Swapping `home` alone isn't enough: screens, dialogs and bottom sheets
    // pushed on top of it would stay visible (card details, documents...).
    valeyNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    valeyMessengerKey.currentState?.clearSnackBars();
    if (mounted && _isInitialized) {
      setState(() => _isUnlocked = false);
    }
  }

  /// Called once the vault key is available.
  void _onUnlocked() {
    unawaited(TempFileHygiene.sweep());
    unawaited(BackupService.instance.onUnlocked());
    setState(() => _isUnlocked = true);
  }

  Future<void> _checkVaultStatus() async {
    final initialized = await VaultSecurityManager.instance.isVaultInitialized();
    if (initialized) await AppPreferences.load();
    if (mounted) {
      setState(() {
        _isInitialized = initialized;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Valey',
      navigatorKey: valeyNavigatorKey,
      scaffoldMessengerKey: valeyMessengerKey,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          ?child,
          if (_obscured)
            const ColoredBox(
              color: Color(0xFF090D16),
              child: Center(
                child: Icon(Icons.lock_outline, color: Colors.white24, size: 48),
              ),
            ),
        ],
      ),
      theme: buildValeyTheme(),
      home: _isLoading
          ? const Scaffold(
              backgroundColor: ValeyColors.background,
              body: Center(child: ValeyLogo(size: 72)),
            )
          : !_isInitialized
              ? OnboardingCountryScreen(
                  onComplete: () {
                    _isInitialized = true;
                    _onUnlocked();
                  },
                )
              : !_isUnlocked
                  ? UnlockScreen(
                      onUnlocked: _onUnlocked,
                      onWiped: () => setState(() {
                        // The vault was erased: back to a fresh start.
                        _isInitialized = false;
                        _isUnlocked = false;
                      }),
                    )
                  : VaultHomeScreen(
                      onLock: _lockVault,
                    ),
    );
  }
}
