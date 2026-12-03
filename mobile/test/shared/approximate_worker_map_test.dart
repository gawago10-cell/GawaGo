import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/shared/widgets/list_map_view_toggle.dart';
import 'package:gawago_mobile/src/shared/widgets/location_route_map.dart';
import 'package:latlong2/latlong.dart';

void main() {
  testWidgets('an approximate worker pin shows the distance and no digits', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LocationRouteMap(
              start: LatLng(13.9812, 121.5643),
              end: LatLng(13.9622, 121.5632),
              startLabel: 'Worker',
              endLabel: 'Job',
              showMapTiles: false,
              approximateStart: true,
              headline: '2.1 km away',
            ),
          ),
        ),
      ),
    );
    expect(find.text('2.1 km away'), findsOneWidget);
    await tester.tap(find.text('Location details'));
    await tester.pumpAndSettle();
    expect(find.textContaining('general area'), findsOneWidget);
    expect(find.textContaining('Worker coordinates'), findsNothing);
    expect(find.textContaining('Job coordinates'), findsOneWidget);
  });

  testWidgets('the ranking toggle reports which side was tapped', (
    tester,
  ) async {
    bool? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListMapViewToggle(
            mapView: false,
            firstLabel: 'AI match',
            secondLabel: 'Smart Matching',
            expand: false,
            onChanged: (value) => picked = value,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Smart Matching'));
    expect(picked, isTrue);
  });
}
