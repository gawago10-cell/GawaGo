import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/gawago_colors.dart';
import '../../../shared/utils/map_tile_guard.dart';
import '../../../shared/widgets/authenticated_shell.dart';
import '../data/household_models.dart';

const _tayabasCenter = LatLng(14.0269, 121.5926);
const _defaultZoom = 13.0;
const _otherPinColor = GawaGoColors.otherSkill;

/// Workers that share one ~1 km map cell. The backend snaps worker homes to
/// that grid, so several candidates often land on the same spot -- especially
/// on a 1 km job radius; one pin per spot keeps every worker reachable.
class WorkerMapArea {
  WorkerMapArea(this.point);

  final LatLng point;
  final List<RecommendedWorker> workers = [];

  String get key => '${point.latitude},${point.longitude}';
}

/// Groups [workers] by their approximate coordinates. Workers without any go
/// to [unmapped] so the screen can say they only appear in the list.
({List<WorkerMapArea> areas, List<RecommendedWorker> unmapped})
groupWorkersByMapArea(List<RecommendedWorker> workers) {
  final areas = <String, WorkerMapArea>{};
  final unmapped = <RecommendedWorker>[];
  for (final worker in workers) {
    final lat = worker.approximateLatitude;
    final lng = worker.approximateLongitude;
    if (lat == null || lng == null) {
      unmapped.add(worker);
      continue;
    }
    final area = areas.putIfAbsent(
      '$lat,$lng',
      () => WorkerMapArea(LatLng(lat, lng)),
    );
    area.workers.add(worker);
  }
  return (areas: areas.values.toList(), unmapped: unmapped);
}

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'[\s_-]+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'W';
  if (parts.length == 1) {
    final single = parts.first;
    return (single.length == 1 ? single : single.substring(0, 2)).toUpperCase();
  }
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

/// Matched Workers "Map View": every matched worker pinned at their
/// approximate area around the job site. Tapping a pin lists the workers
/// available there with the same View Profile / Send Request actions as the
/// list.
class HouseholdWorkersMap extends StatefulWidget {
  const HouseholdWorkersMap({
    super.key,
    required this.workers,
    required this.onViewProfile,
    required this.onHire,
    this.requestBlockedLabel,
    this.jobLatitude,
    this.jobLongitude,
    this.radius,
    this.onRadiusChange,
    this.radiusSaving = false,
  });

  final List<RecommendedWorker> workers;
  final ValueChanged<RecommendedWorker> onViewProfile;
  final ValueChanged<RecommendedWorker> onHire;

  /// The job's search radius ('1km'...'unlimited'), chosen on this map
  /// rather than in the Edit Job form, like the website. Null leaves the
  /// rail out.
  final String? radius;
  final ValueChanged<String>? onRadiusChange;
  final bool radiusSaving;

  /// Why a worker can't be asked, as the button label; null when they can.
  final String? Function(RecommendedWorker worker)? requestBlockedLabel;

  /// The household owns this job, so its site is their own address -- pinned
  /// exactly, unlike the candidates around it.
  final double? jobLatitude;
  final double? jobLongitude;

  @override
  State<HouseholdWorkersMap> createState() => _HouseholdWorkersMapState();
}

class _HouseholdWorkersMapState extends State<HouseholdWorkersMap> {
  final _controller = MapController();
  String? _selectedKey;

  // Match / Non-match toggles over the map. They filter the pins only; the
  // list under the map still shows everyone in range. At least one stays on.
  bool _showMatch = true;
  bool _showOther = true;

  void _toggleMatch() {
    if (_showMatch && !_showOther) return;
    setState(() {
      _showMatch = !_showMatch;
      _selectedKey = null;
    });
  }

  void _toggleOther() {
    if (_showOther && !_showMatch) return;
    setState(() {
      _showOther = !_showOther;
      _selectedKey = null;
    });
  }

  LatLng? get _jobPoint =>
      widget.jobLatitude == null || widget.jobLongitude == null
      ? null
      : LatLng(widget.jobLatitude!, widget.jobLongitude!);

  void _showAll(List<WorkerMapArea> areas) {
    final points = [...areas.map((area) => area.point), ?_jobPoint];
    if (points.isEmpty) return;
    if (points.length == 1) {
      _controller.move(points.first, _defaultZoom);
      return;
    }
    _controller.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        // Clear of the toggles and buttons along the top (two lines on a
        // phone), so a far-off worker's pin isn't hidden behind them.
        padding: const EdgeInsets.fromLTRB(48, 104, 48, 48),
        maxZoom: 15,
      ),
    );
  }

  void _recenter() =>
      _controller.move(_jobPoint ?? _tayabasCenter, _defaultZoom);

  @override
  Widget build(BuildContext context) {
    final matchCount = widget.workers.where((w) => w.matchesSkill).length;
    final otherCount = widget.workers.length - matchCount;
    final shown = widget.workers
        .where((w) => w.matchesSkill ? _showMatch : _showOther)
        .toList();
    final grouped = groupWorkersByMapArea(shown);
    final areas = grouped.areas;
    WorkerMapArea? selected;
    for (final area in areas) {
      if (area.key == _selectedKey) selected = area;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _controller,
                  options: MapOptions(
                    initialCenter: _jobPoint ?? _tayabasCenter,
                    initialZoom: _defaultZoom,
                    onTap: (_, _) => setState(() => _selectedKey = null),
                  ),
                  children: [
                    if (shouldLoadMapTiles) osmTileLayer(),
                    MarkerLayer(
                      markers: [
                        if (_jobPoint != null)
                          Marker(
                            point: _jobPoint!,
                            width: 46,
                            height: 24,
                            child: const _JobSiteMarker(),
                          ),
                        for (final area in areas)
                          Marker(
                            point: area.point,
                            width: 48,
                            height: 48,
                            alignment: Alignment.topCenter,
                            child: _WorkerPin(
                              area: area,
                              matches: area.workers.any(
                                (worker) => worker.matchesSkill,
                              ),
                              selected: area.key == _selectedKey,
                              onTap: () => setState(
                                () => _selectedKey = _selectedKey == area.key
                                    ? null
                                    : area.key,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (shouldLoadMapTiles) osmAttribution(),
                  ],
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  right: 10,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        children: [
                          _MapFilterChip(
                            label: 'Match',
                            count: matchCount,
                            color: GawaGoColors.primary,
                            on: _showMatch,
                            onPressed: _toggleMatch,
                          ),
                          _MapFilterChip(
                            label: 'Non-match',
                            count: otherCount,
                            color: _otherPinColor,
                            on: _showOther,
                            onPressed: _toggleOther,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (widget.onRadiusChange != null)
                            _RadiusDropdown(
                              radius: widget.radius ?? '1km',
                              saving: widget.radiusSaving,
                              onChanged: widget.onRadiusChange!,
                            ),
                          _MapControl(
                            label: 'Show all workers',
                            onPressed: () => _showAll(areas),
                          ),
                          _MapControl(
                            label: _jobPoint == null
                                ? 'Tayabas City'
                                : 'My job site',
                            onPressed: _recenter,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (selected != null)
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
                    child: _AreaPanel(
                      area: selected,
                      onViewProfile: widget.onViewProfile,
                      onHire: widget.onHire,
                      requestBlockedLabel: widget.requestBlockedLabel,
                      onClose: () => setState(() => _selectedKey = null),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        _MapLegend(
          showJob: _jobPoint != null,
          unmappedCount: grouped.unmapped.length,
        ),
      ],
    );
  }
}

/// Search radius dropdown on the map. A job's radius is a hard boundary for
/// matching (AGENTS.md I.B), so changing it here is what brings new pins in --
/// the household sees the result immediately.
class _RadiusDropdown extends StatelessWidget {
  const _RadiusDropdown({
    required this.radius,
    required this.saving,
    required this.onChanged,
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

  @override
  Widget build(BuildContext context) {
    final current = options.firstWhere(
      (option) => option[0] == radius,
      orElse: () => options.first,
    );
    return PopupMenuButton<String>(
      enabled: !saving,
      color: GawaGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: GawaGoColors.lineStrong),
      ),
      // Also what a screen reader says: the one label, with the current value.
      tooltip: 'Search radius, ${current[1]}',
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
    );
  }
}

/// A Match / Non-match toggle over the map: a coloured dot, the word and how
/// many workers it covers. Off, it reads as a plain outlined pill.
class _MapFilterChip extends StatelessWidget {
  const _MapFilterChip({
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

class _WorkerPin extends StatelessWidget {
  const _WorkerPin({
    required this.area,
    required this.matches,
    required this.selected,
    required this.onTap,
  });

  final WorkerMapArea area;
  final bool matches;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = area.workers.length == 1
        ? _initials(area.workers.first.displayName)
        : '${area.workers.length}';
    final names = area.workers
        .map((worker) => worker.displayName)
        .toSet()
        .join(', ');
    return Semantics(
      button: true,
      label:
          '${area.workers.length} worker${area.workers.length == 1 ? '' : 's'} '
          'in this area: $names',
      child: GestureDetector(
        onTap: onTap,
        child: Center(
          child: AnimatedScale(
            scale: selected ? 1.15 : 1,
            duration: const Duration(milliseconds: 120),
            child: Transform.rotate(
              angle: -math.pi / 4,
              child: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: matches ? GawaGoColors.primary : _otherPinColor,
                  border: Border.all(
                    color: selected ? GawaGoColors.ink : GawaGoColors.surface,
                    width: 2.5,
                  ),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(19),
                    topRight: Radius.circular(19),
                    bottomRight: Radius.circular(19),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x4D1F2A19),
                      blurRadius: 10,
                      offset: Offset(0, 5),
                    ),
                  ],
                ),
                child: Transform.rotate(
                  angle: math.pi / 4,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontFamily: GawaGoColors.fontHeading,
                      color: matches
                          ? GawaGoColors.onPrimary
                          : GawaGoColors.onOtherSkill,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _JobSiteMarker extends StatelessWidget {
  const _JobSiteMarker();

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: GawaGoColors.sidebar,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GawaGoColors.surface, width: 2),
      ),
      child: const Text(
        'Job',
        style: TextStyle(
          color: GawaGoColors.cream,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _MapControl extends StatelessWidget {
  const _MapControl({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: GawaGoColors.surface,
      shape: const StadiumBorder(
        side: BorderSide(color: GawaGoColors.lineStrong),
      ),
      elevation: 2,
      shadowColor: const Color(0x331F2A19),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _AreaPanel extends StatelessWidget {
  const _AreaPanel({
    required this.area,
    required this.onViewProfile,
    required this.onHire,
    required this.onClose,
    this.requestBlockedLabel,
  });

  final WorkerMapArea area;
  final ValueChanged<RecommendedWorker> onViewProfile;
  final ValueChanged<RecommendedWorker> onHire;
  final VoidCallback onClose;
  final String? Function(RecommendedWorker worker)? requestBlockedLabel;

  @override
  Widget build(BuildContext context) {
    final count = area.workers.length;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.42,
      ),
      child: Material(
        color: GawaGoColors.surface,
        elevation: 10,
        shadowColor: const Color(0x521F2A19),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: GawaGoColors.sidebar,
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      count == 1
                          ? '1 worker in this area'
                          : '$count workers in this area',
                      style: const TextStyle(
                        fontFamily: GawaGoColors.fontHeading,
                        color: GawaGoColors.cream,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: onClose,
                    icon: const Icon(Icons.close, color: GawaGoColors.cream),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: count,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: GawaGoColors.line),
                itemBuilder: (context, index) {
                  final worker = area.workers[index];
                  return _AreaWorkerTile(
                    worker: worker,
                    onViewProfile: () => onViewProfile(worker),
                    onHire: () => onHire(worker),
                    blockedLabel: requestBlockedLabel?.call(worker),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AreaWorkerTile extends StatelessWidget {
  const _AreaWorkerTile({
    required this.worker,
    required this.onViewProfile,
    required this.onHire,
    this.blockedLabel,
  });

  final RecommendedWorker worker;
  final VoidCallback onViewProfile;
  final VoidCallback onHire;
  final String? blockedLabel;

  @override
  Widget build(BuildContext context) {
    final verified = worker.verificationStatus.toLowerCase() == 'verified';
    final matches = worker.matchesSkill;
    final meta = [
      if (worker.ratingLabel.isNotEmpty) worker.ratingLabel,
      if (worker.locationLabel.isNotEmpty)
        worker.locationLabel.split(',').first,
      if (worker.distanceLabel.isNotEmpty) worker.distanceLabel,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: GawaGoColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _initials(worker.displayName),
                  style: const TextStyle(
                    fontFamily: GawaGoColors.fontHeading,
                    color: GawaGoColors.onPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      worker.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: GawaGoColors.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      verified ? '✓ Verified worker' : 'Unverified worker',
                      style: const TextStyle(
                        color: GawaGoColors.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: matches
                      ? const Color(0x249EBF5E)
                      : GawaGoColors.otherSkillTint,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: matches
                        ? GawaGoColors.leafLine
                        : GawaGoColors.otherSkillLine,
                    width: 1.5,
                  ),
                ),
                child: Text(
                  matches ? 'Matches Skills' : 'Different skill',
                  style: TextStyle(
                    color: matches
                        ? GawaGoColors.leafDeep
                        : GawaGoColors.otherSkillText,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  worker.skills.isEmpty
                      ? 'No skills listed'
                      : worker.skills.take(2).join(', '),
                  style: gawagoHeading(fontSize: 16),
                ),
              ),
              if (worker.workerRate.isNotEmpty)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '₱${worker.workerRate}',
                        style: const TextStyle(
                          fontFamily: GawaGoColors.fontHeading,
                          color: GawaGoColors.leafDeep,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        // Hourly rates read as daily (mobile household
                        // audit, 2026-11-23).
                        text: worker.workerRateLabel.contains('hour')
                            ? '/hr'
                            : '/day',
                        style: const TextStyle(
                          color: GawaGoColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            meta,
            style: const TextStyle(
              color: GawaGoColors.textMuted,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onViewProfile,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: GawaGoColors.ink,
                    side: const BorderSide(
                      color: GawaGoColors.lineStrong,
                      width: 1.5,
                    ),
                  ),
                  child: const Text('View Profile'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: blockedLabel == null ? onHire : null,
                  child: Text(blockedLabel ?? 'Send Request'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MapLegend extends StatelessWidget {
  const _MapLegend({required this.showJob, required this.unmappedCount});

  final bool showJob;
  final int unmappedCount;

  @override
  Widget build(BuildContext context) {
    Widget dot(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label),
      ],
    );
    return DefaultTextStyle.merge(
      style: const TextStyle(
        color: GawaGoColors.textMuted,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              dot(GawaGoColors.primary, "Matches the job's skill"),
              dot(_otherPinColor, 'Available, different skill'),
              if (showJob) dot(GawaGoColors.sidebar, 'Your job site'),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Pins mark the general area (about 1 km) to keep the map '
            'readable. Once a worker applies, their applicant card shows '
            'their exact location and route.',
            style: TextStyle(fontWeight: FontWeight.w500),
          ),
          if (unmappedCount > 0)
            Text(
              unmappedCount == 1
                  ? '1 worker has no map location yet and appears only in List View.'
                  : '$unmappedCount workers have no map location yet and appear '
                        'only in List View.',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
        ],
      ),
    );
  }
}
