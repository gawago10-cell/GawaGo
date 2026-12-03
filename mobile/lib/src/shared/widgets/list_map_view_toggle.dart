import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';

/// List View / Map View switch. Shared so the worker's Find Jobs map and the
/// household's Matched Workers map are toggled the same way.
class ListMapViewToggle extends StatelessWidget {
  const ListMapViewToggle({
    super.key,
    required this.mapView,
    required this.onChanged,
    this.firstLabel = 'List View',
    this.secondLabel = 'Map View',
    this.expand = true,
    this.semanticsLabel,
  });

  /// True when the second option is the active one (the Map View, by default).
  final bool mapView;
  final ValueChanged<bool> onChanged;
  final String firstLabel;
  final String secondLabel;

  /// False sizes the toggle to its labels, like the website's, instead of
  /// stretching it across the screen.
  final bool expand;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    Widget option(String label, bool value) {
      final active = mapView == value;
      final tile = Semantics(
        button: true,
        selected: active,
        child: Material(
          color: active ? GawaGoColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => onChanged(value),
            child: Padding(
              padding: EdgeInsets.symmetric(
                vertical: 10,
                horizontal: expand ? 0 : 16,
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: active
                      ? GawaGoColors.onPrimary
                      : GawaGoColors.textMuted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: tile) : tile;
    }

    final toggle = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GawaGoColors.line),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [option(firstLabel, false), option(secondLabel, true)],
      ),
    );
    final labelled = semanticsLabel == null
        ? toggle
        : Semantics(container: true, label: semanticsLabel, child: toggle);
    return expand
        ? labelled
        : Align(alignment: Alignment.centerLeft, child: labelled);
  }
}
