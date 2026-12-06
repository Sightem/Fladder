import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:collection/collection.dart';

import 'package:fladder/util/list_padding.dart';

class Area {
  final double initialArea;
  final double maxArea;
  final double minArea;

  final BoxConstraints constraints;

  Area({
    required this.initialArea,
    this.maxArea = 0.85,
    this.minArea = 0.3,
    this.constraints = const BoxConstraints(),
  })  : assert(initialArea > 0, 'Area must be greater than 0'),
        assert(
          initialArea < 1,
          'Area must be less than 1',
        );
}

class SplitArea extends StatefulWidget {
  final List<Area> areas;
  final List<Widget> children;
  final Axis axis;
  const SplitArea({
    super.key,
    required this.areas,
    required this.children,
    required this.axis,
  }) : assert(areas.length >= children.length, "Areas count must be greater than or equal to children count");

  @override
  State<SplitArea> createState() => _SplitAreaState();
}

class _SplitAreaState extends State<SplitArea> {
  final currentAreas = <double>[];

  @override
  void initState() {
    super.initState();
    currentAreas.addAll(widget.areas.map((e) => e.initialArea));
  }

  @override
  void didUpdateWidget(covariant SplitArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.areas.length != widget.areas.length) {
      currentAreas.clear();
      currentAreas.addAll(widget.areas.map((e) => e.initialArea));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (currentAreas.length != widget.areas.length) {
      currentAreas.clear();
      currentAreas.addAll(widget.areas.map((e) => e.initialArea));
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isHorizontal = widget.axis == Axis.horizontal;
        final flexChildren = widget.children
            .mapIndexed(
              (index, child) => Expanded(
                flex: math.max(1, (currentAreas[index] * 1000).toInt()),
                child: child,
              ),
            )
            .toList()
            .addInBetweenIndexed(
              (index) => DragHandle(
                axis: widget.axis,
                onDrag: (delta) {
                  final totalSize = isHorizontal ? constraints.maxWidth : constraints.maxHeight;
                  if (totalSize <= 0) return;

                  final deltaPercent = delta / totalSize;

                  final areaIndex = index;
                  final nextAreaIndex = index + 1;

                  final area = widget.areas[areaIndex];
                  final nextArea = widget.areas[nextAreaIndex];

                  final currentVal = currentAreas[areaIndex];
                  final nextVal = currentAreas[nextAreaIndex];

                  double allowedDelta = 0.0;

                  if (deltaPercent > 0) {
                    final maxGrow = math.max(0.0, area.maxArea - currentVal);
                    final maxShrink = math.max(0.0, nextVal - nextArea.minArea);
                    final upper = math.min(maxGrow, maxShrink);
                    allowedDelta = deltaPercent.clamp(0.0, upper);
                  } else if (deltaPercent < 0) {
                    final maxShrink = math.max(0.0, currentVal - area.minArea);
                    final maxGrow = math.max(0.0, nextArea.maxArea - nextVal);
                    final lower = -math.min(maxShrink, maxGrow);
                    allowedDelta = deltaPercent.clamp(lower, 0.0);
                  }

                  if (allowedDelta != 0.0) {
                    setState(() {
                      currentAreas[areaIndex] += allowedDelta;
                      currentAreas[nextAreaIndex] -= allowedDelta;
                    });
                  }
                },
              ),
            );
        return isHorizontal ? Row(children: flexChildren) : Column(children: flexChildren);
      },
    );
  }
}

class DragHandle extends StatefulWidget {
  final Function(double delta)? onDrag;
  final Axis axis;
  const DragHandle({required this.onDrag, this.axis = Axis.horizontal, super.key});

  @override
  State<DragHandle> createState() => _DragHandleState();
}

class _DragHandleState extends State<DragHandle> {
  bool hover = false;
  bool dragging = false;
  @override
  Widget build(BuildContext context) {
    final duration = const Duration(milliseconds: 250);
    final thickness = 10.0;
    final isActive = hover || dragging;
    final isHorizontal = widget.axis == Axis.horizontal;
    return MouseRegion(
      cursor: isHorizontal ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: isHorizontal ? (_) => setState(() => dragging = true) : null,
        onHorizontalDragEnd: isHorizontal ? (_) => setState(() => dragging = false) : null,
        onHorizontalDragCancel: isHorizontal ? () => setState(() => dragging = false) : null,
        onHorizontalDragUpdate: isHorizontal ? (details) => widget.onDrag?.call(details.delta.dx) : null,
        onVerticalDragStart: !isHorizontal ? (_) => setState(() => dragging = true) : null,
        onVerticalDragEnd: !isHorizontal ? (_) => setState(() => dragging = false) : null,
        onVerticalDragCancel: !isHorizontal ? () => setState(() => dragging = false) : null,
        onVerticalDragUpdate: !isHorizontal ? (details) => widget.onDrag?.call(details.delta.dy) : null,
        child: AnimatedContainer(
          duration: duration,
          width: isHorizontal ? thickness * (isActive ? 0.8 : 0.65) : double.infinity,
          height: isHorizontal ? double.infinity : thickness * (isActive ? 0.8 : 0.65),
          color: Colors.transparent,
          child: Center(
            child: AnimatedContainer(
              duration: duration,
              width: isHorizontal ? thickness * 0.5 : 64,
              height: isHorizontal ? 64 : thickness * 0.5,
              decoration: BoxDecoration(
                color: (dragging ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface)
                    .withAlpha(isActive ? 255 : 0),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
