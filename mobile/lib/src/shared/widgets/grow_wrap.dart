import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A wrap whose children share each line's spare width, the way the
/// website's button rows do (`flex-wrap: wrap` with `flex: 1 1 auto`
/// children): every child starts at its own width, then each one on a line
/// gets an equal part of what that line has left.
class GrowWrap extends MultiChildRenderObjectWidget {
  const GrowWrap({
    super.key,
    this.spacing = 0,
    this.runSpacing = 0,
    super.children,
  });

  /// Space between children on a line.
  final double spacing;

  /// Space between lines.
  final double runSpacing;

  @override
  RenderGrowWrap createRenderObject(BuildContext context) =>
      RenderGrowWrap(spacing: spacing, runSpacing: runSpacing);

  @override
  void updateRenderObject(BuildContext context, RenderGrowWrap renderObject) {
    renderObject
      ..spacing = spacing
      ..runSpacing = runSpacing;
  }
}

class GrowWrapParentData extends ContainerBoxParentData<RenderBox> {}

class RenderGrowWrap extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, GrowWrapParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, GrowWrapParentData> {
  RenderGrowWrap({double spacing = 0, double runSpacing = 0}) {
    _spacing = spacing;
    _runSpacing = runSpacing;
  }

  double _spacing = 0;
  double get spacing => _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  double _runSpacing = 0;
  double get runSpacing => _runSpacing;
  set runSpacing(double value) {
    if (value == _runSpacing) return;
    _runSpacing = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! GrowWrapParentData) {
      child.parentData = GrowWrapParentData();
    }
  }

  /// Children grouped into lines by their own widths, each with the width
  /// it gets once its line's spare space is shared out.
  List<List<(RenderBox, double)>> _lines(double maxWidth) {
    final lines = <List<(RenderBox, double)>>[];
    var line = <(RenderBox, double)>[];
    var used = 0.0;
    void close() {
      if (line.isEmpty) return;
      final spare = maxWidth.isFinite
          ? math.max(0.0, (maxWidth - used) / line.length)
          : 0.0;
      lines.add([for (final (child, width) in line) (child, width + spare)]);
      line = [];
      used = 0;
    }

    var child = firstChild;
    while (child != null) {
      final width = math.min(
        child.getMaxIntrinsicWidth(double.infinity),
        maxWidth,
      );
      if (line.isNotEmpty && used + spacing + width > maxWidth) close();
      used = line.isEmpty ? width : used + spacing + width;
      line.add((child, width));
      child = childAfter(child);
    }
    close();
    return lines;
  }

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final lines = _lines(constraints.maxWidth);
    var y = 0.0;
    var widest = 0.0;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final sizes = <Size>[];
      for (final (child, width) in line) {
        final childConstraints = BoxConstraints.tightFor(width: width);
        if (dry) {
          sizes.add(child.getDryLayout(childConstraints));
        } else {
          child.layout(childConstraints, parentUsesSize: true);
          sizes.add(child.size);
        }
      }
      final lineHeight = sizes.fold(0.0, (h, s) => math.max(h, s.height));
      var x = 0.0;
      for (var j = 0; j < line.length; j++) {
        if (!dry) {
          final data = line[j].$1.parentData! as GrowWrapParentData;
          data.offset = Offset(x, y + (lineHeight - sizes[j].height) / 2);
        }
        x += sizes[j].width + (j < line.length - 1 ? spacing : 0);
      }
      widest = math.max(widest, x);
      y += lineHeight + (i < lines.length - 1 ? runSpacing : 0);
    }
    return constraints.constrain(
      Size(constraints.maxWidth.isFinite ? constraints.maxWidth : widest, y),
    );
  }

  @override
  void performLayout() {
    size = _layout(constraints, dry: false);
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _layout(constraints, dry: true);

  @override
  double computeMinIntrinsicWidth(double height) {
    var widest = 0.0;
    var child = firstChild;
    while (child != null) {
      widest = math.max(widest, child.getMinIntrinsicWidth(double.infinity));
      child = childAfter(child);
    }
    return widest;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var total = 0.0;
    var count = 0;
    var child = firstChild;
    while (child != null) {
      total += child.getMaxIntrinsicWidth(double.infinity);
      count++;
      child = childAfter(child);
    }
    return total + spacing * math.max(0, count - 1);
  }

  double _height(double width) {
    final lines = _lines(width);
    var total = 0.0;
    for (var i = 0; i < lines.length; i++) {
      var lineHeight = 0.0;
      for (final (child, childWidth) in lines[i]) {
        lineHeight = math.max(
          lineHeight,
          child.getMaxIntrinsicHeight(childWidth),
        );
      }
      total += lineHeight + (i < lines.length - 1 ? runSpacing : 0);
    }
    return total;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _height(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _height(width);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
