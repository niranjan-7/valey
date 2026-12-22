import 'package:flutter/material.dart';
import '../../../core/motion/valey_haptics.dart';
import '../../../core/platform/dialer.dart';
import '../../../data/database/database_helper.dart';
import '../../../data/models/card_item.dart';
import '../../../data/models/institution.dart';
import '../../banks/widgets/helpline_dialog.dart';

/// Lost your wallet? Every card in one list with a button that opens the
/// phone's dialer on that bank's card-block helpline. Valey ships no helpline
/// numbers (they change); you save the ones you trust, once, on the bank or
/// the card. Dialling needs no permission: you press call yourself.
class LostWalletScreen extends StatefulWidget {
  const LostWalletScreen({super.key});

  @override
  State<LostWalletScreen> createState() => _LostWalletScreenState();
}

class _LostWalletScreenState extends State<LostWalletScreen> {
  List<CardItem> _cards = [];
  Map<String, Institution> _banks = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cards = await DatabaseHelper.instance.getAllCards();
    final banks = await DatabaseHelper.instance.getAllInstitutions();
    if (!mounted) return;
    setState(() {
      _cards = cards;
      _banks = {for (final b in banks) b.id: b};
      _loading = false;
    });
  }

  String? _numberFor(CardItem c) {
    final own = c.helpline?.trim();
    if (own != null && own.isNotEmpty) return own;
    final bank = _banks[c.institutionId];
    final fromBank = bank?.supportPhone?.trim();
    return (fromBank != null && fromBank.isNotEmpty) ? fromBank : null;
  }

  Future<void> _call(String number) async {
    ValeyHaptics.medium();
    final ok = await Dialer.dial(number);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't open the dialer on this phone.")),
      );
    }
  }

  Future<void> _editHelpline(CardItem card) async {
    final saved = await showHelplineDialog(context, initial: card.helpline ?? '');
    if (saved == null) return;
    await DatabaseHelper.instance.upsertCard(card.withHelpline(saved.isEmpty ? null : saved));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Lost wallet')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _cards.isEmpty
              ? const Center(child: Text('No cards in the vault yet.', style: TextStyle(color: Colors.white54)))
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Text(
                        "Tap the phone to open your dialer on the bank's card-block line, then press call. "
                        'Your bank app can usually block a card instantly too. Hold a card to change its number.',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                    for (final c in _cards) _tile(c),
                  ],
                ),
    );
  }

  Widget _tile(CardItem c) {
    final number = _numberFor(c);
    final bank = _banks[c.institutionId]?.name;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: Color(c.primaryColor),
        child: const Icon(Icons.credit_card_rounded, color: Colors.white, size: 18),
      ),
      title: Text(c.cardLabel),
      subtitle: Text([
        ?bank,
        '•••• ${c.lastFourDigits}',
        number ?? 'No helpline saved',
      ].join(' · ')),
      trailing: number != null
          ? IconButton(
              icon: const Icon(Icons.call_rounded, color: Colors.greenAccent),
              tooltip: 'Call ${c.cardLabel} helpline',
              onPressed: () => _call(number),
            )
          : IconButton(
              icon: const Icon(Icons.add_call, color: Colors.lightBlueAccent),
              tooltip: 'Add helpline for ${c.cardLabel}',
              onPressed: () => _editHelpline(c),
            ),
      onLongPress: () => _editHelpline(c),
    );
  }
}
