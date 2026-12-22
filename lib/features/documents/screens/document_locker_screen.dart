import 'package:flutter/material.dart';
import 'package:valey/core/motion/valey_skeleton.dart';
import '../../../core/motion/valey_motion_widgets.dart';
import '../../../data/models/vault_document.dart';
import '../../../data/database/database_helper.dart';
import '../../../data/database/document_store.dart';
import 'document_viewer_screen.dart';
import '../widgets/confirm_delete_document.dart';

class DocumentLockerScreen extends StatefulWidget {
  const DocumentLockerScreen({super.key});

  @override
  State<DocumentLockerScreen> createState() => _DocumentLockerScreenState();
}

class _DocumentLockerScreenState extends State<DocumentLockerScreen> {
  List<VaultDocument> _documents = [];
  bool _isLoading = true;
  String _selectedCategory = 'ALL';

  @override
  void initState() {
    super.initState();
    DatabaseHelper.changes.addListener(_loadDocuments);
    _loadDocuments();
  }

  @override
  void dispose() {
    DatabaseHelper.changes.removeListener(_loadDocuments);
    super.dispose();
  }

  Future<void> _loadDocuments() async {
    _loadCardLabels();
    final all = await DatabaseHelper.instance.getAllDocuments();
    if (mounted) {
      setState(() {
        _documents = all;
        _isLoading = false;
      });
    }
  }

  /// Which card each proof belongs to, by card id.
  Map<String, String> _cardLabels = {};

  Future<void> _loadCardLabels() async {
    final cards = await DatabaseHelper.instance.getAllCards();
    if (mounted) setState(() => _cardLabels = {for (final c in cards) c.id: c.cardLabel});
  }

  List<VaultDocument> get _filteredDocuments {
    if (_selectedCategory == 'ALL') return _documents;
    return _documents.where((d) => d.category.name == _selectedCategory).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Proof & Document Locker', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                _buildFilterChip('ALL', 'All Proofs'),
                _buildFilterChip('ltfProof', '💎 Lifetime Free'),
                _buildFilterChip('applicationForm', '📝 Applications'),
                _buildFilterChip('feeWaiverProof', '🏷️ Fee Waivers'),
                _buildFilterChip('emailBackup', '✉️ Email Backups'),
              ],
            ),
          ),

          const SizedBox(height: 8),

          Expanded(
            child: _isLoading
                ? const ValeyListSkeleton(rows: 5, rowHeight: 72)
                : _filteredDocuments.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32.0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.folder_open_rounded, color: Colors.white24, size: 56),
                              const SizedBox(height: 12),
                              const Text(
                                'No Documents Found',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Store credit card application PDFs and Lifetime Free (LTF) email proofs directly under any card in the vault.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        itemCount: _filteredDocuments.length,
                        itemBuilder: (context, index) {
                          final doc = _filteredDocuments[index];
                          return ValeyStaggeredReveal(
                            key: ValueKey('doc-${doc.id}-$_selectedCategory'),
                            index: index,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF131D31),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.white10),
                              ),
                              child: ListTile(
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => DocumentViewerScreen(document: doc)),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                                leading: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(doc.category.badgeEmoji, style: const TextStyle(fontSize: 20)),
                                ),
                                title: Text(
                                  doc.title,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  [doc.category.displayName, doc.formattedFileSize, ?_cardLabels[doc.parentId]].join(' • '),
                                  style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 11),
                                ),
                                trailing: IconButton(
                                  tooltip: 'Delete ${doc.title}',
                                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                  onPressed: () async {
                                    if (!await confirmDeleteDocument(context, doc.title)) return;
                                    await DocumentStore.instance.deleteDocument(doc);
                                    _loadDocuments();
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String value, String label) {
    return ValeyFilterPill(
      label: label,
      isSelected: _selectedCategory == value,
      onTap: () => setState(() => _selectedCategory = value),
    );
  }
}
