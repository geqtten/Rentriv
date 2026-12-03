import 'package:flutter/material.dart';

/// Switches views while keeping each tab navigator and its state mounted.
class FadeIndexedStack extends StatefulWidget {
  const FadeIndexedStack({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<FadeIndexedStack> with SingleTickerProviderStateMixin {
  static const _fadeOutEnd = 0.35;
  static const _rise = 10.0;

  late int _visibleIndex = widget.index;
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  )..addListener(_showNextTab);

  void _showNextTab() {
    if (_animation.value >= _fadeOutEnd && _visibleIndex != widget.index) {
      setState(() => _visibleIndex = widget.index);
    }
  }

  @override
  void didUpdateWidget(covariant FadeIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;

    if (MediaQuery.disableAnimationsOf(context)) {
      _visibleIndex = widget.index;
      _animation.value = 1;
    } else if (!_animation.isAnimating || _animation.value >= _fadeOutEnd) {
      _animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    builder: (context, child) {
      final time = _animation.value;
      final fadingOut = time < _fadeOutEnd;
      final incoming = fadingOut
          ? 0.0
          : Curves.easeOutCubic.transform((time - _fadeOutEnd) / (1 - _fadeOutEnd));
      return IgnorePointer(
        ignoring: _visibleIndex != widget.index,
        child: Opacity(
          opacity: fadingOut ? 1 - time / _fadeOutEnd : incoming,
          child: Transform.translate(
            offset: Offset(0, fadingOut ? 0 : _rise * (1 - incoming)),
            child: child,
          ),
        ),
      );
    },
    child: IndexedStack(
      index: _visibleIndex,
      sizing: StackFit.expand,
      children: [
        for (final (index, child) in widget.children.indexed)
          Offstage(
            offstage: index != _visibleIndex,
            child: ExcludeFocus(
              excluding: index != widget.index,
              child: TickerMode(enabled: index == _visibleIndex, child: child),
            ),
          ),
      ],
    ),
  );
}
