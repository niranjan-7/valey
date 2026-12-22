import 'package:google_sign_in/google_sign_in.dart';
import 'backup_storage.dart';

/// Signs in to Google for Drive backups.
///
/// Valey asks for exactly one permission: [scope], the private "app data"
/// folder in Drive. It can't see the user's other files.
///
/// Needs a Google Cloud project (see docs/GOOGLE_DRIVE_SETUP.md). Its Web
/// client ID is given at build time, so anyone who forks Valey uses their own:
///
///     flutter build apk --dart-define=GOOGLE_SERVER_CLIENT_ID=1234-abc.apps.googleusercontent.com
class GoogleDriveAuth {
  GoogleDriveAuth._();
  static final GoogleDriveAuth instance = GoogleDriveAuth._();

  static const String scope = 'https://www.googleapis.com/auth/drive.appdata';
  static const String serverClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  /// False in builds made without a client ID: Drive backup is then hidden
  /// instead of failing.
  static bool get isConfigured => serverClientId.isNotEmpty;

  bool _initialized = false;
  String? _email;

  /// The signed-in account, if known.
  String? get email => _email;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(serverClientId: serverClientId);
    _initialized = true;
  }

  /// Shows Google's account picker and asks for permission to use the app
  /// data folder. Returns the account's email.
  Future<String> signIn() async {
    if (!isConfigured) {
      throw const BackupException('Google backup isn\'t set up in this build of Valey.');
    }
    try {
      await _ensureInitialized();
      final account = await GoogleSignIn.instance.authenticate(scopeHint: const [scope]);
      await account.authorizationClient.authorizeScopes(const [scope]);
      _email = account.email;
      return account.email;
    } on GoogleSignInException catch (e) {
      throw BackupException(_friendly(e));
    }
  }

  /// Signs back in without showing anything, if the user did so before.
  /// Returns the email, or null if they need to sign in again.
  Future<String?> restoreSession() async {
    if (!isConfigured) return null;
    try {
      await _ensureInitialized();
      final account = await GoogleSignIn.instance.attemptLightweightAuthentication();
      if (account == null) return null;
      final authorized = await account.authorizationClient.authorizationForScopes(const [scope]);
      if (authorized == null) return null;
      _email = account.email;
      return account.email;
    } on GoogleSignInException {
      return null;
    }
  }

  /// `Authorization` headers for Drive. Never shows UI; throws
  /// [BackupException] with `needsSignIn` if the user has to sign in again.
  Future<Map<String, String>> headers() async {
    try {
      await _ensureInitialized();
      final h = await GoogleSignIn.instance.authorizationClient.authorizationHeaders(const [scope]);
      if (h == null) {
        throw const BackupException('Sign in to Google to continue.', needsSignIn: true);
      }
      return h;
    } on GoogleSignInException {
      throw const BackupException('Sign in to Google to continue.', needsSignIn: true);
    }
  }

  /// Signs out and withdraws Valey's access to the app data folder.
  Future<void> signOut() async {
    _email = null;
    try {
      await _ensureInitialized();
      await GoogleSignIn.instance.disconnect();
    } catch (_) {
      // Already signed out is fine.
    }
  }

  static String _friendly(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.canceled:
        return 'Sign-in was cancelled.';
      case GoogleSignInExceptionCode.clientConfigurationError:
      case GoogleSignInExceptionCode.providerConfigurationError:
        return 'Google sign-in isn\'t set up correctly for this build of Valey.';
      case GoogleSignInExceptionCode.uiUnavailable:
        return 'Google sign-in couldn\'t be shown. Try again.';
      default:
        return 'Google sign-in didn\'t work. Check your connection and try again.';
    }
  }
}
