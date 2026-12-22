import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/analytics_provider.dart';
import '../services/logger_service.dart';
import '../../features/ads/presentation/observers/interstitial_route_observer.dart';
import '../../features/ads/presentation/providers/ads_providers.dart';
import '../../features/auth/presentation/screens/intro_screen.dart';
import '../../features/auth/presentation/screens/legal_agreement_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/onboarding_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/trips/presentation/screens/trips_dashboard_screen.dart';
import '../../features/trips/presentation/screens/trip_form_screen.dart';
import '../../features/trips/presentation/screens/trip_detail_screen.dart';
import '../../features/trips/data/models/trip_model.dart';
import '../../features/sharing/presentation/screens/shared_trips_screen.dart';
import '../../features/sharing/presentation/screens/manage_shares_screen.dart';
import '../../features/sharing/presentation/screens/accept_invite_screen.dart';
import '../../features/templates/presentation/screens/template_gallery_screen.dart';
import '../../features/achievements/presentation/screens/achievements_screen.dart';
import '../../features/statistics/presentation/screens/statistics_dashboard_screen.dart';
import '../../features/statistics/presentation/screens/year_in_review_screen.dart';
import '../../features/map/presentation/screens/world_map_screen.dart';
import '../../features/notifications/presentation/screens/notification_history_screen.dart';
import '../../features/notifications/presentation/screens/notification_settings_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../../features/subscription/presentation/screens/subscription_screen.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/home/presentation/screens/home_screen.dart';
import 'app_shell.dart';
import 'screen_tracker.dart';

/// Route paths
class AppRoutes {
  static const String splash = '/splash';
  static const String intro = '/intro';
  static const String legalAgreement = '/legal';
  static const String login = '/login';
  static const String register = '/register';
  static const String onboarding = '/onboarding';
  static const String home = '/';
  static const String trips = '/trips';
  static const String createTrip = '/create-trip';
  static const String editTrip = '/edit-trip';
  static const String tripDetail = '/trips';
  static const String sharedTrips = '/shared';
  static const String manageShares = '/shares';
  static const String acceptInvite = '/invite';
  static const String templates = '/templates';
  static const String achievements = '/achievements';
  static const String statistics = '/statistics';
  static const String worldMap = '/map';
  static const String notifications = '/notifications';
  static const String notificationSettings = '/notification-settings';
  static const String settings = '/settings';
  static const String subscription = '/subscription';
}

/// Listenable that notifies GoRouter when auth state changes
/// This triggers redirect re-evaluation without rebuilding the entire router
class AuthChangeNotifier extends ChangeNotifier {
  AuthChangeNotifier(this._ref) {
    _subscription = _ref.listen(authProvider, (previous, next) {
      // Only notify if relevant auth fields changed
      if (previous?.isAuthenticated != next.isAuthenticated ||
          previous?.isLoading != next.isLoading ||
          previous?.isGuest != next.isGuest ||
          previous?.hasSeenIntro != next.hasSeenIntro ||
          previous?.hasAcceptedTerms != next.hasAcceptedTerms ||
          previous?.needsOnboarding != next.needsOnboarding) {
        notifyListeners();
      }
    });
  }

  final Ref _ref;
  ProviderSubscription<AuthState>? _subscription;

  @override
  void dispose() {
    _subscription?.close();
    super.dispose();
  }
}

/// Where the user lands once the sign-in gates are cleared.
///
/// The intro offers two ways in, but the legal gate sits between the button and
/// its destination, and a redirect carries no intent — `go('/register')` is
/// swallowed by the terms rule, and what comes out the far side is the default,
/// `/login`. So the choice is parked here on the way in and spent on the way
/// out. It is deliberately not persisted: it only means anything inside the one
/// run in which the button was pressed.
String? _pendingAuthDestination;

/// Records which way in the user chose on the intro. See
/// [_pendingAuthDestination].
void setPendingAuthDestination(String route) {
  _pendingAuthDestination = route;
  _pendingGuestStart = false;
}

/// Whether 'Start planning' on the intro is waiting for the legal gate.
///
/// The same problem as [_pendingAuthDestination], with a different answer on
/// the far side: guest mode is not a route but a state change, and the router
/// cannot start it. The legal screen spends this when terms are accepted,
/// asking the guest warning and starting guest mode before the acceptance
/// itself lands, so the redirect that follows already sees a guest and goes
/// to onboarding rather than to the sign-in screen. Not persisted, for the
/// same reason.
bool _pendingGuestStart = false;

/// Records that the user chose to start without an account on the intro. See
/// [_pendingGuestStart].
void setPendingGuestStart() {
  _pendingGuestStart = true;
  _pendingAuthDestination = null;
}

/// Spends the intro's guest choice: true once, if one is waiting.
bool takePendingGuestStart() {
  final pending = _pendingGuestStart;
  _pendingGuestStart = false;
  return pending;
}

/// GoRouter provider - creates router once, uses refreshListenable for auth changes
final routerProvider = Provider<GoRouter>((ref) {
  // Create a notifier that listens to auth changes and triggers router refresh
  final authNotifier = AuthChangeNotifier(ref);
  ref.onDispose(() => authNotifier.dispose());

  final screenTracker = ScreenTracker(ref.read(analyticsServiceProvider));

  final router = GoRouter(
    debugLogDiagnostics: true,
    initialLocation: AppRoutes.splash,
    refreshListenable: authNotifier,
    observers: [
      screenTracker.observer,
      // Surfaces an interstitial ad on every Nth navigation (free users only;
      // the manager itself enforces cadence, cooldown and premium gating).
      InterstitialRouteObserver(
        () => ref.read(interstitialAdManagerProvider).onNavigation(),
      ),
    ],
    redirect: (context, state) =>
        resolveAuthRedirect(ref.read(authProvider), state.matchedLocation),
    routes: [
      // --- Full-screen routes, outside the tab shell -------------------
      // Auth, onboarding and anything that takes over the screen. These have
      // their own back affordance and deliberately hide the floating nav.
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.intro,
        builder: (context, state) => const IntroScreen(),
      ),
      GoRoute(
        path: AppRoutes.legalAgreement,
        builder: (context, state) => const LegalAgreementScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => LoginScreen(
          onRegisterTap: () => context.go(AppRoutes.register),
        ),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (context, state) => RegisterScreen(
          onLoginTap: () => context.go(AppRoutes.login),
        ),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.createTrip,
        builder: (context, state) => const TripFormScreen(),
      ),
      GoRoute(
        path: '${AppRoutes.editTrip}/:id',
        builder: (context, state) => const TripFormScreen(),
      ),
      GoRoute(
        path: '${AppRoutes.acceptInvite}/:code',
        builder: (context, state) {
          final code = state.pathParameters['code']!;
          return AcceptInviteScreen(inviteCode: code);
        },
      ),
      GoRoute(
        path: '${AppRoutes.tripDetail}/:id',
        builder: (context, state) {
          final tripId = state.pathParameters['id']!;
          final trip = tripFromExtra(state.extra);
          return TripDetailScreen(tripId: tripId, initialTrip: trip);
        },
        routes: [
          GoRoute(
            path: 'shares',
            builder: (context, state) {
              final tripId = state.pathParameters['id']!;
              final tripTitle = state.uri.queryParameters['title'] ?? 'Trip';
              return ManageSharesScreen(
                tripId: tripId,
                tripTitle: tripTitle,
              );
            },
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.sharedTrips,
        builder: (context, state) => const SharedTripsScreen(),
      ),
      GoRoute(
        path: AppRoutes.templates,
        builder: (context, state) => const TemplateGalleryScreen(),
      ),
      GoRoute(
        path: AppRoutes.achievements,
        builder: (context, state) => const AchievementsScreen(),
      ),
      GoRoute(
        path: AppRoutes.statistics,
        builder: (context, state) => const StatisticsDashboardScreen(),
        routes: [
          GoRoute(
            path: 'year-review',
            builder: (context, state) => const YearInReviewScreen(),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.notifications,
        builder: (context, state) => const NotificationHistoryScreen(),
      ),
      GoRoute(
        path: AppRoutes.notificationSettings,
        builder: (context, state) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.subscription,
        builder: (context, state) => const SubscriptionScreen(),
      ),

      // --- The tab shell -----------------------------------------------
      // Four branches, each with its own navigator, so switching tabs keeps
      // whatever the user had pushed on the one they left.
      StatefulShellRoute(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        // The indexed stack this builds by hand is what
        // StatefulShellRoute.indexedStack would have built, plus a hero gate.
        //
        // Every branch stays alive and mounted, and Flutter collects heroes
        // from nested navigators whose route is current - which all four
        // branches' are. Home and Trips list the same trips under the same
        // hero tags, and two heroes sharing one tag in a subtree is a hard
        // error. Only the branch on screen may offer them.
        navigatorContainerBuilder: (context, navigationShell, children) =>
            IndexedStack(
              index: navigationShell.currentIndex,
              children: [
                for (var i = 0; i < children.length; i++)
                  HeroMode(
                    enabled: i == navigationShell.currentIndex,
                    child: children[i],
                  ),
              ],
            ),
        branches: [
          // Home — the dashboard: next trip, quick filters, recent trips.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),

          // Trips — the full list. Trip detail is deliberately *not* nested
          // here: the design draws it full screen with its own back button,
          // and keeping it in the shell put the floating nav over its content
          // while leaving whichever tab launched it lit.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.trips,
                builder: (context, state) => const TripsDashboardScreen(),
              ),
            ],
          ),

          // Map — geotagged memories on the world map.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.worldMap,
                builder: (context, state) => const WorldMapScreen(),
              ),
            ],
          ),

          // You — profile, appearance, preferences.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (context, state) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  screenTracker.attach(router);
  ref.onDispose(screenTracker.detach);

  return router;
});

/// The trip a route was opened with, if it still has one.
///
/// When auth state changes the router rebuilds the open pages from their saved
/// form, which is JSON: the trip comes back as a map. Casting it crashed the
/// trip page behind a guest who had just signed in. The page reloads the trip
/// by id anyway, so null is a fine answer.
TripModel? tripFromExtra(Object? extra) {
  if (extra is TripModel) return extra;
  if (extra is! Map<String, dynamic>) return null;
  try {
    return TripModel.fromJson(extra);
  } catch (_) {
    return null;
  }
}

/// The sign-in gates, in order: splash, intro, legal, onboarding, then the app.
///
/// Returns where [currentLocation] should go instead, or null to stay. Pulled
/// out of the router so the gate order can be tested without building every
/// screen. The router reads auth state rather than watching it; it
/// re-evaluates this through refreshListenable.
String? resolveAuthRedirect(AuthState authState, String currentLocation) {
  final isAuthenticated = authState.isAuthenticated;
  final isGuest = authState.isGuest;
  final isLoading = authState.isLoading;
  final hasSeenIntro = authState.hasSeenIntro;
  final hasAcceptedTerms = authState.hasAcceptedTerms;
  final needsOnboarding = authState.needsOnboarding;

  final isOnSplash = currentLocation == AppRoutes.splash;
  final isOnIntro = currentLocation == AppRoutes.intro;
  final isOnLegalAgreement = currentLocation == AppRoutes.legalAgreement;
  final isOnLogin = currentLocation == AppRoutes.login;
  final isOnRegister = currentLocation == AppRoutes.register;
  final isOnOnboarding = currentLocation == AppRoutes.onboarding;
  final isOnAuthScreen = isOnLogin || isOnRegister;

  // Show splash only during initial auth check (isLoading + not yet authenticated)
  // Don't redirect to splash during logout (isLoading + still authenticated)
  if (isLoading && !isAuthenticated && !isOnSplash && !isOnAuthScreen && !isOnIntro && !isOnLegalAgreement) {
    return AppRoutes.splash;
  }

  // Show intro for first-time users (before authentication)
  if (!isLoading && !hasSeenIntro && !isOnIntro) {
    AppLogger.navigation('Redirecting to intro (first-time user)');
    return AppRoutes.intro;
  }

  // Show legal agreement if intro seen but terms not accepted
  if (!isLoading && hasSeenIntro && !hasAcceptedTerms && !isOnLegalAgreement) {
    AppLogger.navigation('Redirecting to legal agreement (terms not accepted)');
    return AppRoutes.legalAgreement;
  }

  // Redirect to post-auth onboarding if user just registered/logged in.
  // Gated on hasAcceptedTerms so the legal screen always outranks onboarding:
  // without it, an authenticated user with stale terms bounces between /legal
  // (which this rule leaves) and /onboarding (which the legal rule leaves).
  if ((isAuthenticated || isGuest) && needsOnboarding && hasSeenIntro && hasAcceptedTerms && !isOnOnboarding) {
    AppLogger.navigation('Redirecting to onboarding (new user)');
    return AppRoutes.onboarding;
  }

  // Redirect to home if authenticated and onboarding complete
  // Don't redirect during loading (e.g., logout in progress)
  // The gate screens rank above home: intro, then legal, then onboarding. Each
  // condition below leaves a screen only once that screen's job is done -
  // hasSeenIntro for the intro, hasAcceptedTerms for the legal agreement.
  // Without them the two rules fight: this one sends the user home, the rule
  // above sends them straight back.
  //
  // Stale terms surface it on a legal version bump. The intro case surfaces on
  // reinstall: the Keychain keeps the auth token while hasSeenIntro, which lives
  // in shared preferences, is wiped.
  if (!isLoading &&
      isAuthenticated &&
      !needsOnboarding &&
      (isOnLogin ||
          isOnRegister ||
          isOnSplash ||
          isOnOnboarding ||
          (isOnIntro && hasSeenIntro) ||
          (isOnLegalAgreement && hasAcceptedTerms))) {
    AppLogger.navigation('Redirecting to home (authenticated)');
    return AppRoutes.home;
  }

  // A guest is in the app without an account. Unlike the rule above, the
  // sign-in screens are left alone: that is how a guest gets an account.
  if (!isLoading &&
      isGuest &&
      !needsOnboarding &&
      (isOnSplash ||
          isOnOnboarding ||
          (isOnIntro && hasSeenIntro) ||
          (isOnLegalAgreement && hasAcceptedTerms))) {
    AppLogger.navigation('Redirecting to home (guest)');
    return AppRoutes.home;
  }

  // Notifications belong to an account. A guest reaching them - a stale
  // deep link, a notification tapped from before signing out - goes home.
  if (isGuest &&
      (currentLocation == AppRoutes.notifications ||
          currentLocation == AppRoutes.notificationSettings)) {
    return AppRoutes.home;
  }

  // Redirect to login if not authenticated (but has seen intro and accepted terms)
  if (!isAuthenticated && !isGuest && hasSeenIntro && hasAcceptedTerms && !isOnLogin && !isOnRegister && !isLoading && !isOnIntro) {
    // 'Create account' on the intro means the register screen, even though
    // the legal gate stood in the way. Absent a choice, sign in.
    final destination = _pendingAuthDestination ?? AppRoutes.login;
    AppLogger.navigation('Redirecting to $destination (not authenticated)');
    return destination;
  }

  // Spent only once the user is actually standing on an auth screen and no
  // rule above has moved them off it. Clearing on arrival is too early:
  // `go('/register')` is evaluated once before the terms gate bounces it to
  // /legal, and that pass would throw the choice away before it is used.
  if (isOnAuthScreen) _pendingAuthDestination = null;

  return null;
}
