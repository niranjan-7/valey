import 'package:flutter/material.dart';
import 'package:valey/core/motion/valey_skeleton.dart';
import '../../../data/models/card_item.dart';
import '../../../data/database/database_helper.dart';
import '../widgets/valey_card_mesh_view.dart';
import '../widgets/card_detail_drawer.dart';

class ExpiryRadarScreen extends StatefulWidget {
  const ExpiryRadarScreen({super.key});

  @override
  State<ExpiryRadarScreen> createState() => _ExpiryRadarScreenState();
}

class _ExpiryRadarScreenState extends State<ExpiryRadarScreen> {
  List<CardItem> _cards = [];
  bool _isLoading = true;
  Map<String, String> _bankNames = {};

  @override
  void initState() {
    super.initState();
    DatabaseHelper.changes.addListener(_loadCards);
    _loadCards();
  }

  @override
  void dispose() {
    DatabaseHelper.changes.removeListener(_loadCards);
    super.dispose();
  }

  Future<void> _loadCards() async {
    final all = await DatabaseHelper.instance.getAllCards();
    final banks = await DatabaseHelper.instance.getAllInstitutions();
    _bankNames = {for (final b in banks) b.id: b.name};
    // Sort by days until expiry ascending
    all.sort((a, b) => a.daysUntilExpiry.compareTo(b.daysUntilExpiry));
    if (mounted) {
      setState(() {
        _cards = all;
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
        title: const Text('Expiry & Renewal Radar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      ),
      body: _isLoading
          ? const ValeyListSkeleton(rows: 4, rowHeight: 84)
          : _cards.isEmpty
              ? Center(
                  child: Text(
                    'No cards in vault yet.',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: _cards.length,
                  itemBuilder: (context, index) {
                    final card = _cards[index];
                    final days = card.daysUntilExpiry;

                    Color statusColor;
                    String statusText;
                    if (card.isExpired) {
                      statusColor = Colors.red;
                      statusText = 'EXPIRED';
                    } else if (card.isCriticalExpiry) {
                      statusColor = Colors.redAccent;
                      statusText = 'EXPIRES IN $days DAYS';
                    } else if (card.isUpcomingExpiry) {
                      statusColor = Colors.amber;
                      statusText = 'EXPIRES IN $days DAYS';
                    } else {
                      statusColor = Colors.greenAccent;
                      statusText = 'HEALTHY ($days DAYS)';
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                statusText,
                                style: TextStyle(
                                  color: statusColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ValeyCardMeshView(
 bankName: _bankNames[card.institutionId],
 showLtfBadge: false,
                          card: card,
                          onTap: () {
                            showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (ctx) => CardDetailDrawer(
                                card: card,
                                onCardChanged: _loadCards,
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                      ],
                    );
                  },
                ),
    );
  }
}
