import 'package:flutter/material.dart';
import '../../../core/banks/bank_catalog.dart';
import '../../../data/database/database_helper.dart';
import '../../../data/models/region_config.dart';

/// Pick a bank from the bundled, offline catalog. Pops with a [CatalogBank],
/// or with [BankPickerScreen.customChoice] for "a bank that isn't listed".
class BankPickerScreen extends StatefulWidget {
  static const customChoice = 'custom';

  /// Catalog ids already in the vault, shown as added.
  final Set<String> alreadyAdded;

  const BankPickerScreen({super.key, this.alreadyAdded = const {}});

  @override
  State<BankPickerScreen> createState() => _BankPickerScreenState();
}

class _BankPickerScreenState extends State<BankPickerScreen> {
  BankCatalog? _catalog;
  String _region = CountryRegion.india.name;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final saved = await DatabaseHelper.instance.getSetting('primary_region');
    final catalog = await BankCatalog.load();
    if (!mounted) return;
    setState(() {
      _catalog = catalog;
      if (saved != null && CountryRegion.values.any((r) => r.name == saved)) _region = saved;
    });
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final banks = catalog?.forRegion(_region, query: _query) ?? const <CatalogBank>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Add a bank')),
      body: catalog == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: TextField(
                    autofocus: false,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Search banks',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: const Color(0xFF131D31),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      for (final b in banks)
                        ListTile(
                          leading: ExcludeSemantics(
                            child: CircleAvatar(
                            backgroundColor: b.colorValue,
                            child: Text(
                              b.initials,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                          ),
                          title: Text(b.name),
                          subtitle: widget.alreadyAdded.contains(b.id) ? const Text('Already added') : null,
                          enabled: !widget.alreadyAdded.contains(b.id),
                          onTap: () => Navigator.pop(context, b),
                        ),
                      ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFF1E293B),
                          child: Icon(Icons.edit_rounded, color: Colors.lightBlueAccent, size: 18),
                        ),
                        title: const Text("Add a bank that isn't listed"),
                        onTap: () => Navigator.pop(context, BankPickerScreen.customChoice),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
