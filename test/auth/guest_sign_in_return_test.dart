import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:odyssey/src/common/theme/app_theme.dart';
import 'package:odyssey/src/core/router/app_router.dart';
import 'package:odyssey/src/features/auth/presentation/providers/auth_provider.dart';
import 'package:odyssey/src/features/auth/presentation/screens/login_screen.dart';
import 'package:odyssey/src/features/auth/presentation/screens/register_screen.dart';
import 'package:odyssey/src/features/trips/data/models/trip_model.dart';

class _FakeAuth extends Auth {
  @override
  AuthState build() => const AuthState(
    isGuest: true,
    hasSeenIntro: true,
    hasAcceptedTerms: true,
  );

  @override
  Future<bool> signInWithGoogle() async {
    state = state.copyWith(isGuest: false, isAuthenticated: true);
    return false;
  }
}

const _trip = TripModel(
  id: 'trip-1',
  userId: '',
  title: 'Rome',
  startDate: '2026-12-18',
  endDate: '2026-12-20',
  status: 'completed',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
);

/// A guest who made an account from inside a trip was left on the sign-up form
/// as if nothing had happened, with a crashed trip page behind it.
void main() {
  for (final (name, route) in [
    ('register', AppRoutes.register),
    ('login', AppRoutes.login),
  ]) {
    testWidgets('signing in from $name goes back to the trip', (tester) async {
      tester.view.physicalSize = const Size(1170, 3600);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [authProvider.overrideWith(_FakeAuth.new)],
      );
      addTearDown(container.dispose);
      final authChanged = ValueNotifier(0);
      addTearDown(authChanged.dispose);
      container.listen(authProvider, (_, _) => authChanged.value++);

      final router = GoRouter(
        initialLocation: AppRoutes.home,
        refreshListenable: authChanged,
        redirect: (_, state) => resolveAuthRedirect(
          container.read(authProvider),
          state.matchedLocation,
        ),
        routes: [
          GoRoute(
            path: AppRoutes.home,
            builder: (_, _) => const Text('home'),
          ),
          GoRoute(
            path: '${AppRoutes.tripDetail}/:id',
            builder: (_, state) =>
                Text('trip ${tripFromExtra(state.extra)?.title}'),
          ),
          GoRoute(
            path: AppRoutes.register,
            builder: (_, _) => RegisterScreen(onLoginTap: () {}),
          ),
          GoRoute(
            path: AppRoutes.login,
            builder: (_, _) => LoginScreen(onRegisterTap: () {}),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      router.push('${AppRoutes.tripDetail}/trip-1', extra: _trip);
      await tester.pumpAndSettle();
      router.push(route);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Google'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('trip Rome'), findsOneWidget);
      expect(find.text('Google'), findsNothing);
    });
  }

  test('a trip survives being saved as JSON, and rubbish is no trip', () {
    expect(tripFromExtra(_trip), _trip);
    expect(tripFromExtra(_trip.toJson())?.id, 'trip-1');
    expect(tripFromExtra({'nonsense': 1}), isNull);
    expect(tripFromExtra(null), isNull);
  });
}
