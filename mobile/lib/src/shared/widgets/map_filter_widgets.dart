import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';

/// Search radius dropdown on a map. On the household's matched-workers map it
/// sets the job's radius, a hard boundary for matching (AGENTS.md I.B), so
/// changing it brings new pins in. On the worker's Find Jobs map it only
/// narrows what that worker sees.
class MapRadiusDropdown extends StatelessWidget {
  const MapRadiusDropdown({
    super.key,
    required this.radius,
    required this.saving,
    required this.onChanged,
    this.enabled = true,
    this.disabledTooltip,
  });

  static const options = <List<String>>[
    ['1km', '1 km'],
    ['2km', '2 km'],
    ['5km', '5 km'],
    ['10km', '10 km'],
    ['unlimited', 'All'],
  ];

  final String radius;
  final bool saving;
  final ValueChanged<String> onChanged;

  /// False greys the dropdown out (the worker's map before they have pinned a
  /// location); [disabledTooltip] then says why.
  final bool enabled;
  final String? disabledTooltip;

  @override
  Widget build(BuildContext context) {
    final current = options.firstWhere(
      (option) => option[0] == radius,
      orElse: () => options.first,
    );
    return PopupMenuButton<String>(
      enabled: enabled && !saving,
      color: GawaGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: GawaGoColors.lineStrong),
      ),
      // Also what a screen reader says: the one label, with the current value.
      tooltip: enabled
          ? 'Search radius, ${current[1]}'
          : (disabledTooltip ?? 'Search radius, ${current[1]}'),
      initialValue: radius,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem<String>(
            value: option[0],
            child: Text(
              option[1],
              style: TextStyle(
                color: GawaGoColors.ink,
                fontWeight: option[0] == radius
                    ? FontWeight.w800
                    : FontWeight.w500,
              ),
            ),
          ),
      ],
      child: ExcludeSemantics(
        child: Opacity(
          opacity: enabled ? 1 : 0.55,
          child: Material(
            color: GawaGoColors.surface,
            shape: const StadiumBorder(
              side: BorderSide(color: GawaGoColors.lineStrong),
            ),
            elevation: 2,
            shadowColor: const Color(0x331F2A19),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    saving ? 'Updating…' : 'Search radius',
                    style: const TextStyle(
                      color: GawaGoColors.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    current[1],
                    style: const TextStyle(
                      color: GawaGoColors.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const Icon(
                    Icons.arrow_drop_down,
                    size: 18,
                    color: GawaGoColors.ink,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The kilometres a radius choice allows ('5km' -> 5), or null for 'unlimited'.
double? radiusLimitKm(String radius) {
  final match = RegExp(r'^(\d+(?:\.\d+)?)km$').firstMatch(radius);
  return match == null ? null : double.parse(match.group(1)!);
}

/// A Match / Non-match toggle over the map: a coloured dot, the word and how
/// many workers it covers. Off, it reads as a plain outlined pill.
class MapFilterChip extends StatelessWidget {
  const MapFilterChip({
    super.key,
    required this.label,
    required this.count,
    required this.color,
    required this.on,
    required this.onPressed,
  });

  final String label;
  final int count;
  final Color color;
  final bool on;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: on,
      label: '$label, $count',
      onTap: onPressed,
      child: ExcludeSemantics(
        child: Material(
          color: on ? color.withValues(alpha: 0.18) : GawaGoColors.surface,
          shape: StadiumBorder(
            side: BorderSide(color: on ? color : GawaGoColors.lineStrong),
          ),
          elevation: 2,
          shadowColor: const Color(0x331F2A19),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: on ? color : GawaGoColors.lineStrong,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: on ? GawaGoColors.ink : GawaGoColors.textMuted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$count',
                    style: const TextStyle(
                      color: GawaGoColors.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
