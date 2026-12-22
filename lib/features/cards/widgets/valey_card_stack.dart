import 'package:valey/core/motion/valey_haptics.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/motion/valey_motion_widgets.dart';
import '../../../data/models/card_item.dart';
import 'valey_card_mesh_view.dart';

/// Interactive Apple-Wallet-style overlapping card deck driven by scroll depth,
/// pull-to-fan overscroll, and spring focus lift physics.
class ValeyCardStack extends StatefulWidget {
  final List<CardItem> cards;
  final ValueChanged<CardItem> onCardSelected;

  /// Space kept free above the first card, for a header the deck scrolls under.
  final double topInset;

  /// Bank names by institution id, printed on each card.
  final Map<String, String> bankNames;

  /// Called when a card is held down (the quick-actions sheet).
  final ValueChanged<CardItem>? onCardLongPress;

  const ValeyCardStack({
    super.key,
    this.topInset = 0,
    this.bankNames = const {},
    this.onCardLongPress,
    required this.cards,
    required this.onCardSelected,
  });

  @override
  State<ValeyCardStack> createState() => _ValeyCardStackState();
}

class _ValeyCardStackState extends State<ValeyCardStack>
    with SingleTickerProviderStateMixin {
  static const double _collapsedStride = 78.0;
  static const double _expandedStride = 132.0;
  static const _springPhysics = SpringDescription(
    mass: 1.0,
    stiffness: 190.0,
    damping: 17.0,
  );

  final ScrollController _scrollController = ScrollController();
  late final AnimationController _spreadController;

  bool _isFannedOpen = false;

  /// How far the deck can scroll before it runs out, with no fan applied.
  /// Pulling past it fans the deck open, like pulling down past the top does.
  double _baseMaxScroll = 0;
  String? _liftedCardId;

  @override
  void initState() {
    super.initState();
    _spreadController = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _spreadController.dispose();
    super.dispose();
  }

  void _toggleFan() {
    ValeyHaptics.select();
    final next = !_isFannedOpen;
    setState(() => _isFannedOpen = next);
    final target = next ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _spreadController.value = target;
      return;
    }
    _spreadController.animateWith(
      SpringSimulation(_springPhysics, _spreadController.value, target, 0.0),
    );
  }

  Future<void> _handleCardTap(CardItem card) async {
    ValeyHaptics.select();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!reduceMotion) {
      setState(() => _liftedCardId = card.id);
      await Future.delayed(const Duration(milliseconds: 110));
      if (!mounted) return;
      setState(() => _liftedCardId = null);
    }
    widget.onCardSelected(card);
  }

  @override
  Widget build(BuildContext context) {
    final cards = widget.cards;
    if (cards.isEmpty) return const SizedBox.shrink();

    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 380.0;
        final cardWidth = (viewportWidth - 32.0).clamp(180.0, 620.0);
        final cardHeight = (cardWidth / 1.586) + 16.0;

        return AnimatedBuilder(
          animation: Listenable.merge([_scrollController, _spreadController]),
          builder: (context, _) {
            final scrollOffset = _scrollController.hasClients
                ? _scrollController.offset
                : 0.0;
            final spreadT = _spreadController.value.clamp(0.0, 1.25);

            // Where the deck would end with no fan applied. Working it out here,
            // not from the scroll view, matters: the fan itself makes the deck
            // taller, so the scroll view's own end keeps moving away as you pull.
            final baseStride = _collapsedStride + ((_expandedStride - _collapsedStride) * spreadT);
            final baseContent = 6 + widget.topInset + ((cards.length - 1) * baseStride) + cardHeight + 16.0 +
                (cards.length > 1 ? 52.0 : 0.0) + 96.0;
            final viewport = constraints.maxHeight.isFinite ? constraints.maxHeight : baseContent;
            _baseMaxScroll = math.max(0.0, baseContent - viewport);

            // Pulling down past the top, or up past the last card, fans the
            // wallet deck open.
            final pullTop = scrollOffset < 0 ? -scrollOffset : 0.0;
            final pullBottom = scrollOffset > _baseMaxScroll ? scrollOffset - _baseMaxScroll : 0.0;
            final pullSpread = !reduceMotion ? (math.max(pullTop, pullBottom) * 0.45).clamp(0.0, 64.0) : 0.0;

            final currentStride =
                _collapsedStride +
                ((_expandedStride - _collapsedStride) * spreadT) +
                pullSpread;

            final stackTotalHeight =
                ((cards.length - 1) * currentStride) + cardHeight + 16.0;

            return NotificationListener<ScrollEndNotification>(
              onNotification: (_) {
                // The fan makes the deck taller, so the scroll view doesn't
                // pull itself back after a pull at the bottom. Do it here.
                if (_scrollController.hasClients && _scrollController.offset > _baseMaxScroll + 0.5) {
                  _scrollController.animateTo(
                    _baseMaxScroll,
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                  );
                }
                return false;
              },
              child: SingleChildScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.only(top: 6 + widget.topInset, bottom: 96),
              child: Column(
                children: [
                  SizedBox(
                    height: stackTotalHeight,
                    width: viewportWidth,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (int i = 0; i < cards.length; i++)
                          _buildDeckCard(
                            card: cards[i],
                            index: i,
                            totalCards: cards.length,
                            stride: currentStride,
                            scrollOffset: scrollOffset,
                            reduceMotion: reduceMotion,
                          ),
                      ],
                    ),
                  ),
                  if (cards.length > 1)
                    // On the left, clear of the Add Card button.
                    Container(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.only(top: 4, left: 16),
                      child: TextButton.icon(
                        onPressed: _toggleFan,
                        icon: Icon(
                          _isFannedOpen
                              ? Icons.unfold_less_rounded
                              : Icons.unfold_more_rounded,
                          size: 16,
                          color: Colors.white54,
                        ),
                        label: Text(
                          _isFannedOpen
                              ? 'Collapse Deck'
                              : 'Fan Deck (${cards.length} Cards)',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            );
          },
        );
      },
    );
  }

  Widget _buildDeckCard({
    required CardItem card,
    required int index,
    required int totalCards,
    required double stride,
    required double scrollOffset,
    required bool reduceMotion,
  }) {
    final isFrontmost = index == totalCards - 1;
    final yPos = index * stride;
    final relativeY = yPos - scrollOffset;

    // Gentle perspective depth step so back cards tuck neatly behind front card.
    final reverseDepth = (totalCards - 1 - index).clamp(0, 6);
    double depthScale = 1.0 - (reverseDepth * 0.009);
    double pocketTiltX = 0.0;

    if (!reduceMotion && relativeY < 16.0) {
      final squeeze = ((-relativeY + 16.0) / 140.0).clamp(0.0, 1.0);
      depthScale = (depthScale - squeeze * 0.05).clamp(0.88, 1.0);
      pocketTiltX = -squeeze * 0.045;
    }

    final isLifted = _liftedCardId == card.id;
    final liftY = isLifted ? -14.0 : 0.0;
    final liftScale = isLifted ? 1.025 : 1.0;

    final cardTransform = Matrix4.identity()
      ..setEntry(3, 2, 0.001)
      ..rotateX(pocketTiltX);

    return Positioned(
      key: ValueKey('deck-${card.id}'),
      top: yPos,
      left: 0,
      right: 0,
      child: ValeyStaggeredReveal(
        index: index,
        offsetY: 22.0,
        child: AnimatedContainer(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOutBack,
          transform: Matrix4.translationValues(0, liftY, 0),
          child: Transform.scale(
            scale: depthScale * liftScale,
            alignment: Alignment.topCenter,
            child: Transform(
              alignment: Alignment.topCenter,
              transform: cardTransform,
              child: GestureDetector(
                onLongPress: widget.onCardLongPress == null ? null : () => widget.onCardLongPress!(card),
                child: ValeyCardMeshView(
 bankName: widget.bankNames[card.institutionId],
 showLtfBadge: false,
                card: card,
                elevation: math.max(8.0, 10.0 + index * 1.5),
                enableTilt: isFrontmost,
                showStackLastFour: !isFrontmost,
                onTap: () => _handleCardTap(card),
              ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
