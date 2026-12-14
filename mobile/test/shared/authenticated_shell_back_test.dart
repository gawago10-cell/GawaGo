import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/shared/widgets/authenticated_shell.dart';

/// The phone's back button closes the dashboard menu when it is open, and
/// only goes back once the menu is shut.
void main() {
  testWidgets('back closes an open menu before leaving the page', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AuthenticatedScaffold(
                      roleLabel: 'HOUSEHOLD',
                      mainDestinations: [
                        GawaGoDrawerDestination(
                          icon: Icons.dashboard_outlined,
                          label: 'Dashboard',
                          selected: true,
                          onTap: () {},
                        ),
                      ],
                      accountDestinations: const [],
                      onLogout: () {},
                      child: const Text('Dashboard body'),
                    ),
                  ),
                ),
                child: const Text('Open dashboard'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open dashboard'));
    await tester.pumpAndSettle();

    double menuLeft() => tester.getTopLeft(find.text('Dashboard')).dx;

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(menuLeft(), greaterThanOrEqualTo(0));

    // First back: the menu shuts and the page stays.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(menuLeft(), lessThan(0));
    expect(find.text('Dashboard body'), findsOneWidget);

    // Second back: now the page goes.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Dashboard body'), findsNothing);
    expect(find.text('Open dashboard'), findsOneWidget);
  });
}
