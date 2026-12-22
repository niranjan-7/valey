import 'package:flutter/material.dart';
import 'package:valey/core/motion/valey_skeleton.dart';
import '../../../core/motion/valey_motion_widgets.dart';
import '../../../data/models/institution.dart';
import '../../../data/database/database_helper.dart';
import '../../../core/banks/bank_catalog.dart';
import 'bank_detail_screen.dart';
import 'bank_picker_screen.dart';

class BankingHousesScreen extends StatefulWidget {
  final VoidCallback onDataChanged;

  const BankingHousesScreen({super.key, required this.onDataChanged});

  @override
  State<BankingHousesScreen> createState() => _BankingHousesScreenState();
}

class _BankingHousesScreenState extends State<BankingHousesScreen> {
  List<Institution> _institutions = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    DatabaseHelper.changes.addListener(_loadInstitutions);
    _loadInstitutions();
  }

  @override
  void dispose() {
    DatabaseHelper.changes.removeListener(_loadInstitutions);
    super.dispose();
  }

  Future<void> _loadInstitutions() async {
    final list = await DatabaseHelper.instance.getAllInstitutions();
    if (mounted) {
      setState(() {
        _institutions = list;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Banking Houses', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_business_rounded, color: Colors.lightBlueAccent),
            tooltip: 'Add Bank',
            onPressed: _showAddBankDialog,
          ),
        ],
      ),
      body: _isLoading
          ? const ValeyListSkeleton(rows: 4, rowHeight: 84)
          : _institutions.isEmpty
              ? _buildEmptyState()
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  itemCount: _institutions.length,
                  itemBuilder: (context, index) {
                    final inst = _institutions[index];
                    final primary = Color(inst.primaryColor);
                    return ValeyStaggeredReveal(
                      key: ValueKey('bank-${inst.id}'),
                      index: index,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              primary.withValues(alpha: 0.85),
                              primary.withValues(alpha: 0.5),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.white12),
                          boxShadow: [
                            BoxShadow(
                              color: primary.withValues(alpha: 0.25),
                              blurRadius: 12,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                          leading: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.account_balance, color: Colors.white, size: 24),
                          ),
                          title: Text(
                            inst.name,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          subtitle: Text(
                            'Region: ${inst.countryCode} • Tap to view all accounts & logins',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11),
                          ),
                          trailing: const Icon(Icons.chevron_right, color: Colors.white70),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => BankDetailScreen(
                                  institution: inst,
                                  onDataChanged: () {
                                    _loadInstitutions();
                                    widget.onDataChanged();
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.account_balance_outlined, color: Colors.white24, size: 64),
            const SizedBox(height: 16),
            const Text(
              'No Banking Houses Yet',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Add your banks (e.g. HDFC, Chase, ICICI) to organize all linked credit cards, debit cards, netbanking logins, and PINs in one place.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add Your First Bank'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.lightBlueAccent.shade700,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _showAddBankDialog,
            ),
          ],
        ),
      ),
    );
  }

  static String _countryCode(String region) => switch (region) {
        'india' => 'IN',
        'unitedKingdom' => 'GB',
        'europeanUnion' => 'EU',
        _ => 'US',
      };

  /// Two bank houses with one name can't be told apart in the card form.
  bool _nameTaken(String name) => _institutions.any((i) => i.name.trim().toLowerCase() == name.trim().toLowerCase());

  Future<void> _showAddBankDialog() async {
    final picked = await Navigator.push<Object>(
      context,
      MaterialPageRoute(
        builder: (_) => BankPickerScreen(
          alreadyAdded: {for (final i in _institutions) if (i.catalogId != null) i.catalogId!},
        ),
      ),
    );
    if (!mounted || picked == null) return;
    if (picked is CatalogBank) {
      if (_nameTaken(picked.name)) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${picked.name} is already added.')));
        return;
      }
      final region = await DatabaseHelper.instance.getSetting('primary_region') ?? 'india';
      await DatabaseHelper.instance.upsertInstitution(Institution(
        catalogId: picked.id,
        name: picked.name,
        countryCode: _countryCode(region),
        primaryColor: picked.color,
        accentColor: picked.colorValue.withValues(alpha: 0.6).toARGB32(),
      ));
      _loadInstitutions();
      widget.onDataChanged();
      return;
    }
    await _showCustomBankDialog();
  }

  Future<void> _showCustomBankDialog() async {
    final nameCtrl = TextEditingController();
    Color pickedColor = const Color(0xFF1E3A8A); // Navy
    String? nameError;

    final colorOptions = [
      const Color(0xFF1E3A8A), // Navy / HDFC
      const Color(0xFF831843), // Maroon / Axis
      const Color(0xFF0F766E), // Teal / SBI
      const Color(0xFF0A2540), // Dark Blue / Chase
      const Color(0xFF856514), // Amber / Amex
      const Color(0xFF1C1917), // Black / Metal
      const Color(0xFFB91C1C), // Crimson / Wells Fargo
    ];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          title: const Text('Add Banking House', style: TextStyle(color: Colors.white, fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtrl,
                style: const TextStyle(color: Colors.white),
                onChanged: (_) {
                  if (nameError != null) setDialogState(() => nameError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Bank Name',
                  hintText: 'e.g. HDFC Bank, Chase, Amex',
                  errorText: nameError,
                  labelStyle: const TextStyle(color: Colors.white60),
                  hintStyle: const TextStyle(color: Colors.white24),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Brand Color Tone', style: TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(
                children: colorOptions.indexed.map((entry) {
                  final (index, c) = entry;
                  final isSelected = pickedColor == c;
                  return Semantics(
                    button: true,
                    selected: isSelected,
                    label: const ['Navy', 'Maroon', 'Teal', 'Dark blue', 'Amber', 'Black', 'Crimson'][index],
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setDialogState(() => pickedColor = c),
                      // A 48 dp target around a smaller dot.
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(color: isSelected ? Colors.white : Colors.transparent, width: 2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty || _nameTaken(name)) {
                  setDialogState(() => nameError = name.isEmpty ? 'Enter the bank name' : 'You already have this bank');
                  return;
                }
                final inst = Institution(
                  name: name,
                  primaryColor: pickedColor.toARGB32(),
                  accentColor: pickedColor.withValues(alpha: 0.6).toARGB32(),
                );
                await DatabaseHelper.instance.upsertInstitution(inst);
                _loadInstitutions();
                widget.onDataChanged();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Create', style: TextStyle(color: Colors.lightBlueAccent)),
            ),
          ],
        ),
      ),
    );
  }
}
