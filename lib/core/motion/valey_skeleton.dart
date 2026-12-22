import 'package:flutter/material.dart';

/// A softly pulsing placeholder shown while data loads, instead of a spinner.
/// Holds still when the system's "remove animations" setting is on.
class ValeySkeleton extends StatefulWidget {
  final double? width;
  final double height;
  final double radius;

  const ValeySkeleton({super.key, this.width, required this.height, this.radius = 14});

  @override
  State<ValeySkeleton> createState() => _ValeySkeletonState();
}

class _ValeySkeletonState extends State<ValeySkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: Color.lerp(const Color(0xFF131D31), const Color(0xFF1B2842), _controller.value),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// A few skeleton rows standing in for a list while it loads.
class ValeyListSkeleton extends StatelessWidget {
  final int rows;
  final double rowHeight;

  const ValeyListSkeleton({super.key, this.rows = 4, this.rowHeight = 84});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        itemCount: rows,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (_, _) => ValeySkeleton(height: rowHeight),
      ),
    );
  }
}
