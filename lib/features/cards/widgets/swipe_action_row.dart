import 'package:flutter/material.dart';
import 'package:valey/core/motion/valey_haptics.dart';

/// One round button in the tray that a left swipe reveals.
class SwipeTrayAction {
  const SwipeTrayAction({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// A row you can swipe sideways.
///
/// * Swipe **right** past the line and let go: [onSwipeRight] fires (pin or
///   unpin) and the row springs back.
/// * Swipe **left**: the row slides over to reveal a tray of buttons.
///
/// Haptics: a light tick when the right swipe is armed or the tray settles
/// open, and a firmer one when an action fires. Only one row should be open at
/// a time, so the parent owns [isOpen] and hears about changes in [onOpenChanged].
class SwipeActionRow extends StatefulWidget {
  const SwipeActionRow({
    super.key,
    required this.child,
    required this.rightLabel,
    required this.rightIcon,
    required this.onSwipeRight,
    required this.trayActions,
    required this.isOpen,
    required this.onOpenChanged,
  });

  final Widget child;
  final String rightLabel;
  final IconData rightIcon;
  final VoidCallback onSwipeRight;
  final List<SwipeTrayAction> trayActions;
  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;

  @override
  State<SwipeActionRow> createState() => _SwipeActionRowState();
}

class _SwipeActionRowState extends State<SwipeActionRow> with SingleTickerProviderStateMixin {
  static const double _buttonWidth = 76;
  static const double _armDistance = 96;

  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
  Animation<double>? _tween;
  double _dx = 0;
  bool _armed = false;

  double get _trayWidth => widget.trayActions.length * _buttonWidth;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final t = _tween;
      if (t != null) setState(() => _dx = t.value);
    });
  }

  @override
  void didUpdateWidget(SwipeActionRow old) {
    super.didUpdateWidget(old);
    // Another row opened: close this one.
    if (old.isOpen && !widget.isOpen && _dx < -1) _animateTo(0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    _tween = Tween<double>(begin: _dx, end: target).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller
      ..reset()
      ..forward();
  }

  void _onDragStart(DragStartDetails d) {
    _controller.stop();
    _armed = false;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    var next = _dx + d.delta.dx;
    // Resist past the ends, like a rubber band.
    if (next > _armDistance) next = _armDistance + (next - _armDistance) * 0.3;
    if (next < -_trayWidth) next = -_trayWidth + (next + _trayWidth) * 0.3;
    setState(() => _dx = next);
    final armed = _dx >= _armDistance;
    if (armed != _armed) {
      _armed = armed;
      if (armed) ValeyHaptics.light();
    }
  }

  void _onDragEnd(DragEndDetails d) {
    if (_dx >= _armDistance) {
      ValeyHaptics.medium();
      widget.onSwipeRight();
      _animateTo(0);
      return;
    }
    final velocity = d.primaryVelocity ?? 0;
    final open = _dx < -_trayWidth * 0.4 || velocity < -600;
    if (open && velocity <= 600) {
      _animateTo(-_trayWidth);
      if (!widget.isOpen) {
        ValeyHaptics.light();
        widget.onOpenChanged(true);
      }
    } else {
      _animateTo(0);
      if (widget.isOpen) widget.onOpenChanged(false);
    }
  }

  void _close() {
    _animateTo(0);
    widget.onOpenChanged(false);
  }

  @override
  Widget build(BuildContext context) {
    final open = _dx < -1;
    final rightProgress = (_dx / _armDistance).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _onDragStart,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      child: Stack(
        children: [
          // Right-swipe indicator (pin / unpin), on the left edge.
          if (_dx > 1)
            Positioned.fill(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 28),
                  child: Opacity(
                    opacity: rightProgress,
                    child: Transform.scale(
                      scale: 0.8 + 0.2 * rightProgress + (_armed ? 0.12 : 0),
                      child: _bubble(widget.rightIcon, widget.rightLabel, highlighted: _armed),
                    ),
                  ),
                ),
              ),
            ),
          // Left-swipe tray, on the right edge.
          if (open)
            Positioned.fill(
              child: Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: _trayWidth,
                  child: Row(
                    children: [
                      for (final a in widget.trayActions)
                        SizedBox(
                          width: _buttonWidth,
                          child: GestureDetector(
                            onTap: () {
                              ValeyHaptics.medium();
                              _close();
                              a.onTap();
                            },
                            child: _bubble(a.icon, a.label),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_dx, 0),
            // While the tray is open, a tap closes it instead of opening the card.
            child: open
                ? GestureDetector(onTap: _close, child: AbsorbPointer(child: widget.child))
                : widget.child,
          ),
        ],
      ),
    );
  }

  Widget _bubble(IconData icon, String label, {bool highlighted = false}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: highlighted ? Colors.lightBlueAccent : Colors.white.withValues(alpha: 0.12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Icon(icon, size: 22, color: highlighted ? const Color(0xFF090D16) : Colors.white),
        ),
        const SizedBox(height: 5),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
      ],
    );
  }
}
