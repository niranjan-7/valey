import 'dart:ui' show ImageFilter;
import 'package:valey/core/motion/valey_haptics.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'lost_wallet_screen.dart';
import 'package:valey/core/motion/valey_skeleton.dart';
import 'package:valey/core/theme/valey_logo.dart';
import 'package:valey/core/theme/valey_theme.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/motion/valey_motion_widgets.dart';
import '../../../data/models/card_item.dart';
import '../../../data/database/database_helper.dart';
import '../widgets/valey_card_mesh_view.dart';
import '../widgets/valey_card_stack.dart';
import '../widgets/card_detail_drawer.dart';
import '../widgets/swipe_action_row.dart';
import '../card_quick_actions.dart';
import '../../../data/models/institution.dart';
import 'add_card_screen.dart';
import 'expiry_radar_screen.dart';
import '../../banks/screens/banking_houses_screen.dart';
import '../../documents/screens/document_locker_screen.dart';
import '../../settings/screens/security_settings_screen.dart';

class VaultHomeScreen extends StatefulWidget {
  final VoidCallback onLock;

  const VaultHomeScreen({super.key, required this.onLock});

  @override
  State<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends State<VaultHomeScreen> {
  static const _layoutPrefKey = 'card_layout_mode';

  int _currentTabIndex = 0;
  List<CardItem> _cards = [];
  Map<String, String> _bankNames = {};
  Map<String, Institution> _banks = {};
  String? _openSwipeId;
  bool _isLoading = true;
  String _cardFilter = 'ALL';
  bool _isStackLayout = true;
  bool _searching = false;
  String _query = '';
  String _sort = 'newest';

  @override
  void initState() {
    super.initState();
    DatabaseHelper.changes.addListener(_loadCards);
    _loadLayoutPrefAndCards();
  }

  @override
  void dispose() {
    DatabaseHelper.changes.removeListener(_loadCards);
    super.dispose();
  }

  Future<void> _loadLayoutPrefAndCards() async {
    final savedLayout = await DatabaseHelper.instance.getSetting(_layoutPrefKey);
    if (mounted && savedLayout != null) {
      setState(() => _isStackLayout = savedLayout != 'list');
    }
    await _loadCards();
  }

  Future<void> _toggleLayoutMode() async {
    ValeyHaptics.select();
    final next = !_isStackLayout;
    setState(() => _isStackLayout = next);
    await DatabaseHelper.instance.setSetting(
      _layoutPrefKey,
      next ? 'stack' : 'list',
    );
  }

  void _openCardDetail(CardItem card) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 340),
        reverseDuration: Duration(milliseconds: 240),
      ),
      builder: (ctx) => CardDetailDrawer(
        card: card,
        onCardChanged: _loadCards,
      ),
    );
  }

  Future<void> _loadCards() async {
    final all = await DatabaseHelper.instance.getAllCards();
    final banks = await DatabaseHelper.instance.getAllInstitutions();
    _bankNames = {for (final b in banks) b.id: b.name};
    _banks = {for (final b in banks) b.id: b};
    // Cards can only be read while unlocked, so this is where the private
    // expiry reminders are kept in step with the vault.
    unawaited(NotificationService.instance.syncExpiryReminders(all));
    if (mounted) {
      setState(() {
        _cards = all;
        _isLoading = false;
        if (_cardFilter.startsWith('TYPE:') && !all.any((c) => c.cardType.name == _cardFilter.substring(5))) {
          _cardFilter = 'ALL';
        }
        if (_cardFilter.startsWith('BANK:') && !all.any((c) => c.institutionId == _cardFilter.substring(5))) {
          _cardFilter = 'ALL';
        }
        if (_cardFilter.startsWith('TAG:') && !all.any((c) => c.tagList.contains(_cardFilter.substring(4)))) {
          _cardFilter = 'ALL';
        }
      });
    }
  }

  /// Banks that have at least one card, by name, for the filter row.
  List<MapEntry<String, String>> get _banksWithCards {
    final ids = {for (final c in _cards) if (c.institutionId != null) c.institutionId!};
    final entries = [
      for (final id in ids)
        if (_bankNames[id] != null) MapEntry(id, _bankNames[id]!),
    ]..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    return entries;
  }

  List<String> get _allTags => ({for (final c in _cards) ...c.tagList}.toList()..sort());

  List<CardItem> get _filteredCards {
    Iterable<CardItem> list = _cards;
    if (_cardFilter.startsWith('TYPE:')) {
      final type = _cardFilter.substring(5);
      list = list.where((c) => c.cardType.name == type);
    }
    if (_cardFilter.startsWith('BANK:')) {
      final bankId = _cardFilter.substring(5);
      list = list.where((c) => c.institutionId == bankId);
    }
    if (_cardFilter.startsWith('TAG:')) {
      final tag = _cardFilter.substring(4);
      list = list.where((c) => c.tagList.contains(tag));
    }
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((c) =>
          c.cardLabel.toLowerCase().contains(q) ||
          c.cardholderName.toLowerCase().contains(q) ||
          c.tags.toLowerCase().contains(q) ||
          c.lastFourDigits.contains(q));
    }
    final out = list.toList();
    int byOrder(CardItem a, CardItem b) => switch (_sort) {
          'expiry' => a.expiryDate.compareTo(b.expiryDate),
          'name' => a.cardLabel.toLowerCase().compareTo(b.cardLabel.toLowerCase()),
          _ => b.createdAt.compareTo(a.createdAt),
        };
    // Pinned cards always come first; the chosen sort orders within each group.
    out.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return byOrder(a, b);
    });
    return out;
  }

  void _showActions(CardItem card) {
    ValeyHaptics.medium();
    CardQuickActions.showSheet(
      context: context,
      card: card,
      bank: _banks[card.institutionId],
      onTogglePin: () => _togglePin(card),
    );
  }

  Future<void> _togglePin(CardItem card) async {
    ValeyHaptics.medium();
    await DatabaseHelper.instance.upsertCard(card.copyWithPinned(!card.isPinned));
    await _loadCards();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(card.isPinned ? 'Unpinned' : 'Pinned to the top'), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _buildCardStackTab(),
      BankingHousesScreen(onDataChanged: _loadCards),
      const DocumentLockerScreen(),
      const ExpiryRadarScreen(),
    ];

    // Android Back closes an open search before it leaves the app.
    return PopScope(
      canPop: !(_searching && _currentTabIndex == 0),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          _searching = false;
          _query = '';
        });
      },
      child: Scaffold(
      backgroundColor: const Color(0xFF090D16),
      // Every tab stays alive (so scroll position and state survive), but only
      // the current one is visible, touchable and animating; the rest fade.
      body: Stack(
        children: [
          for (var i = 0; i < pages.length; i++)
            AnimatedOpacity(
              opacity: i == _currentTabIndex ? 1 : 0,
              duration: ValeyDurations.quick,
              child: IgnorePointer(
                ignoring: i != _currentTabIndex,
                child: ExcludeSemantics(
                  excluding: i != _currentTabIndex,
                  child: TickerMode(
                    enabled: i == _currentTabIndex,
                    child: pages[i],
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: ValeyColors.hairline)),
        ),
        child: NavigationBar(
          selectedIndex: _currentTabIndex,
          onDestinationSelected: (idx) {
            if (idx == _currentTabIndex) return;
            ValeyHaptics.select();
            setState(() => _currentTabIndex = idx);
          },
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.credit_card_outlined), selectedIcon: Icon(Icons.credit_card_rounded), label: 'Cards'),
            NavigationDestination(icon: Icon(Icons.account_balance_outlined), selectedIcon: Icon(Icons.account_balance_rounded), label: 'Banks'),
            NavigationDestination(icon: Icon(Icons.folder_shared_outlined), selectedIcon: Icon(Icons.folder_shared_rounded), label: 'Proofs'),
            NavigationDestination(icon: Icon(Icons.radar_outlined), selectedIcon: Icon(Icons.radar_rounded), label: 'Radar'),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildCardStackTab() {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.lightBlueAccent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const ValeyLogo(size: 20),
            ),
            const SizedBox(width: 10),
            const Text(
              'VALEY',
              style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2.0, fontSize: 18),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(_searching ? Icons.search_off_rounded : Icons.search_rounded, color: Colors.white70),
            tooltip: _searching ? 'Close search' : 'Search cards',
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) _query = '';
            }),
          ),
          IconButton(
            icon: const Icon(Icons.sos_rounded, color: Colors.white70),
            tooltip: 'Lost wallet',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const LostWalletScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.lock_outline, color: Colors.white70),
            tooltip: 'Lock Vault',
            onPressed: widget.onLock,
          ),
          // Everything else lives in one menu so the bar never crowds the title.
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
            tooltip: 'More',
            onSelected: (v) {
              if (v.startsWith('sort:')) {
                setState(() => _sort = v.substring(5));
              } else if (v == 'layout') {
                _toggleLayoutMode();
              } else if (v == 'security') {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SecuritySettingsScreen()),
                );
              }
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: 'sort:newest', checked: _sort == 'newest', child: const Text('Newest first')),
              CheckedPopupMenuItem(value: 'sort:expiry', checked: _sort == 'expiry', child: const Text('Expiring soonest')),
              CheckedPopupMenuItem(value: 'sort:name', checked: _sort == 'name', child: const Text('Name A to Z')),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'layout',
                child: Text(_isStackLayout ? 'Show as list' : 'Show as wallet stack'),
              ),
              const PopupMenuItem(value: 'security', child: Text('Security and settings')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Colors.lightBlueAccent.shade700,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Card', style: TextStyle(fontWeight: FontWeight.bold)),
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AddCardScreen(
                onSaved: _loadCards,
                // Adding from the Debit filter starts a debit card.
                initialType: CardType.values.firstWhere(
                  (t) => _cardFilter == 'TYPE:${t.name}',
                  orElse: () => CardType.credit,
                ),
              ),
            ),
          );
        },
      ),
      // The cards scroll *behind* a frosted-glass header, so they blur and fade
      // under the search and filter chips instead of being cut off by a hard edge.
      body: Stack(
        children: [
          Positioned.fill(child: _cardsArea()),
          Positioned(top: 0, left: 0, right: 0, child: _glassHeader()),
        ],
      ),
    );
  }

  Widget _cardsArea() {
    return _isLoading
                ? Padding(padding: EdgeInsets.only(top: _headerHeight), child: const ValeyListSkeleton(rows: 3, rowHeight: 190))
                : _filteredCards.isEmpty
                    ? Padding(padding: EdgeInsets.only(top: _headerHeight), child: _buildEmptyCardsState())
                    : AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: _isStackLayout
                            ? ValeyCardStack(
                                topInset: _headerHeight,
                                bankNames: _bankNames,
                                onCardLongPress: _showActions,
                                key: ValueKey('stack-$_cardFilter-${_filteredCards.length}'),
                                cards: _filteredCards,
                                onCardSelected: _openCardDetail,
                              )
                            : ListView.builder(
                                key: ValueKey('list-$_cardFilter-${_filteredCards.length}'),
                                padding: EdgeInsets.only(bottom: 90, top: _headerHeight + 4),
                                itemCount: _filteredCards.length,
                                itemBuilder: (context, index) {
                                  final card = _filteredCards[index];
                                  return ValeyStaggeredReveal(
                                    key: ValueKey('list-card-${card.id}'),
                                    index: index,
                                    child: SwipeActionRow(
                                      rightLabel: card.isPinned ? 'Unpin' : 'Pin',
                                      rightIcon: card.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                                      onSwipeRight: () => _togglePin(card),
                                      isOpen: _openSwipeId == card.id,
                                      onOpenChanged: (open) => setState(() {
                                        if (open) {
                                          _openSwipeId = card.id;
                                        } else if (_openSwipeId == card.id) {
                                          _openSwipeId = null;
                                        }
                                      }),
                                      trayActions: [
                                        SwipeTrayAction(icon: Icons.copy_rounded, label: 'Number', onTap: () => CardQuickActions.copyNumber(context, card)),
                                        SwipeTrayAction(icon: Icons.lock_outline, label: 'CVV', onTap: () => CardQuickActions.copyCvv(context, card)),
                                        SwipeTrayAction(icon: Icons.call_rounded, label: 'Call', onTap: () => CardQuickActions.callHelpline(context, card, _banks[card.institutionId])),
                                      ],
                                      child: Semantics(
                                      button: true,
                                      excludeSemantics: true,
                                      label: '${card.cardLabel}, card ending ${card.lastFourDigits}, expires ${card.formattedExpiry}${card.isPinned ? ', pinned' : ''}',
                                      hint: 'Double tap to open. Long press for quick actions.',
                                      onTap: () => _openCardDetail(card),
                                      onLongPress: () => _showActions(card),
                                      child: GestureDetector(
                                        onLongPress: () => _showActions(card),
                                        child: ValeyCardMeshView(
 bankName: _bankNames[card.institutionId],
 showLtfBadge: false,
                                          card: card,
                                          onTap: () => _openCardDetail(card),
                                        ),
                                      ),
                                    )
                                    ),
                                  );
                                },
                              ),
                      );
  }

  final GlobalKey _headerKey = GlobalKey();
  double _headerHeight = 64;

  Widget _glassHeader() {
    // Measure the header so the cards start just below it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final h = _headerKey.currentContext?.size?.height;
      if (h != null && mounted && (h - _headerHeight).abs() > 0.5) {
        setState(() => _headerHeight = h);
      }
    });
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          key: _headerKey,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                ValeyColors.background.withValues(alpha: 0.92),
                ValeyColors.background.withValues(alpha: 0.55),
              ],
            ),
            border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
          if (_searching)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Search by name or last 4 digits',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: ValeyColors.surface,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
            ),
          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                _buildFilterChip('ALL', 'All Cards (${_cards.length})'),
                // Only the types the vault holds, so no filter is ever empty.
                for (final type in CardType.values)
                  if (_cards.any((c) => c.cardType == type))
                    _buildFilterChip('TYPE:${type.name}', '${type.name[0].toUpperCase()}${type.name.substring(1)}'),
                for (final b in _banksWithCards) _buildFilterChip('BANK:${b.key}', b.value),
                for (final t in _allTags) _buildFilterChip('TAG:$t', '#$t'),
              ],
            ),
          ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String value, String label) {
    return ValeyFilterPill(
      label: label,
      isSelected: _cardFilter == value,
      onTap: () => setState(() => _cardFilter = value),
    );
  }

  Widget _buildEmptyCardsState() {
    if (_query.isNotEmpty) {
      return const Center(child: Text('No cards match your search', style: TextStyle(color: Colors.white54)));
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.credit_card_off_rounded, color: Colors.white24, size: 64),
            const SizedBox(height: 16),
            const Text(
              'No Cards in Vault',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Add your first credit, debit, or gift card. Valey will absorb its colors and secure its CVV and application proofs.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
