import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../data/models/card_item.dart';
import '../../../data/models/institution.dart';
import '../../../data/database/database_helper.dart';
import '../../../core/theme/card_color_engine.dart';
import '../widgets/valey_card_mesh_view.dart';
import '../../banks/screens/bank_picker_screen.dart';
import '../../banks/widgets/helpline_dialog.dart';
import '../../../core/banks/bank_catalog.dart';
import '../../../core/banks/card_style_catalog.dart';
import '../../scanner/logic/card_number.dart';
import '../../scanner/logic/scan_session.dart';
import '../../scanner/screens/card_scanner_screen.dart';

class AddCardScreen extends StatefulWidget {
  final String? initialInstitutionId;
  final VoidCallback onSaved;

  /// A card to change. When set, the form starts filled in and saving replaces it.
  final CardItem? editing;

  /// The type a new card starts with.
  final CardType initialType;

  const AddCardScreen({
    super.key,
    this.initialInstitutionId,
    required this.onSaved,
    this.editing,
    this.initialType = CardType.credit,
  });

  @override
  State<AddCardScreen> createState() => _AddCardScreenState();
}

class _AddCardScreenState extends State<AddCardScreen> {
  final _formKey = GlobalKey<FormState>();

  final _labelController = TextEditingController();
  final _numberController = TextEditingController();
  final _holderController = TextEditingController();
  final _tagsController = TextEditingController();
  final _helplineController = TextEditingController();
  final _monthController = TextEditingController(text: '12');
  final _yearController = TextEditingController(text: '28');
  final _cvvController = TextEditingController();
  final _pinController = TextEditingController();

  late CardType _cardType = widget.initialType;

  /// Errors update as the user types once they have tried to save.
  bool _triedToSave = false;
  CardNetwork _network = CardNetwork.visa;

  /// Once the user picks a network by hand, stop guessing it from the number.
  bool _networkChosenByUser = false;

  /// A preset or custom colour picked by hand is kept when a bank is linked.
  bool _colorChosenByUser = false;
  bool _isLifetimeFree = false;
  String? _selectedInstitutionId;
  List<Institution> _institutions = [];

  /// A bank chosen from the catalog (or typed in) that isn't in the vault yet.
  /// It is created when the card is saved, so backing out leaves nothing behind.
  Institution? _pendingBank;

  /// Looks for the chosen bank's well-known cards (from the bundled catalog).
  List<CardStyle> _bankStyles = const [];
  String? _lastStyleName;

  String? get _chosenCatalogId {
    final pending = _pendingBank;
    if (pending != null) return pending.catalogId;
    for (final i in _institutions) {
      if (i.id == _selectedInstitutionId) return i.catalogId;
    }
    return null;
  }

  Future<void> _refreshStyles() async {
    final catalog = await CardStyleCatalog.load();
    if (!mounted) return;
    setState(() => _bankStyles = catalog.forBank(_chosenCatalogId));
  }

  /// Apply a well-known card's look, network and (if still the placeholder) name.
  void _applyStyle(CardStyle style) {
    setState(() {
      _primaryColor = style.primary;
      _accentColor = style.accent;
      // A bank's own card design belongs to that bank, so another bank re-tints.
      _colorChosenByUser = false;
      _network = style.network;
      _networkChosenByUser = true;
      final label = _labelController.text;
      if (label == _lastStyleName || label.isEmpty) {
        _labelController.text = style.name;
      }
      _lastStyleName = style.name;
    });
  }

  Future<void> _pickCustomColor() async {
    const swatches = <int>[
      0xFF0F172A, 0xFF111827, 0xFF1E293B, 0xFF334155, 0xFF475569, 0xFF6B7280,
      0xFF1E3A8A, 0xFF1D4ED8, 0xFF0369A1, 0xFF0E7490, 0xFF0F766E, 0xFF166534,
      0xFF064E3B, 0xFF4D7C0F, 0xFF854D0E, 0xFF9A3412, 0xFFC2410C, 0xFFB91C1C,
      0xFF7F1D1D, 0xFF9F1239, 0xFF831843, 0xFFBE185D, 0xFF6D28D9, 0xFF4C1D95,
    ];
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('Card colour', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in swatches)
              GestureDetector(
                onTap: () => Navigator.pop(ctx, c),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                    border: Border.all(color: _primaryColor.toARGB32() == c ? Colors.white : Colors.white24, width: 2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _setColor(picked);
      _colorChosenByUser = true;
    });
  }

  Widget _stylePill({required String label, required Color primary, required Color accent, required bool selected, required VoidCallback onTap}) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: primary,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? Colors.white : Colors.white24, width: selected ? 2 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
      ),
    );
  }

  Color _primaryColor = const Color(0xFF0F172A); // Slate 900
  Color _accentColor = const Color(0xFF38BDF8);  // Sky 400

  @override
  void initState() {
    super.initState();
    _selectedInstitutionId = widget.initialInstitutionId;
    final e = widget.editing;
    if (e != null) {
      _selectedInstitutionId = e.institutionId;
      _labelController.text = e.cardLabel;
      _cardType = e.cardType;
      _numberController.text = const CardNumberInputFormatter()
          .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: e.cardNumber))
          .text;
      _holderController.text = e.cardholderName;
      _monthController.text = e.expiryMonth.toString().padLeft(2, '0');
      _yearController.text = (e.expiryYear % 100).toString().padLeft(2, '0');
      _cvvController.text = e.cvv;
      _pinController.text = e.atmPin ?? '';
      _tagsController.text = e.tags;
      _helplineController.text = e.helpline ?? '';
      _network = e.network;
      _networkChosenByUser = true;
      _isLifetimeFree = e.isLifetimeFree;
      _primaryColor = Color(e.primaryColor);
      _accentColor = Color(e.accentColor);
    }
    _loadInstitutions();
    _numberController.addListener(_onNumberChanged);
    _holderController.addListener(() => setState(() {}));
    _labelController.addListener(() => setState(() {}));
    _monthController.addListener(() => setState(() {}));
    _yearController.addListener(() => setState(() {}));
    _cvvController.addListener(() => setState(() {}));
    _pinController.addListener(() => setState(() {}));
  }

  static String _countryCode(String region) => switch (region) {
        'india' => 'IN',
        'unitedKingdom' => 'GB',
        'europeanUnion' => 'EU',
        _ => 'US',
      };

  String get _bankLabel {
    final pending = _pendingBank;
    if (pending != null) return pending.name;
    for (final i in _institutions) {
      if (i.id == _selectedInstitutionId) return i.name;
    }
    return 'No bank (standalone)';
  }

  /// Use a bank's brand colour for the card, unless a colour was already chosen.
  void _tintFromBank(int primary) {
    if (!_colorChosenByUser) _setColor(primary);
  }

  void _setColor(int primary) {
    final c = Color(primary);
    _primaryColor = c;
    _accentColor = Color.lerp(c, Colors.white, 0.35) ?? c;
  }

  Future<void> _chooseBank() async {
    const noBank = '__none__';
    const fromList = '__list__';
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF131D31),
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text('Which bank is this card from?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              ListTile(
                leading: const Icon(Icons.account_balance_outlined, color: Colors.lightBlueAccent),
                title: const Text('Choose from the bank list'),
                subtitle: const Text('HDFC, SBI, ICICI, Axis and more'),
                onTap: () => Navigator.pop(ctx, fromList),
              ),
              for (final i in _institutions)
                ListTile(
                  leading: CircleAvatar(backgroundColor: Color(i.primaryColor), radius: 16, child: const Icon(Icons.check, size: 0)),
                  title: Text(i.name),
                  trailing: i.id == _selectedInstitutionId && _pendingBank == null
                      ? const Icon(Icons.check_rounded, color: Colors.lightBlueAccent)
                      : null,
                  onTap: () => Navigator.pop(ctx, i.id),
                ),
              ListTile(
                leading: const Icon(Icons.credit_card_off_outlined, color: Colors.white54),
                title: const Text('No bank (standalone)'),
                onTap: () => Navigator.pop(ctx, noBank),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == noBank) {
      setState(() {
        _selectedInstitutionId = null;
        _pendingBank = null;
      });
      await _refreshStyles();
    } else if (choice == fromList) {
      await _pickFromCatalog();
    } else {
      final inst = _institutions.firstWhere((i) => i.id == choice);
      setState(() {
        _selectedInstitutionId = inst.id;
        _pendingBank = null;
        _tintFromBank(inst.primaryColor);
      });
      await _refreshStyles();
    }
  }

  Future<void> _pickFromCatalog() async {
    final picked = await Navigator.push<Object>(
      context,
      MaterialPageRoute(builder: (_) => const BankPickerScreen()),
    );
    if (picked == null || !mounted) return;
    if (picked is CatalogBank) {
      // Already in the vault? Use that one instead of adding a duplicate.
      for (final i in _institutions) {
        if (i.catalogId == picked.id) {
          setState(() {
            _selectedInstitutionId = i.id;
            _pendingBank = null;
            _tintFromBank(i.primaryColor);
          });
          await _refreshStyles();
          return;
        }
      }
      final region = await DatabaseHelper.instance.getSetting('primary_region') ?? 'india';
      setState(() {
        _selectedInstitutionId = null;
        _pendingBank = Institution(
          catalogId: picked.id,
          name: picked.name,
          countryCode: _countryCode(region),
          primaryColor: picked.color,
          accentColor: picked.colorValue.withValues(alpha: 0.6).toARGB32(),
        );
        _tintFromBank(picked.color);
      });
      await _refreshStyles();
    } else {
      final name = await _askBankName();
      if (name == null || !mounted) return;
      final region = await DatabaseHelper.instance.getSetting('primary_region') ?? 'india';
      setState(() {
        _selectedInstitutionId = null;
        _pendingBank = Institution(name: name, countryCode: _countryCode(region));
      });
      await _refreshStyles();
    }
  }

  Future<String?> _askBankName() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('Bank name', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: TextField(controller: ctrl, autofocus: true, textCapitalization: TextCapitalization.words),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Use')),
        ],
      ),
    );
    return (name == null || name.isEmpty) ? null : name;
  }

  Future<void> _loadInstitutions() async {
    final list = await DatabaseHelper.instance.getAllInstitutions();
    if (mounted) setState(() => _institutions = list);
    await _refreshStyles();
  }

  /// Guesses the network from the first digits, until the user picks one.
  void _onNumberChanged() {
    final detected = CardNumber.detectNetwork(_numberController.text);
    setState(() {
      if (!_networkChosenByUser && detected != CardNetwork.other) _network = detected;
    });
  }

  bool get _numberLooksWrong {
    final digits = CardNumber.digitsOnly(_numberController.text);
    return digits.length >= 13 && !CardNumber.isLuhnValid(digits);
  }

  Future<void> _launchScanner() async {
    final result = await Navigator.push<ScanResult>(
      context,
      MaterialPageRoute(builder: (_) => const CardScannerScreen()),
    );
    if (result == null || !mounted) return;

    setState(() {
      _networkChosenByUser = false;
      _numberController.text = CardNumber.format(result.number, network: result.network);
      if (result.name != null) _holderController.text = result.name!;
      if (result.expiryMonth != null) _monthController.text = result.expiryMonth.toString().padLeft(2, '0');
      if (result.expiryYear != null) _yearController.text = (result.expiryYear! % 100).toString().padLeft(2, '0');
      _network = result.network;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Scanned. Check the details against your card, then type the CVV from the back.')),
    );
  }

  CardItem get _previewCard {
    final m = int.tryParse(_monthController.text) ?? 12;
    final y = int.tryParse(_yearController.text) ?? 28;
    return CardItem(
      institutionId: _selectedInstitutionId,
      cardLabel: _labelController.text.isEmpty ? 'PREVIEW CARD' : _labelController.text,
      cardType: _cardType,
      network: _network,
      cardNumber: _numberController.text.isEmpty ? '•••• •••• •••• ••••' : _numberController.text,
      cardholderName: _holderController.text,
      expiryMonth: m,
      expiryYear: y,
      cvv: _cvvController.text.isEmpty ? '•••' : _cvvController.text,
      atmPin: _pinController.text,
      isLifetimeFree: _isLifetimeFree,
      tags: _tagsController.text.trim(),
      helpline: _helplineController.text.trim().isEmpty ? null : _helplineController.text.trim(),
      primaryColor: _primaryColor.toARGB32(),
      accentColor: _accentColor.toARGB32(),
    );
  }

  void _applyBrandPreset(String name, List<Color> colors) {
    setState(() {
      _primaryColor = colors[0];
      _accentColor = colors[1];
      _colorChosenByUser = true;
      if (_labelController.text.isEmpty) {
        _labelController.text = name;
      }
    });
  }

  /// Used when the nickname is left empty, e.g. "HDFC Bank Visa".
  String get _defaultLabel {
    final network = switch (_network) {
      CardNetwork.visa => 'Visa',
      CardNetwork.mastercard => 'Mastercard',
      CardNetwork.amex => 'Amex',
      CardNetwork.rupay => 'RuPay',
      CardNetwork.discover => 'Discover',
      CardNetwork.diners => 'Diners',
      CardNetwork.other => 'Card',
    };
    final hasBank = _pendingBank != null || _institutions.any((i) => i.id == _selectedInstitutionId);
    return hasBank ? '$_bankLabel $network' : '$network ${_typeName(_cardType).toLowerCase()} card';
  }

  static String _typeName(CardType type) => '${type.name[0].toUpperCase()}${type.name.substring(1)}';

  Future<void> _saveCard({bool addAnother = false}) async {
    if (!_formKey.currentState!.validate()) {
      setState(() => _triedToSave = true);
      return;
    }

    // Almost every real card passes the check digit; a number that doesn't is
    // usually a typo. Some prepaid and store cards are the exception, so ask.
    if (_numberLooksWrong) {
      final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Check the card number'),
          content: const Text(
            'This number doesn\'t pass the card check digit, which usually means a digit is wrong. '
            'Some prepaid and store cards are the exception.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Fix it')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save anyway')),
          ],
        ),
      );
      if (save != true) return;
    }

    final m = int.parse(_monthController.text.trim());
    final y = int.parse(_yearController.text.trim());

    final newCard = CardItem(
      id: widget.editing?.id,
      createdAt: widget.editing?.createdAt,
      isPinned: widget.editing?.isPinned ?? false,
      tags: _tagsController.text.trim(),
      helpline: _helplineController.text.trim().isEmpty ? null : _helplineController.text.trim(),
      institutionId: _selectedInstitutionId,
      cardLabel: _labelController.text.trim().isEmpty ? _defaultLabel : _labelController.text.trim(),
      cardType: _cardType,
      network: _network,
      cardNumber: _numberController.text.replaceAll(' ', '').trim(),
      cardholderName: _holderController.text.trim(),
      expiryMonth: m,
      expiryYear: y,
      cvv: _cvvController.text.trim(),
      atmPin: _pinController.text.trim().isEmpty ? null : _pinController.text.trim(),
      isLifetimeFree: _isLifetimeFree,
      primaryColor: _primaryColor.toARGB32(),
      accentColor: _accentColor.toARGB32(),
      glowColor: _accentColor.withValues(alpha: 0.25).toARGB32(),
    );

    final pending = _pendingBank;
    if (pending != null) {
      await DatabaseHelper.instance.upsertInstitution(pending);
    }
    await DatabaseHelper.instance.upsertCard(pending == null ? newCard : newCard.withInstitution(pending.id));
    widget.onSaved();
    if (!mounted) return;
    if (!addAnother) {
      Navigator.pop(context);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Card saved. Add the next one.')));
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => AddCardScreen(onSaved: widget.onSaved, initialType: _cardType)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(widget.editing != null ? 'Edit Card' : 'Add Card to Vault', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        actions: [
          TextButton(
            onPressed: () => _saveCard(),
            child: const Text('Save', style: TextStyle(color: Colors.lightBlueAccent, fontWeight: FontWeight.bold, fontSize: 16)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 40),
        child: Form(
          key: _formKey,
          autovalidateMode: _triedToSave ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Dual-Scan Camera Trigger Button
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.qr_code_scanner_rounded, color: Colors.lightBlueAccent, size: 20),
                    label: const Text(
                      'Scan card with camera',
                      style: TextStyle(color: Colors.lightBlueAccent, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.lightBlueAccent, width: 1.2),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      backgroundColor: Colors.lightBlueAccent.withValues(alpha: 0.08),
                    ),
                    onPressed: _launchScanner,
                  ),
                ),
              ),

              const SizedBox(height: 8),

              // Real-time Interactive 3D Mesh Card Preview
              ValeyCardMeshView(
                card: _previewCard,
                showFullNumber: true,
                flippable: true,
                isCvvRevealed: true,
                isPinRevealed: true,
              ),

              const SizedBox(height: 12),

              // Bank and card style
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final type in CardType.values)
                          ChoiceChip(
                            label: Text(_typeName(type)),
                            selected: _cardType == type,
                            onSelected: (_) => setState(() => _cardType = type),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: _chooseBank,
                      borderRadius: BorderRadius.circular(14),
                      child: InputDecorator(
                        decoration: _inputDecoration('Bank (optional)'),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _bankLabel,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 14),
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down, color: Colors.white54),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _bankStyles.isEmpty ? 'Card style' : 'Your card (tap the one you have)',
                      style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final st in _bankStyles)
                            _stylePill(
                              label: st.name,
                              primary: st.primary,
                              accent: st.accent,
                              selected: _primaryColor == st.primary && _accentColor == st.accent,
                              onTap: () => _applyStyle(st),
                            ),
                          for (final entry in CardColorEngine.cardBrandPresets.entries)
                            _stylePill(
                              label: entry.key,
                              primary: entry.value[0],
                              accent: entry.value[1],
                              selected: _bankStyles.isEmpty && _primaryColor == entry.value[0],
                              onTap: () => _applyBrandPreset(entry.key, entry.value),
                            ),
                          GestureDetector(
                            onTap: _pickCustomColor,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48),
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white38),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.palette_outlined, size: 14, color: Colors.white70),
                                  SizedBox(width: 6),
                                  Text('Custom colour', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Form Fields
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D31),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  children: [
                    // Card Label & Network
                    Column(
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: _buildTextField(
                            controller: _labelController,
                            label: 'Card nickname (optional)',
                            hint: 'e.g. Regalia Gold',
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: DropdownButtonFormField<CardNetwork>(
                            initialValue: _network,
                            isExpanded: true,
                            dropdownColor: const Color(0xFF1E293B),
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                            decoration: _inputDecoration('Network'),
                            items: CardNetwork.values.map((net) {
                              return DropdownMenuItem(value: net, child: Text(net.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis));
                            }).toList(),
                            onChanged: (v) => setState(() {
                              _network = v!;
                              _networkChosenByUser = true;
                            }),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Card Number
                    _buildTextField(
                      controller: _numberController,
                      label: 'Card Number *',
                      hint: '4111 2222 3333 4444',
                      keyboardType: TextInputType.number,
                      inputFormatters: const [CardNumberInputFormatter()],
                      validator: (v) {
                        final digits = CardNumber.digitsOnly(v ?? '');
                        return digits.length < 13 || digits.length > 19 ? 'Enter the full card number' : null;
                      },
                    ),
                    if (_numberLooksWrong)
                      const Padding(
                        padding: EdgeInsets.only(top: 6, left: 4),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'This number doesn\'t pass the card check digit. Check each digit.',
                            style: TextStyle(color: Colors.amberAccent, fontSize: 12),
                          ),
                        ),
                      ),

                    const SizedBox(height: 16),

                    // Cardholder Name
                    _buildTextField(
                      controller: _holderController,
                      label: 'Cardholder Name',
                      hint: 'JOHN DOE',
                    ),

                    const SizedBox(height: 16),

                    _buildTextField(
                      controller: _tagsController,
                      label: 'Tags (optional)',
                      hint: 'travel, lounge, work',
                    ),

                    const SizedBox(height: 16),

                    _buildTextField(
                      controller: _helplineController,
                      label: 'Card-block helpline (optional)',
                      hint: 'Used by Lost wallet; or save it on the bank',
                      keyboardType: TextInputType.phone,
                      validator: (v) => helplineProblem(v ?? ''),
                    ),

                    const SizedBox(height: 16),

                    // Expiry & CVV & PIN Row
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildTextField(
                            controller: _monthController,
                            label: 'Month *',
                            hint: 'MM',
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              final n = int.tryParse(v ?? '');
                              if (n == null || n < 1 || n > 12) return '1-12';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildTextField(
                            controller: _yearController,
                            label: 'Year *',
                            hint: 'YY',
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                            validator: (v) => (v == null || v.trim().length != 2) ? '2 digits' : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildTextField(
                            controller: _cvvController,
                            label: 'CVV *',
                            hint: '123',
                            keyboardType: TextInputType.number,
                            obscureText: true,
                            validator: (v) => RegExp(r'^\d{3,4}$').hasMatch((v ?? '').trim()) ? null : '3 or 4 digits',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildTextField(
                            controller: _pinController,
                            label: 'ATM PIN',
                            hint: 'PIN',
                            keyboardType: TextInputType.number,
                            obscureText: true,
                          ),
                        ),
                      ],
                    ),

                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text('* Required', style: TextStyle(color: Colors.white38, fontSize: 11)),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Lifetime Free Toggle
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Lifetime Free (LTF) Card',
                        style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Displays the 💎 LTF badge and links fee waiver proofs',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
                      ),
                      value: _isLifetimeFree,
                      activeThumbColor: Colors.amber,
                      onChanged: (val) => setState(() => _isLifetimeFree = val),
                    ),

                    if (widget.editing == null)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.library_add_outlined),
                          label: const Text('Save and add another'),
                          onPressed: () => _saveCard(addAnother: true),
                        ),
                      ),

                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    String? hint,
    TextInputType keyboardType = TextInputType.text,
    bool obscureText = false,
    String? Function(String?)? validator,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      inputFormatters: inputFormatters,
      validator: validator,
      style: const TextStyle(color: Colors.white, fontSize: 14),
      decoration: _inputDecoration(label, hint: hint),
    );
  }

  InputDecoration _inputDecoration(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      errorMaxLines: 2,
      hintText: hint,
      labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
      hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.05),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.lightBlueAccent, width: 1.2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }
}
