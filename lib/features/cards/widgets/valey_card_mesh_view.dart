import 'package:valey/core/motion/valey_haptics.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/motion/card_shader_cache.dart';
import '../../../core/motion/card_tilt_controller.dart';
import '../../../core/motion/security_motion_widgets.dart';
import '../../../core/theme/card_color_engine.dart';
import '../../../data/models/card_item.dart';
import '../../scanner/logic/card_number.dart';

/// Luxury ISO/IEC 7810 ID-1 card renderer powered by an Impeller GLSL metallic
/// foil shader, adaptive hardware tilt, passive pointer parallax, and 3D flip.
class ValeyCardMeshView extends StatefulWidget {
  final CardItem card;
  final bool showFullNumber;

  /// The issuing bank's exact name, printed small above the card's title.
  final String? bankName;

  /// The lifetime-free badge is shown on the card's face only where the card is
  /// opened (detail view and the add-card preview), not in lists.
  final bool showLtfBadge;
  final VoidCallback? onTap;
  final double elevation;

  /// Enables interactive 3D front/back card flipping via tap or [isFlipped].
  final bool flippable;

  /// Optional controlled flip state (`true` shows back face with CVV/stripe).
  final bool? isFlipped;

  /// Invoked when the user taps to flip the card.
  final ValueChanged<bool>? onFlipChanged;

  /// Enables hardware gyroscope/accelerometer tilt reflections.
  final bool enableTilt;

  /// Controls whether the CVV on the card back face is unmasked.
  final bool isCvvRevealed;

  /// Controls whether the ATM PIN badge on the card back face is unmasked.
  final bool isPinRevealed;

  /// Optional callback when tapping the masked CVV pill on the back face.
  final VoidCallback? onRevealCvvRequested;

  /// Displays a compact last-4 digit pill on the top-right header when the
  /// card sits partially overlapped inside a wallet deck stack.
  final bool showStackLastFour;

  const ValeyCardMeshView({
    this.bankName,
    this.showLtfBadge = true,
    super.key,
    required this.card,
    this.showFullNumber = false,
    this.onTap,
    this.elevation = 16.0,
    this.flippable = false,
    this.isFlipped,
    this.onFlipChanged,
    this.enableTilt = true,
    this.isCvvRevealed = false,
    this.isPinRevealed = false,
    this.onRevealCvvRequested,
    this.showStackLastFour = false,
  });

  @override
  State<ValeyCardMeshView> createState() => _ValeyCardMeshViewState();
}

class _ValeyCardMeshViewState extends State<ValeyCardMeshView>
    with TickerProviderStateMixin {
  static const _springPhysics = SpringDescription(
    mass: 1.0,
    stiffness: 180.0,
    damping: 15.5,
  );

  late final AnimationController _flipController;
  late final AnimationController _pointerSpringController;
  ui.FragmentProgram? _program;

  bool _internalFlipped = false;
  Offset _pointerTilt = Offset.zero;
  Offset _pointerSpringStart = Offset.zero;
  bool _tiltSubscribed = false;

  bool get _effectiveFlipped => widget.isFlipped ?? _internalFlipped;

  @override
  void initState() {
    super.initState();
    _flipController = AnimationController.unbounded(
      vsync: this,
      value: _effectiveFlipped ? 1.0 : 0.0,
    );
    _pointerSpringController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..addListener(_onPointerSpringTick);

    _program = CardShaderCache.instance.cardFoilProgram;
    if (_program == null) {
      CardShaderCache.instance.ensureLoaded().then((loaded) {
        if (mounted && loaded != null) {
          setState(() => _program = loaded);
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTiltSubscription();
  }

  @override
  void didUpdateWidget(covariant ValeyCardMeshView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enableTilt != widget.enableTilt) {
      _syncTiltSubscription();
    }
    if (widget.isFlipped != null && widget.isFlipped != oldWidget.isFlipped) {
      _animateFlipTo(widget.isFlipped!);
    }
  }

  void _syncTiltSubscription() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final shouldSubscribe = widget.enableTilt && !reduceMotion;
    if (shouldSubscribe && !_tiltSubscribed) {
      CardTiltController.instance.acquire();
      _tiltSubscribed = true;
    } else if (!shouldSubscribe && _tiltSubscribed) {
      CardTiltController.instance.release();
      _tiltSubscribed = false;
    }
  }

  void _onPointerSpringTick() {
    setState(() {
      _pointerTilt =
          Offset.lerp(_pointerSpringStart, Offset.zero, _pointerSpringController.value) ??
          Offset.zero;
    });
  }

  void _springPointerToZero() {
    if (_pointerTilt == Offset.zero) return;
    _pointerSpringStart = _pointerTilt;
    _pointerSpringController.animateWith(
      SpringSimulation(_springPhysics, 0.0, 1.0, 0.0),
    );
  }

  void _updatePointerTilt(Offset localPosition, Size boxSize) {
    if (boxSize.width <= 0 || boxSize.height <= 0) return;
    _pointerSpringController.stop();
    final nx = ((localPosition.dx / boxSize.width) - 0.5) * 2.0;
    final ny = ((localPosition.dy / boxSize.height) - 0.5) * 2.0;
    setState(() {
      _pointerTilt = Offset(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
    });
  }

  void _animateFlipTo(bool flipped) {
    final target = flipped ? 1.0 : 0.0;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _flipController.value = target;
      return;
    }
    _flipController.animateWith(
      SpringSimulation(_springPhysics, _flipController.value, target, 0.0),
    );
  }

  void _handleCardTap() {
    if (widget.onTap != null) {
      widget.onTap!();
      return;
    }
    if (!widget.flippable) return;
    ValeyHaptics.light();
    final next = !_effectiveFlipped;
    if (widget.isFlipped == null) {
      setState(() => _internalFlipped = next);
      _animateFlipTo(next);
    }
    widget.onFlipChanged?.call(next);
  }

  @override
  void dispose() {
    if (_tiltSubscribed) {
      CardTiltController.instance.release();
      _tiltSubscribed = false;
    }
    _flipController.dispose();
    _pointerSpringController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Color(widget.card.primaryColor);
    final accent = Color(widget.card.accentColor);
    final palette = CardColorEngine.derivePalette(primary, accent);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth - 32
            : 340.0;
        final estimatedSize = Size(math.max(120, width), math.max(80, width / 1.586));

        return MouseRegion(
          onExit: (_) => _springPointerToZero(),
          onHover: reduceMotion
              ? null
              : (event) => _updatePointerTilt(event.localPosition, estimatedSize),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: reduceMotion
                ? null
                : (event) => _updatePointerTilt(event.localPosition, estimatedSize),
            onPointerMove: reduceMotion
                ? null
                : (event) => _updatePointerTilt(event.localPosition, estimatedSize),
            onPointerUp: (_) => _springPointerToZero(),
            onPointerCancel: (_) => _springPointerToZero(),
            child: GestureDetector(
              onTap: _handleCardTap,
              child: AnimatedBuilder(
                animation: Listenable.merge([
                  _flipController,
                  if (_tiltSubscribed) CardTiltController.instance,
                ]),
                builder: (context, _) {
                  final hwTilt = _tiltSubscribed
                      ? CardTiltController.instance.value
                      : Offset.zero;
                  final combinedTilt = reduceMotion
                      ? Offset.zero
                      : Offset(
                          (hwTilt.dx * 0.7 + _pointerTilt.dx * 0.85).clamp(-1.0, 1.0),
                          (hwTilt.dy * 0.7 + _pointerTilt.dy * 0.85).clamp(-1.0, 1.0),
                        );

                  final flipProgress = _flipController.value;
                  final flipRadians = flipProgress * math.pi;
                  // Wrap smoothly when spring overshoots around pi / 2 boundary.
                  final normalizedAngle = flipRadians.abs() % (2 * math.pi);
                  final isBackVisible =
                      normalizedAngle > (math.pi / 2) && normalizedAngle < (3 * math.pi / 2);

                  final tiltX = combinedTilt.dy * 0.095;
                  final tiltY = -combinedTilt.dx * 0.11;

                  final transform = Matrix4.identity()
                    ..setEntry(3, 2, 0.0012)
                    ..rotateX(tiltX)
                    ..rotateY(tiltY + flipRadians);

                  return Transform(
                    alignment: Alignment.center,
                    transform: transform,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          // Dynamic colored ambient glow shifting opposite to tilt
                          BoxShadow(
                            color: primary.withValues(alpha: 0.38),
                            blurRadius: widget.elevation * 1.6,
                            spreadRadius: 1,
                            offset: Offset(
                              -combinedTilt.dx * 8.0,
                              widget.elevation * 0.6 + combinedTilt.dy * 6.0,
                            ),
                          ),
                          // Subtle accent catchlight aura
                          BoxShadow(
                            color: accent.withValues(alpha: 0.14),
                            blurRadius: widget.elevation * 2.2,
                            offset: Offset(combinedTilt.dx * 6.0, 2),
                          ),
                          // High-frequency crisp contact shadow
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.22),
                            blurRadius: 10,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: AspectRatio(
                          aspectRatio: 1.586, // Standard ID-1 ISO/IEC 7810 ratio
                          child: CustomPaint(
                            painter: _CardMeshPainter(
                              palette: palette,
                              tilt: combinedTilt,
                              isBack: isBackVisible,
                              program: _program,
                            ),
                            child: isBackVisible
                                ? Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.rotationY(math.pi),
                                    child: _buildBackFace(palette, combinedTilt),
                                  )
                                : _buildFrontFace(palette, combinedTilt),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFrontFace(CardPalette palette, Offset tilt) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Top Row: Card Label + Network + LTF Foil Badge
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.bankName != null && widget.bankName!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          widget.bankName!.toUpperCase(),
                          style: TextStyle(
                            color: palette.textColor.withValues(alpha: 0.62),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.6,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    Text(
                      widget.card.cardLabel.toUpperCase(),
                      style: TextStyle(
                        color: palette.textColor.withValues(alpha: 0.92),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.showLtfBadge && widget.card.isLifetimeFree) _buildLtfBadge(palette, tilt),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildNetworkBadge(widget.card.network, palette.textColor),
                  if (widget.showStackLastFour && widget.card.lastFourDigits.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '•• ${widget.card.lastFourDigits}',
                        style: TextStyle(
                          color: palette.textColor.withValues(alpha: 0.72),
                          fontSize: 11,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),

          // Middle Row: Tilting EMV Chip & Contactless Arc
          Row(
            children: [
              _buildEmvChip(palette.foil, tilt),
              const SizedBox(width: 14),
              Icon(
                Icons.contactless_rounded,
                color: palette.textColor.withValues(alpha: 0.65),
                size: 24,
              ),
              const Spacer(),
              if (widget.flippable)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: palette.textColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.flip_rounded,
                        size: 12,
                        color: palette.textColor.withValues(alpha: 0.7),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'CVV',
                        style: TextStyle(
                          color: palette.textColor.withValues(alpha: 0.7),
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),

          // Bottom Section: Number, Holder & Expiry
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.showFullNumber
                    ? _formatCardNumber(widget.card.cardNumber)
                    : widget.card.maskedCardNumber,
                style: TextStyle(
                  color: palette.textColor,
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.6,
                  fontFamily: 'monospace',
                  shadows: [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 4,
                      offset: const Offset(1, 1),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      (widget.card.cardholderName.isEmpty
                              ? 'VALEY MEMBER'
                              : widget.card.cardholderName)
                          .toUpperCase(),
                      style: TextStyle(
                        color: palette.textColor.withValues(alpha: 0.8),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.1,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Row(
                    children: [
                      Text(
                        'VALID\nTHRU',
                        style: TextStyle(
                          color: palette.textColor.withValues(alpha: 0.5),
                          fontSize: 7,
                          fontWeight: FontWeight.w800,
                          height: 0.9,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.card.formattedExpiry,
                        style: TextStyle(
                          color: palette.textColor,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBackFace(CardPalette palette, Offset tilt) {
    final hasPin =
        widget.card.atmPin != null && widget.card.atmPin!.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        // Anodized Magnetic Stripe
        Container(
          height: 36,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-0.8 + tilt.dx * 0.4, -1),
              end: Alignment(0.8 + tilt.dx * 0.4, 1),
              colors: const [
                Color(0xFF0A0D12),
                Color(0xFF1F2937),
                Color(0xFF07090D),
              ],
            ),
            border: Border.symmetric(
              horizontal: BorderSide(
                color: palette.foil.withValues(alpha: 0.16),
                width: 0.6,
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Signature Strip + Interactive CVV Pill
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          widget.card.cardholderName.isEmpty
                              ? 'AUTHORIZED SIGNATURE'
                              : widget.card.cardholderName.toUpperCase(),
                          style: const TextStyle(
                            color: Color(0xFF334155),
                            fontSize: 10,
                            fontStyle: FontStyle.italic,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: widget.onRevealCvvRequested,
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: palette.foil.withValues(alpha: 0.55),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'CVV ',
                              style: TextStyle(
                                color: palette.foil.withValues(alpha: 0.8),
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            CipherRevealText(
                              text: widget.card.cvv,
                              maskedText: '•••',
                              revealed: widget.isCvvRevealed,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'monospace',
                                letterSpacing: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // Back Footer: ATM PIN + Network Hologram + Return Flip Cue
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'VALEY ZERO-KNOWLEDGE VAULT',
                          style: TextStyle(
                            color: palette.textColor.withValues(alpha: 0.45),
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                        ),
                        if (hasPin) ...[
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: palette.textColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'PIN: ',
                                  style: TextStyle(
                                    color: palette.textColor.withValues(alpha: 0.9),
                                    fontSize: 10,
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                CipherRevealText(
                                  text: widget.card.atmPin ?? '',
                                  maskedText: '••••',
                                  revealed: widget.isPinRevealed,
                                  style: TextStyle(
                                    color: palette.textColor.withValues(alpha: 0.9),
                                    fontSize: 10,
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 28,
                          height: 18,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            gradient: LinearGradient(
                              begin: Alignment(-1.0 + tilt.dx, -0.5),
                              end: Alignment(1.0 + tilt.dx, 0.5),
                              colors: [
                                palette.foil.withValues(alpha: 0.65),
                                palette.accent.withValues(alpha: 0.7),
                                Colors.white.withValues(alpha: 0.8),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.flip_to_front_rounded,
                          color: palette.textColor.withValues(alpha: 0.65),
                          size: 18,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLtfBadge(CardPalette palette, Offset tilt) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment(-0.8 + tilt.dx * 0.5, -1),
          end: Alignment(0.8 + tilt.dx * 0.5, 1),
          colors: [
            palette.foil.withValues(alpha: 0.25),
            palette.foil.withValues(alpha: 0.1),
            palette.foil.withValues(alpha: 0.3),
          ],
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: palette.foil.withValues(alpha: 0.55),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('💎 ', style: TextStyle(fontSize: 10)),
          Text(
            'LIFETIME FREE',
            style: TextStyle(
              color: palette.foil,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }

  String _formatCardNumber(String raw) {
    final clean = raw.replaceAll(RegExp(r'\s+'), '');
    // Real numbers group by network (Amex is 4-6-5); masked ones stay in fours.
    if (RegExp(r'^\d+$').hasMatch(clean)) return CardNumber.format(clean);
    final buffer = StringBuffer();
    for (int i = 0; i < clean.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(clean[i]);
    }
    return buffer.toString();
  }

  Widget _buildEmvChip(Color foilColor, Offset tilt) {
    return Container(
      width: 38,
      height: 28,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment(-0.9 + tilt.dx * 0.6, -0.9 + tilt.dy * 0.6),
          end: Alignment(0.9 + tilt.dx * 0.6, 0.9 + tilt.dy * 0.6),
          colors: [
            foilColor.withValues(alpha: 0.95),
            Colors.white.withValues(alpha: 0.85),
            foilColor.withValues(alpha: 0.75),
          ],
          stops: const [0.15, 0.5, 0.88],
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.black.withValues(alpha: 0.28), width: 1),
      ),
      child: CustomPaint(painter: _ChipLinesPainter()),
    );
  }

  Widget _buildNetworkBadge(CardNetwork network, Color textColor) {
    String label;
    switch (network) {
      case CardNetwork.visa:
        label = 'VISA';
        break;
      case CardNetwork.mastercard:
        label = 'Mastercard';
        break;
      case CardNetwork.amex:
        label = 'AMEX';
        break;
      case CardNetwork.rupay:
        label = 'RuPay';
        break;
      case CardNetwork.discover:
        label = 'DISCOVER';
        break;
      default:
        label = 'CARD';
    }

    return Text(
      label,
      style: TextStyle(
        color: textColor,
        fontSize: 16,
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
        letterSpacing: 1.0,
      ),
    );
  }
}

class _CardMeshPainter extends CustomPainter {
  final CardPalette palette;
  final Offset tilt;
  final bool isBack;
  final ui.FragmentProgram? program;

  _CardMeshPainter({
    required this.palette,
    required this.tilt,
    required this.isBack,
    required this.program,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    if (program != null) {
      final shader = program!.fragmentShader();
      shader
        // uSize (0, 1)
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        // uTilt (2, 3)
        ..setFloat(2, tilt.dx)
        ..setFloat(3, tilt.dy)
        // uPrimary (4..7)
        ..setFloat(4, palette.primary.r)
        ..setFloat(5, palette.primary.g)
        ..setFloat(6, palette.primary.b)
        ..setFloat(7, palette.primary.a)
        // uAccent (8..11)
        ..setFloat(8, palette.accent.r)
        ..setFloat(9, palette.accent.g)
        ..setFloat(10, palette.accent.b)
        ..setFloat(11, palette.accent.a)
        // uFoil (12..15)
        ..setFloat(12, palette.foil.r)
        ..setFloat(13, palette.foil.g)
        ..setFloat(14, palette.foil.b)
        ..setFloat(15, palette.foil.a)
        // uFlags (16..19): uTime, uIsDark, uIsBack, uIntensity
        ..setFloat(16, 0.0)
        ..setFloat(17, palette.isDark ? 1.0 : 0.0)
        ..setFloat(18, isBack ? 1.0 : 0.0)
        ..setFloat(19, 1.0);

      canvas.drawRect(rect, Paint()..shader = shader);
    } else {
      // Deterministic Canvas fallback (used before shader loads or in widget tests)
      final baseGradient = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          palette.primary,
          palette.primary.withValues(alpha: 0.85),
          palette.primary,
        ],
      );
      canvas.drawRect(rect, Paint()..shader = baseGradient.createShader(rect));

      final glowPaint = Paint()
        ..shader = RadialGradient(
          center: Alignment(-0.55 + tilt.dx * 0.35, -0.55 + tilt.dy * 0.3),
          radius: 1.1,
          colors: [
            palette.accent.withValues(alpha: isBack ? 0.25 : 0.45),
            palette.accent.withValues(alpha: 0.12),
            Colors.transparent,
          ],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(rect);
      canvas.drawRect(rect, glowPaint);

      final shimmerPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1.0 + tilt.dx * 0.6, -1.0 + tilt.dy * 0.6),
          end: Alignment(1.0 + tilt.dx * 0.6, 1.0 + tilt.dy * 0.6),
          colors: [
            Colors.transparent,
            palette.foil.withValues(alpha: 0.14),
            Colors.transparent,
          ],
          stops: const [0.35, 0.5, 0.65],
        ).createShader(rect);
      canvas.drawRect(rect, shimmerPaint);
    }

    // Subtle anodized chamfer border highlight rotating softly with tilt
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = LinearGradient(
        begin: Alignment(-0.8 + tilt.dx * 0.5, -0.8 + tilt.dy * 0.5),
        end: Alignment(0.8 - tilt.dx * 0.5, 0.8 - tilt.dy * 0.5),
        colors: [
          palette.foil.withValues(alpha: 0.45),
          palette.textColor.withValues(alpha: 0.14),
          palette.accent.withValues(alpha: 0.35),
        ],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.5), const Radius.circular(20)),
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CardMeshPainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.tilt != tilt ||
      oldDelegate.isBack != isBack ||
      oldDelegate.program != program;
}

class _ChipLinesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.32)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    // Contact pad horizontal lines and center divide
    canvas.drawLine(
      Offset(size.width * 0.34, 0),
      Offset(size.width * 0.34, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.66, 0),
      Offset(size.width * 0.66, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width * 0.34, size.height * 0.5),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.66, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
