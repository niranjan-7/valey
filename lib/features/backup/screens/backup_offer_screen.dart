import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/backup/backup_service.dart';
import '../../../core/backup/backup_storage.dart';
import '../../../core/backup/google_drive_auth.dart';

/// Last step of setup: offer Google Drive backup. Pops when done, whether or
/// not it was turned on. Only shown in builds where Google backup is set up.
class BackupOfferScreen extends StatefulWidget {
  const BackupOfferScreen({super.key});

  @override
  State<BackupOfferScreen> createState() => _BackupOfferScreenState();
}

class _BackupOfferScreenState extends State<BackupOfferScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _turnOn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = await GoogleDriveAuth.instance.signIn();
      await BackupService.instance.setEnabled(true, account: email);
      // Don't make the user wait for the upload.
      unawaited(BackupService.instance.backupNow());
      if (mounted) Navigator.of(context).pop();
    } on BackupException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
                const Icon(Icons.cloud_upload_outlined, color: Colors.lightBlueAccent, size: 56),
                const SizedBox(height: 20),
                const Text(
                  'Back up to Google Drive?',
                  style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Text(
                  "If you lose or replace your phone, you can get everything back. "
                  "Your data is encrypted on this phone before it's uploaded, so Google can't read it, "
                  "and it only opens with your passcode or recovery code. Valey stores it in a hidden "
                  "folder that only Valey can see.\n\nYou can change this any time in Security → Backup.",
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14, height: 1.45),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
                ],
                const Spacer(),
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
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Text('Sign in with Google', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: const Text('Not now', style: TextStyle(color: Colors.white70)),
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
