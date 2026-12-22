import 'package:flutter/material.dart';
import '../../../data/models/institution.dart';
import '../../../data/models/bank_account.dart';
import '../../../data/models/netbanking_credential.dart';
import '../../../data/models/card_item.dart';
import '../../../data/database/database_helper.dart';
import '../../../core/security/clipboard_butler.dart';
import '../../cards/widgets/valey_card_mesh_view.dart';
import '../../cards/widgets/card_detail_drawer.dart';
import '../widgets/helpline_dialog.dart';
import '../../../core/security/biometric_gateway.dart';
import '../../../data/models/region_config.dart';

class BankDetailScreen extends StatefulWidget {
  final Institution institution;
  final VoidCallback onDataChanged;

  const BankDetailScreen({
    super.key,
    required this.institution,
    required this.onDataChanged,
  });

  @override
  State<BankDetailScreen> createState() => _BankDetailScreenState();
}

class _BankDetailScreenState extends State<BankDetailScreen> {
  List<BankAccount> _accounts = [];
  List<NetbankingCredential> _credentials = [];
  List<CardItem> _cards = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadBankData();
  }

  late Institution _institution = widget.institution;

  Future<void> _editHelpline() async {
    final saved = await showHelplineDialog(context, initial: _institution.supportPhone ?? '');
    if (saved == null) return;
    final updated = Institution.fromMap({
      ..._institution.toMap(),
      'support_phone': saved.isEmpty ? null : saved,
    });
    await DatabaseHelper.instance.upsertInstitution(updated);
    if (mounted) setState(() => _institution = updated);
  }

  Future<void> _loadBankData() async {
    setState(() => _isLoading = true);
    final accs = await DatabaseHelper.instance.getAccountsForInstitution(widget.institution.id);
    final creds = await DatabaseHelper.instance.getCredentialsForInstitution(widget.institution.id);
    final cards = await DatabaseHelper.instance.getCardsForInstitution(widget.institution.id);

    if (mounted) {
      setState(() {
        _accounts = accs;
        _credentials = creds;
        _cards = cards;
        _isLoading = false;
      });
    }
  }

  /// Passwords and PINs need the same check as a card's CVV.
  Future<void> _copySecret(String label, String text) async {
    final outcome = await BiometricGateway().authenticate(reason: 'Authenticate to copy the $label');
    if (!mounted) return;
    if (!outcome.ok) {
      final message = outcome.message;
      if (message != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    _copy(label, text);
  }

  CountryRegion get _region => switch (widget.institution.countryCode) {
        'IN' => CountryRegion.india,
        'US' => CountryRegion.unitedStates,
        'GB' => CountryRegion.unitedKingdom,
        'EU' => CountryRegion.europeanUnion,
        _ => CountryRegion.global,
      };

  void _copy(String label, String text) {
    ClipboardButler.instance.copySensitive(
      text: text,
      timeoutSeconds: 30,
      onCleared: () {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$label cleared from clipboard')),
          );
        }
      },
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied (auto-wipes in 30s)'),
        backgroundColor: Colors.indigo.shade800,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

  /// Asks before removing a saved login or account; there is no undo.
  Future<bool> _confirmDelete(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(body, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _deleteBank() async {
    final name = widget.institution.name;
    final ok = await _confirmDelete(
      'Delete bank?',
      '"$name" and its saved logins (${_credentials.length}) and accounts (${_accounts.length}) will be removed permanently. '
          'Cards and documents stay in your vault, no longer linked to a bank.',
    );
    if (!ok || !mounted) return;
    final navigator = Navigator.of(context);
    await DatabaseHelper.instance.deleteInstitution(widget.institution.id);
    widget.onDataChanged();
    navigator.pop();
  }

  Widget _copyButton(String tooltip, VoidCallback onPressed) => IconButton(
        tooltip: tooltip,
        icon: const Icon(Icons.copy, size: 16, color: Colors.lightBlueAccent),
        onPressed: onPressed,
      );

  @override
  Widget build(BuildContext context) {
    final primary = Color(widget.institution.primaryColor);

    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: primary.withValues(alpha: 0.25),
        elevation: 0,
        title: Text(
          widget.institution.name,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            tooltip: 'Delete bank',
            onPressed: _isLoading ? null : _deleteBank,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Bank Header Overview
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [primary, primary.withValues(alpha: 0.6)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.account_balance, color: Colors.white, size: 36),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.institution.name,
                                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              InkWell(
                                onTap: _editHelpline,
                                child: Container(
                                  constraints: const BoxConstraints(minHeight: 48),
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                  (_institution.supportPhone?.isNotEmpty ?? false)
                                      ? 'Card-block helpline: ${_institution.supportPhone}  (edit)'
                                      : '+ Add card-block helpline',
                                  style: const TextStyle(color: Colors.white, fontSize: 12, decoration: TextDecoration.underline),
                                ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${_count(_accounts.length, 'Account')} • ${_count(_cards.length, 'Card')} • ${_count(_credentials.length, 'Login')}',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Section 1: Netbanking Logins
                  _buildSectionHeader('🔑 Netbanking Logins (${_credentials.length})', () => _showAddCredentialDialog(), 'Add netbanking login'),
                  if (_credentials.isEmpty)
                    _buildEmptyNotice('No netbanking credentials added yet for this bank.')
                  else
                    ..._credentials.map((cred) => _buildCredentialCard(cred)),

                  const SizedBox(height: 24),

                  // Section 2: Bank Accounts
                  _buildSectionHeader('🏛️ Bank Accounts (${_accounts.length})', () => _showAddAccountDialog(), 'Add bank account'),
                  if (_accounts.isEmpty)
                    _buildEmptyNotice('No bank accounts linked to this institution.')
                  else
                    ..._accounts.map((acc) => _buildAccountCard(acc)),

                  const SizedBox(height: 24),

                  // Section 3: Associated Cards
                  _buildSectionHeader('💳 Cards Issued by this Bank (${_cards.length})', null),
                  if (_cards.isEmpty)
                    _buildEmptyNotice('No cards linked to this bank yet.')
                  else
                    ..._cards.map(
                      (c) => ValeyCardMeshView(
 bankName: widget.institution.name,
 showLtfBadge: false,
                        card: c,
                        onTap: () {
                          showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (ctx) => CardDetailDrawer(
                              card: c,
                              onCardChanged: () {
                                _loadBankData();
                                widget.onDataChanged();
                              },
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildSectionHeader(String title, VoidCallback? onAdd, [String? addTooltip]) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
        ),
        if (onAdd != null)
          IconButton(
            tooltip: addTooltip,
            icon: const Icon(Icons.add_circle_outline, color: Colors.lightBlueAccent, size: 20),
            onPressed: onAdd,
          ),
      ],
    );
  }

  Widget _buildEmptyNotice(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12)),
    );
  }

  Widget _buildCredentialCard(NetbankingCredential cred) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF131D31),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(cred.portalName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
              ),
              IconButton(
                tooltip: 'Delete ${cred.portalName} login',
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                onPressed: () async {
                  if (!await _confirmDelete('Delete login?', 'The saved username and password for "${cred.portalName}" will be removed permanently.')) return;
                  await DatabaseHelper.instance.deleteNetbankingCredential(cred.id);
                  _loadBankData();
                  widget.onDataChanged();
                },
              ),
            ],
          ),
          Row(
            children: [
              Flexible(child: Text('User: ${cred.username}', style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12))),
              _copyButton('Copy Username', () => _copy('Username', cred.username)),
            ],
          ),
          Row(
            children: [
              Flexible(child: Text('Password: ••••••••', style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12))),
              _copyButton('Copy Password', () => _copySecret('Password', cred.password)),
            ],
          ),
          if (cred.transactionPin != null && cred.transactionPin!.isNotEmpty) ...[
            Row(
              children: [
                Flexible(child: Text('T-PIN: ••••', style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12))),
                _copyButton('Copy T-PIN', () => _copySecret('T-PIN', cred.transactionPin!)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAccountCard(BankAccount acc) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF131D31),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(acc.accountLabel, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 4),
              Text(
                'A/C: ${acc.maskedAccountNumber}  (${acc.accountType})',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12),
              ),
              if (acc.routingCode != null && acc.routingCode!.isNotEmpty)
                Text(
                  '${_region.routingCodeLabel}: ${acc.routingCode}',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
                ),
              if (acc.secondaryIdentifier != null && acc.secondaryIdentifier!.isNotEmpty)
                Text(
                  '${_region.secondaryIdentifierLabel}: ${acc.secondaryIdentifier}',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
                ),
            ],
          ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Copy account number',
                icon: const Icon(Icons.copy, color: Colors.lightBlueAccent, size: 18),
                onPressed: () => _copy('Account Number', acc.accountNumber),
              ),
              IconButton(
                tooltip: 'Delete ${acc.accountLabel} account',
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                onPressed: () async {
                  if (!await _confirmDelete('Delete account?', '"${acc.accountLabel}" and its account number will be removed permanently.')) return;
                  await DatabaseHelper.instance.deleteBankAccount(acc.id);
                  _loadBankData();
                  widget.onDataChanged();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showAddCredentialDialog() async {
    final portalCtrl = TextEditingController(text: 'Personal Netbanking');
    final userCtrl = TextEditingController();
    final pwdCtrl = TextEditingController();
    final tpinCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('Add Netbanking Login', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(controller: portalCtrl, decoration: const InputDecoration(labelText: 'Portal Name', labelStyle: TextStyle(color: Colors.white60))),
                TextFormField(
                  controller: userCtrl,
                  decoration: const InputDecoration(labelText: 'Username / Customer ID', labelStyle: TextStyle(color: Colors.white60)),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Enter the username' : null,
                ),
                TextFormField(
                  controller: pwdCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Netbanking Password', labelStyle: TextStyle(color: Colors.white60)),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Enter the password' : null,
                ),
                TextFormField(controller: tpinCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'T-PIN (optional)', labelStyle: TextStyle(color: Colors.white60))),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              if (formKey.currentState!.validate()) {
                final cred = NetbankingCredential(
                  institutionId: widget.institution.id,
                  portalName: portalCtrl.text.trim(),
                  username: userCtrl.text.trim(),
                  password: pwdCtrl.text.trim(),
                  transactionPin: tpinCtrl.text.trim().isEmpty ? null : tpinCtrl.text.trim(),
                );
                await DatabaseHelper.instance.upsertNetbankingCredential(cred);
                _loadBankData();
                widget.onDataChanged();
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
            child: const Text('Save', style: TextStyle(color: Colors.lightBlueAccent)),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddAccountDialog() async {
    final labelCtrl = TextEditingController(text: 'Primary Savings');
    final accNumCtrl = TextEditingController();
    final routingCtrl = TextEditingController();
    final secondaryCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('Add Bank Account', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(controller: labelCtrl, decoration: const InputDecoration(labelText: 'Account Label', labelStyle: TextStyle(color: Colors.white60))),
                TextFormField(
                  controller: accNumCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Account Number', labelStyle: TextStyle(color: Colors.white60)),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Enter the account number' : null,
                ),
                TextFormField(
                  controller: routingCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(labelText: _region.routingCodeLabel, labelStyle: const TextStyle(color: Colors.white60)),
                  validator: (v) {
                    final code = (v ?? '').trim().toUpperCase();
                    if (_region != CountryRegion.india || code.isEmpty) return null;
                    return RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(code) ? null : 'An IFSC looks like HDFC0001234';
                  },
                ),
                TextFormField(
                  controller: secondaryCtrl,
                  decoration: InputDecoration(labelText: '${_region.secondaryIdentifierLabel} (optional)', labelStyle: const TextStyle(color: Colors.white60)),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              if (formKey.currentState!.validate()) {
                final acc = BankAccount(
                  institutionId: widget.institution.id,
                  accountLabel: labelCtrl.text.trim(),
                  accountNumber: accNumCtrl.text.trim(),
                  routingCode: routingCtrl.text.trim().isEmpty ? null : routingCtrl.text.trim().toUpperCase(),
                  secondaryIdentifier: secondaryCtrl.text.trim().isEmpty ? null : secondaryCtrl.text.trim(),
                );
                await DatabaseHelper.instance.upsertBankAccount(acc);
                _loadBankData();
                widget.onDataChanged();
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
            child: const Text('Save', style: TextStyle(color: Colors.lightBlueAccent)),
          ),
        ],
      ),
    );
  }
}
