import 'dart:async';
import 'package:flutter/material.dart';
import '../screens/add_card_screen.dart';
import 'package:valey/core/motion/valey_haptics.dart';
import '../../../core/motion/security_motion_widgets.dart';
import '../../../features/documents/attachment_picker.dart';
import '../../../features/documents/screens/document_viewer_screen.dart';
import '../../../core/security/memory_sanitizer.dart';
import '../../../data/models/card_item.dart';
import '../../../data/models/vault_document.dart';
import '../../../data/database/database_helper.dart';
import '../../../data/database/document_store.dart';
import '../../../core/security/clipboard_butler.dart';
import '../../../core/security/biometric_gateway.dart';
import '../../../core/export/vault_export_engine.dart';
import 'package:share_plus/share_plus.dart';
import 'valey_card_mesh_view.dart';
import '../../documents/widgets/confirm_delete_document.dart';

class CardDetailDrawer extends StatefulWidget {
  final CardItem card;
  final VoidCallback onCardChanged;

  const CardDetailDrawer({
    super.key,
    required this.card,
    required this.onCardChanged,
  });

  @override
  State<CardDetailDrawer> createState() => _CardDetailDrawerState();
}

class _CardDetailDrawerState extends State<CardDetailDrawer> {
  final BiometricGateway _biometrics = BiometricGateway();
  bool _isCvvRevealed = false;
  bool _isPinRevealed = false;
  bool _isCardFlipped = false;
  List<VaultDocument> _documents = [];
  bool _isLoadingDocs = true;

  @override
  void initState() {
    super.initState();
    _loadAttachedDocuments();
    _loadBankName();
  }

  Timer? _autoHideTimer;
  String? _bankName;

  Future<void> _loadBankName() async {
    final id = widget.card.institutionId;
    if (id == null) return;
    final banks = await DatabaseHelper.instance.getAllInstitutions();
    for (final b in banks) {
      if (b.id == id) {
        if (mounted) setState(() => _bankName = b.name);
        return;
      }
    }
  }

  /// Opens the full card form. The card's CVV and PIN are in that form, so the
  /// same fingerprint or device-credential check as revealing them applies.
  Future<void> _editCard() async {
    final outcome = await _biometrics.authenticate(reason: 'Authenticate to edit this card');
    if (!mounted) return;
    if (!outcome.ok) {
      _showAuthMessage(outcome);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddCardScreen(editing: widget.card, onSaved: widget.onCardChanged),
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  /// A revealed CVV or PIN hides itself again after 15 seconds.
  void _scheduleAutoHide() {
    _autoHideTimer?.cancel();
    _autoHideTimer = Timer(const Duration(seconds: 15), () {
      if (!mounted) return;
      setState(() {
        _isCvvRevealed = false;
        _isPinRevealed = false;
        _isCardFlipped = false;
      });
    });
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    super.dispose();
  }

  Future<void> _togglePin() async {
    ValeyHaptics.medium();
    await DatabaseHelper.instance.upsertCard(widget.card.copyWithPinned(!widget.card.isPinned));
    widget.onCardChanged();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _loadAttachedDocuments() async {
    setState(() => _isLoadingDocs = true);
    final docs = await DatabaseHelper.instance.getDocumentsForParent(widget.card.id);
    if (mounted) {
      setState(() {
        _documents = docs;
        _isLoadingDocs = false;
      });
    }
  }

  Future<void> _revealCvv() async {
    if (_isCvvRevealed) {
      setState(() {
        _isCvvRevealed = false;
        _isCardFlipped = false;
      });
      return;
    }
    final outcome = await _biometrics.authenticate(
      reason: 'Authenticate to reveal card CVV',
    );
    if (!mounted) return;
    if (outcome.ok) {
      setState(() {
        _isCvvRevealed = true;
        _isCardFlipped = true;
      });
      _scheduleAutoHide();
    } else {
      _showAuthMessage(outcome);
    }
  }

  void _showAuthMessage(AuthOutcome outcome) {
    final message = outcome.message;
    if (message == null) return; // User cancelled: nothing to say.
    _showMessage(message);
  }

  Future<void> _revealPin() async {
    if (_isPinRevealed) {
      setState(() => _isPinRevealed = false);
      return;
    }
    final outcome = await _biometrics.authenticate(
      reason: 'Authenticate to reveal ATM PIN',
    );
    if (!mounted) return;
    if (outcome.ok) {
      setState(() {
        _isPinRevealed = true;
        _isCardFlipped = true;
      });
      _scheduleAutoHide();
    } else {
      _showAuthMessage(outcome);
    }
  }

  Future<void> _exportThisCard() async {
    final pwdCtrl = TextEditingController();
    String? error;
    final pwd = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('Export Card & Proofs', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Create an encryption password for this .cardvault container. All attached application PDFs and LTF proofs will be bundled inside.',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: pwdCtrl,
              obscureText: true,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Container Passphrase',
                labelStyle: const TextStyle(color: Colors.white60),
                errorText: error,
                errorMaxLines: 3,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final password = pwdCtrl.text.trim();
              final problem = VaultExportEngine.validateExportPassword(password);
              if (problem != null) {
                setDialogState(() => error = problem);
                return;
              }
              Navigator.pop(ctx, password);
            },
            child: const Text('Export', style: TextStyle(color: Colors.lightBlueAccent)),
          ),
        ],
      )),
    );
    if (pwd == null || !mounted) return;

    // Deriving the key takes a few seconds, so show that something is happening.
    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: Color(0xFF1E293B),
          content: Row(
            children: [
              CircularProgressIndicator(strokeWidth: 2),
              SizedBox(width: 16),
              Expanded(child: Text('Encrypting…', style: TextStyle(color: Colors.white))),
            ],
          ),
        ),
      ),
    );
    navigator.push(progress);

    String message;
    try {
      final result = await VaultExportEngine.exportSingleCard(card: widget.card, exportPassword: pwd);
      message = switch (result.status) {
        ShareResultStatus.success => 'Encrypted export sent to the app you chose.',
        ShareResultStatus.dismissed => 'Export cancelled. Nothing was saved.',
        ShareResultStatus.unavailable => 'Export created. Check the app you shared it to.',
      };
    } catch (_) {
      message = "Couldn't export this card. Please try again.";
    }
    if (progress.isActive) navigator.removeRoute(progress);
    _showMessage(message);
  }

  Future<void> _copyToClipboard(String label, String text) async {
    await ClipboardButler.instance.copySensitive(
      text: text,
      label: label,
      timeoutSeconds: 30,
    );
  }

  /// A dialog, because a snackbar would be drawn behind this bottom sheet.
  void _showMessage(String message) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        content: Text(message, style: const TextStyle(color: Colors.white)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _pickAndAttachDocument() async {
    final PickedAttachment? picked;
    try {
      // Reads the file into memory and deletes the picker's plaintext copy.
      picked = await AttachmentPicker.pick();
    } on AttachmentException catch (e) {
      _showMessage(e.message);
      return;
    }
    if (picked == null || !mounted) return;

    try {
      final category = await _promptDocumentCategory();
      if (category == null) return;

      await DocumentStore.instance.saveDocument(
        parentType: 'card',
        parentId: widget.card.id,
        title: picked.name,
        category: category,
        mimeType: picked.mimeType,
        rawBytes: picked.bytes,
      );
      await _loadAttachedDocuments();
    } on StateError {
      // The vault locked while the dialog was open; nothing was saved.
      _showMessage('Valey locked before the file was saved. Please try again.');
    } finally {
      MemorySanitizer.zeroMemory(picked.bytes);
    }
  }

  void _openDocument(VaultDocument doc) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DocumentViewerScreen(document: doc)),
    );
  }

  Future<DocumentCategory?> _promptDocumentCategory() async {
    return showDialog<DocumentCategory>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Select Document Category'),
        children: DocumentCategory.values.map((cat) {
          return SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, cat),
            child: Row(
              children: [
                Text(cat.badgeEmoji, style: const TextStyle(fontSize: 18)),
                const SizedBox(width: 12),
                Text(cat.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          );
        }).toList()
          ..add(SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', textAlign: TextAlign.end),
          )),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A), // Dark slate
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top drag bar
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Interactive 3D Mesh Card Preview (Tap to Flip Front/Back, Drag/Tilt for Light)
              ValeyCardMeshView(
                bankName: _bankName,
                card: widget.card,
                showFullNumber: true,
                flippable: true,
                isFlipped: _isCardFlipped,
                onFlipChanged: (flipped) => setState(() => _isCardFlipped = flipped),
                isCvvRevealed: _isCvvRevealed,
                isPinRevealed: _isPinRevealed,
                onRevealCvvRequested: _revealCvv,
              ),

              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 12),
                  child: Text(
                    _isCardFlipped
                        ? 'Tap card to flip to front • Drag or tilt for sheen'
                        : 'Tap card to flip for CVV & stripe • Drag or tilt for sheen',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildActionButton(
                        icon: widget.card.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                        label: widget.card.isPinned ? 'Unpin' : 'Pin to top',
                        onTap: _togglePin,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildActionButton(
                        icon: Icons.edit_outlined,
                        label: 'Edit card',
                        onTap: _editCard,
                      ),
                    ),
                  ],
                ),
              ),

              // Live 30s Clipboard Self-Destruct Ring
              const ClipboardCountdownBanner(),

              // Credentials Strip: Number, CVV, ATM PIN
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    // Copy Number Button
                    Expanded(
                      flex: 2,
                      child: _buildActionButton(
                        icon: Icons.copy_rounded,
                        label: 'Copy Number',
                        onTap: () => _copyToClipboard('Card Number', widget.card.cardNumber),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Reveal CVV Button
                    Expanded(
                      flex: 1,
                      child: _buildActionButton(
                        icon: _isCvvRevealed ? Icons.visibility_off : Icons.lock_outline,
                        label: _isCvvRevealed ? widget.card.cvv : 'CVV',
                        customLabelWidget: CipherRevealText(
                          text: widget.card.cvv,
                          maskedText: 'CVV',
                          revealed: _isCvvRevealed,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'monospace',
                          ),
                        ),
                        onTap: _revealCvv,
                        onLongPress: _isCvvRevealed
                            ? () => _copyToClipboard('CVV', widget.card.cvv)
                            : null,
                      ),
                    ),
                    if (widget.card.atmPin != null && widget.card.atmPin!.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      // Reveal PIN Button
                      Expanded(
                        flex: 1,
                        child: _buildActionButton(
                          icon: _isPinRevealed ? Icons.visibility_off : Icons.pin,
                          label: _isPinRevealed ? widget.card.atmPin! : 'PIN',
                          customLabelWidget: CipherRevealText(
                            text: widget.card.atmPin!,
                            maskedText: 'PIN',
                            revealed: _isPinRevealed,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'monospace',
                            ),
                          ),
                          onTap: _revealPin,
                        ),
                      ),
                    ],
                    const SizedBox(width: 10),
                    // Export Card & Proofs Button
                    Expanded(
                      flex: 1,
                      child: _buildActionButton(
                        icon: Icons.archive_outlined,
                        label: 'Export',
                        onTap: _exportThisCard,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // Attached Documents & Proofs Section
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.shield_outlined, color: Colors.amber, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Documents & Proofs (${_documents.length})',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, color: Colors.lightBlueAccent),
                      tooltip: 'Attach Application PDF or LTF Proof',
                      onPressed: _pickAndAttachDocument,
                    ),
                  ],
                ),
              ),

              if (_isLoadingDocs)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16.0),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (_documents.isEmpty)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.attach_file_rounded, color: Colors.white38),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'No application PDFs or LTF proofs attached yet. Tap + to store your approval emails or agreements.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _documents.length,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemBuilder: (context, index) {
                    final doc = _documents[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: ListTile(
                        onTap: () => _openDocument(doc),
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(doc.category.badgeEmoji, style: const TextStyle(fontSize: 18)),
                        ),
                        title: Text(
                          doc.title,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${doc.category.displayName} • ${doc.formattedFileSize}',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
                        ),
                        trailing: IconButton(
                          tooltip: 'Delete ${doc.title}',
                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                          onPressed: () async {
                            if (!await confirmDeleteDocument(context, doc.title)) return;
                            await DocumentStore.instance.deleteDocument(doc);
                            await _loadAttachedDocuments();
                          },
                        ),
                      ),
                    );
                  },
                ),

              const SizedBox(height: 20),

              // Delete Card Option
              Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.delete_forever, color: Colors.redAccent, size: 20),
                  label: const Text('Delete Card From Vault', style: TextStyle(color: Colors.redAccent)),
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: const Color(0xFF1E293B),
                        title: const Text('Delete Card?', style: TextStyle(color: Colors.white)),
                        content: const Text(
                          'This will permanently remove this card and all attached proof documents.',
                          style: TextStyle(color: Colors.white70),
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
                          ),
                        ],
                      ),
                    );

                    if (confirm == true) {
                      await DocumentStore.instance.deleteCardWithDocuments(widget.card.id);
                      widget.onCardChanged();
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    Widget? customLabelWidget,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(height: 6),
              customLabelWidget ??
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
