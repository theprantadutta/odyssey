import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/config/internal_testers.dart';
import '../../../../core/providers/analytics_provider.dart';
import '../../../../core/services/analytics_service.dart';
import '../../../../core/services/auth_event_service.dart';
import '../../../../core/services/connectivity_service.dart';
import '../../../../core/services/logger_service.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/services/token_refresh_service.dart';
import '../../../../core/session/account_state_reset.dart';
import '../../../../core/sync/sync_service.dart';
import '../../../achievements/presentation/providers/achievements_provider.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../../../sharing/presentation/providers/sharing_provider.dart';
import '../../../statistics/presentation/providers/statistics_provider.dart';
import '../../../subscription/presentation/providers/feature_access_provider.dart';
import '../../../subscription/presentation/providers/subscription_provider.dart';
import '../../../templates/presentation/providers/templates_provider.dart';
import '../../../trips/application/trip_reminder_plan.dart';
import '../../../trips/application/trip_reminder_scheduler.dart';
import '../../../trips/presentation/providers/trips_provider.dart';
import '../../../notifications/presentation/providers/notification_preference_provider.dart';
import '../../../notifications/presentation/providers/notification_history_provider.dart';
import '../../../notifications/presentation/providers/notification_provider.dart';
import '../../../../core/router/app_router.dart';
import '../../data/models/account_deletion_receipt.dart';
import '../../data/models/user_model.dart';
import '../../data/repositories/auth_repository.dart';

part 'auth_provider.g.dart';

/// Auth state
class AuthState {
  final UserModel? user;
  final bool isLoading;
  final bool isGoogleLoading;
  final bool isAppleLoading;
  final String? error;
  final bool isAuthenticated;

  /// Using the app without an account: everything stays local, nothing syncs.
  /// Never true at the same time as [isAuthenticated].
  final bool isGuest;
  final bool hasSeenIntro;
  final bool hasAcceptedTerms;
  final bool needsOnboarding;
  final bool needsAccountLinking;
  final String? pendingFirebaseToken;

  const AuthState({
    this.user,
    this.isLoading = false,
    this.isGoogleLoading = false,
    this.isAppleLoading = false,
    this.error,
    this.isAuthenticated = false,
    this.isGuest = false,
    this.hasSeenIntro = true, // Default to true to avoid flash
    this.hasAcceptedTerms = true, // Default to true to avoid flash
    this.needsOnboarding = false,
    this.needsAccountLinking = false,
    this.pendingFirebaseToken,
  });

  AuthState copyWith({
    UserModel? user,
    bool? isLoading,
    bool? isGoogleLoading,
    bool? isAppleLoading,
    String? error,
    bool? isAuthenticated,
    bool? isGuest,
    bool? hasSeenIntro,
    bool? hasAcceptedTerms,
    bool? needsOnboarding,
    bool? needsAccountLinking,
    String? pendingFirebaseToken,
  }) {
    return AuthState(
      user: user ?? this.user,
      isLoading: isLoading ?? this.isLoading,
      isGoogleLoading: isGoogleLoading ?? this.isGoogleLoading,
      isAppleLoading: isAppleLoading ?? this.isAppleLoading,
      error: error,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isGuest: isGuest ?? this.isGuest,
      hasSeenIntro: hasSeenIntro ?? this.hasSeenIntro,
      hasAcceptedTerms: hasAcceptedTerms ?? this.hasAcceptedTerms,
      needsOnboarding: needsOnboarding ?? this.needsOnboarding,
      needsAccountLinking: needsAccountLinking ?? this.needsAccountLinking,
      pendingFirebaseToken: pendingFirebaseToken ?? this.pendingFirebaseToken,
    );
  }
}

/// Auth repository provider
@Riverpod(keepAlive: true)
AuthRepository authRepository(Ref ref) {
  return AuthRepository();
}

/// Auth state notifier provider
@Riverpod(keepAlive: true)
class Auth extends _$Auth {
  late final AuthRepository _authRepository;
  StreamSubscription<AuthEvent>? _authEventSubscription;

  @override
  AuthState build() {
    _authRepository = ref.read(authRepositoryProvider);

    // Listen for forced logout events from interceptors
    _authEventSubscription?.cancel();
    _authEventSubscription = AuthEventService().events.listen(_handleAuthEvent);

    // Cancel subscription when provider is disposed
    ref.onDispose(() {
      _authEventSubscription?.cancel();
    });

    // The guest reminder scheduler has no Ref; it reports through this.
    TripReminderScheduler().onScheduled = (type) => unawaited(ref
        .read(analyticsServiceProvider)
        .trackLocalReminderScheduled(type: type));

    // Delay auth check until after provider is fully initialized
    // This avoids the "uninitialized provider" error in Riverpod 3
    Future.microtask(() => _checkAuthStatus());

    return const AuthState(isLoading: true);
  }

  /// Handle auth events from interceptors (e.g., session expired)
  void _handleAuthEvent(AuthEvent event) {
    AppLogger.auth('Auth event received: $event');

    // Don't process logout events while offline - these are likely
    // network failures, not actual auth rejections from the server
    if (!ConnectivityService().isOnline) {
      AppLogger.auth('Ignoring auth event while offline');
      return;
    }

    if (event == AuthEvent.sessionExpired ||
        event == AuthEvent.tokenRefreshFailed) {
      // Only update if currently authenticated to avoid redundant updates
      if (state.isAuthenticated) {
        final expiredUserId = state.user?.id;

        state = state.copyWith(
          isAuthenticated: false,
          isLoading: false,
          user: null,
          error: 'Your session has expired. Please log in again.',
        );

        // An expired session used to clear only the auth tokens, leaving the
        // previous user's trips, entitlements and unlocks on the device for
        // whoever signed in next.
        unawaited(AccountStateReset()
            .reset(userId: expiredUserId)
            .then((_) => _resetUserScopedProviders()));

        // There is no credential left to unregister this device with, so it
        // forgets its token instead: FCM then refuses it and the server drops
        // it. Left alone, the expired account's pushes kept arriving here.
        unawaited(ref.read(notificationsProvider.notifier).forgetDevice());
      }
    }
  }

  /// Check if an error is a network/connectivity error (not an auth error)
  bool _isNetworkError(Object error) {
    if (error is DioException) {
      return error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.unknown;
    }
    return false;
  }

  /// Load cached user data from storage
  Future<UserModel?> _loadCachedUser() async {
    final userJson = await StorageService().getCachedUserData();
    if (userJson == null) return null;
    try {
      return UserModel.fromJson(jsonDecode(userJson) as Map<String, dynamic>);
    } catch (e) {
      AppLogger.auth('Failed to parse cached user data: $e', isError: true);
      return null;
    }
  }

  /// Authenticate from cached user data (offline fallback)
  Future<void> _authenticateFromCache(
    StorageService storageService,
    bool hasSeenIntro,
    bool hasAcceptedTerms,
  ) async {
    final cachedUser = await _loadCachedUser();
    if (cachedUser != null) {
      final hasCompletedOnboarding =
          await storageService.isOnboardingCompleted(cachedUser.id);
      AppLogger.auth(
        'Authenticated from cache: ${cachedUser.email}',
      );
      state = state.copyWith(
        user: cachedUser,
        isAuthenticated: true,
        isGuest: false,
        isLoading: false,
        hasSeenIntro: hasSeenIntro,
        hasAcceptedTerms: hasAcceptedTerms,
        needsOnboarding: !hasCompletedOnboarding,
      );

      // Restored offline, so there is no initial sync to run - but the session
      // still has to be open, or nothing syncs when connectivity returns.
      unawaited(AccountStateReset().beginSession(cachedUser.id));

      // The same push set-up an online start gets: tap routing and the token
      // listener. Without it a launch that began offline never routed a tap,
      // and a token that rotated during it was never sent to the server.
      _registerDeviceForNotifications();
    } else {
      AppLogger.auth('No cached user data available');
      state = state.copyWith(
        isAuthenticated: false,
        isLoading: false,
        hasSeenIntro: hasSeenIntro,
        hasAcceptedTerms: hasAcceptedTerms,
      );
    }
  }

  /// Check if user is already authenticated on app start
  Future<void> _checkAuthStatus() async {
    AppLogger.auth('Checking authentication status...');
    state = state.copyWith(isLoading: true);

    final storageService = StorageService();
    final tokenRefreshService = TokenRefreshService();

    try {
      // Check if user has seen intro (first-time app launch)
      final hasSeenIntro = await storageService.hasSeenIntro();
      final hasAcceptedTerms = await storageService.hasAcceptedTerms();
      AppLogger.auth('Has seen intro: $hasSeenIntro, has accepted terms: $hasAcceptedTerms');

      // Check if we have any tokens
      final hasAccessToken = await storageService.getAccessToken() != null;
      final hasRefreshToken = await storageService.getRefreshToken() != null;

      if (!hasAccessToken && !hasRefreshToken) {
        // No tokens: either a guest coming back, or someone who needs to sign
        // in.
        final isGuest = await storageService.isGuestMode();
        AppLogger.auth(isGuest
            ? 'No tokens found, continuing as guest'
            : 'No tokens found, user needs to login');
        state = state.copyWith(
          isAuthenticated: false,
          isGuest: isGuest,
          isLoading: false,
          hasSeenIntro: hasSeenIntro,
          hasAcceptedTerms: hasAcceptedTerms,
          needsOnboarding: isGuest &&
              !await storageService
                  .isOnboardingCompleted(StorageService.guestOnboardingId),
        );
        if (isGuest) _setUpGuestNotifications();
        return;
      }

      final isOnline = ConnectivityService().isOnline;
      AppLogger.auth('Network status: ${isOnline ? "online" : "offline"}');

      if (isOnline) {
        // ONLINE: Try normal auth flow with network fallback
        final isExpired = await storageService.isAccessTokenExpired();
        AppLogger.auth('Access token expired: $isExpired');

        if (isExpired && hasRefreshToken) {
          AppLogger.auth('Attempting to refresh expired token...');
          final refreshSuccess = await tokenRefreshService.refreshToken();

          if (!refreshSuccess) {
            AppLogger.auth('Token refresh failed, clearing auth data');
            await storageService.clearAuthData();
            state = state.copyWith(
              isAuthenticated: false,
              isLoading: false,
              hasSeenIntro: hasSeenIntro,
              hasAcceptedTerms: hasAcceptedTerms,
            );
            return;
          }
          AppLogger.auth('Token refresh successful');
        }

        // Fetch user from server
        try {
          AppLogger.auth('Fetching user data from server...');
          final user = await _authRepository.getCurrentUser();

          // Cache user data for offline use
          await storageService
              .saveUserData(jsonEncode(user.toJson()));

          final hasCompletedOnboarding =
              await storageService.isOnboardingCompleted(user.id);
          AppLogger.auth(
            'User authenticated: ${user.email}, onboarding: $hasCompletedOnboarding',
          );
          state = state.copyWith(
            user: user,
            isAuthenticated: true,
            isGuest: false,
            isLoading: false,
            hasSeenIntro: hasSeenIntro,
            hasAcceptedTerms: hasAcceptedTerms,
            needsOnboarding: !hasCompletedOnboarding,
          );

          _registerDeviceForNotifications();
          _triggerInitialSync();
        } catch (e) {
          if (_isNetworkError(e)) {
            // Network error while online (e.g., server unreachable)
            AppLogger.auth(
              'Network error fetching user, falling back to cache',
            );
            await _authenticateFromCache(storageService, hasSeenIntro, hasAcceptedTerms);
          } else {
            // Auth error (401, etc.) - clear auth
            AppLogger.auth('Auth error fetching user: $e', isError: true);
            await storageService.clearAuthData();
            state = state.copyWith(
              isAuthenticated: false,
              isLoading: false,
              hasSeenIntro: hasSeenIntro,
              hasAcceptedTerms: hasAcceptedTerms,
            );
          }
        }
      } else {
        // OFFLINE: Skip all network calls, use cached user
        AppLogger.auth('Offline - authenticating from cache');
        await _authenticateFromCache(storageService, hasSeenIntro, hasAcceptedTerms);
      }
    } catch (e) {
      AppLogger.auth('Auth check failed: $e', isError: true);
      // Safety net: try cache before giving up
      try {
        final hasSeenIntro = await storageService.hasSeenIntro();
        final hasAcceptedTerms = await storageService.hasAcceptedTerms();
        await _authenticateFromCache(storageService, hasSeenIntro, hasAcceptedTerms);
      } catch (_) {
        state = state.copyWith(
          isAuthenticated: false,
          isLoading: false,
        );
      }
    }
  }

  /// Register new user
  Future<void> register({
    required String email,
    required String password,
    String? displayName,
  }) async {
    AppLogger.auth('Registering new user: $email');
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _authRepository.register(
        email: email,
        password: password,
        displayName: displayName,
      );

      // Fetch user details
      final user = await _authRepository.getCurrentUser();
      await StorageService().saveUserData(jsonEncode(user.toJson()));
      await _adoptGuestSession(user.id);
      AppLogger.auth('Registration successful: ${user.email}');

      state = state.copyWith(
        user: user,
        isAuthenticated: true,
        isGuest: false,
        isLoading: false,
        // A brand new account needs onboarding, unless it is a guest's who
        // already went through it.
        needsOnboarding:
            !await StorageService().isOnboardingCompleted(user.id),
      );

      final analytics = ref.read(analyticsServiceProvider);
      unawaited(analytics.trackSignUp(method: 'email'));
      _identifyForAnalytics(analytics, user);
      unawaited(analytics.setUserProperty(name: 'has_completed_onboarding', value: 'false'));

      // Register device for push notifications
      _registerDeviceForNotifications();

      // Trigger initial sync
      _triggerInitialSync();
    } catch (e) {
      AppLogger.auth('Registration failed: $e', isError: true);
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  /// Login existing user
  Future<void> login({required String email, required String password}) async {
    AppLogger.auth('Logging in user: $email');
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _authRepository.login(email: email, password: password);

      // Fetch user details
      final user = await _authRepository.getCurrentUser();
      await StorageService().saveUserData(jsonEncode(user.toJson()));
      await _adoptGuestSession(user.id);
      AppLogger.auth('Login successful: ${user.email}');

      // Asked here as everywhere else: signing in with an email and password
      // says nothing about whether this account has been through onboarding,
      // and leaving the field alone quietly kept whatever the last session put
      // there - which skipped onboarding for anyone who had never seen it.
      final hasCompletedOnboarding = await StorageService()
          .isOnboardingCompleted(user.id);

      state = state.copyWith(
        user: user,
        isAuthenticated: true,
        isGuest: false,
        isLoading: false,
        needsOnboarding: !hasCompletedOnboarding,
      );

      final analytics = ref.read(analyticsServiceProvider);
      unawaited(analytics.trackLogin(method: 'email'));
      _identifyForAnalytics(analytics, user);

      // Register device for push notifications
      _registerDeviceForNotifications();

      // Trigger initial sync
      _triggerInitialSync();
    } catch (e) {
      AppLogger.auth('Login failed: $e', isError: true);
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  /// Logout user
  Future<void> logout() async {
    AppLogger.auth('Logging out user');
    state = state.copyWith(isLoading: true);
    try {
      // Unregister device from push notifications
      await _unregisterDeviceForNotifications();

      await _authRepository.logout();

      // Ends the session, waits for in-flight sync, sets unsynced work aside
      // under this account and clears everything user-scoped.
      await AccountStateReset().reset(userId: state.user?.id);
      _resetUserScopedProviders();

      AppLogger.auth('Logout successful');
      final analytics = ref.read(analyticsServiceProvider);
      unawaited(analytics.trackLogout());
      unawaited(analytics.setUserId(null));
      state = const AuthState(isAuthenticated: false, isLoading: false);
    } catch (e) {
      AppLogger.auth('Logout failed: $e', isError: true);
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Ask the server to delete the current user's account.
  ///
  /// Returns the server's receipt. It says the request was accepted and that
  /// access is gone - not that the data has been removed, which the server
  /// finishes afterwards and cannot report here. Callers must not present it as
  /// a completed deletion.
  ///
  /// Either way, once the server accepts, the user is fully signed out and local
  /// data is wiped: there is no account left for it to belong to.
  Future<AccountDeletionReceipt> deleteAccount() async {
    AppLogger.auth('Requesting account deletion');
    state = state.copyWith(isLoading: true, error: null);
    try {
      // Unregister device from push notifications before the account is gone.
      await _unregisterDeviceForNotifications();

      final receipt = await _authRepository.deleteAccount();

      // The account is gone, so unsynced work has nowhere to go: do not keep it.
      await AccountStateReset().reset(
        userId: state.user?.id,
        preserveUnsyncedWork: false,
      );
      _resetUserScopedProviders();

      AppLogger.auth('Account deletion accepted: ${receipt.requestId}');
      final analytics = ref.read(analyticsServiceProvider);
      unawaited(analytics.trackLogout());
      unawaited(analytics.setUserId(null));

      state = const AuthState(isAuthenticated: false, isLoading: false);
      return receipt;
    } catch (e) {
      AppLogger.auth('Account deletion request failed: $e', isError: true);
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }


  /// Drops every provider holding data that belonged to the previous account.
  ///
  /// The app runs a single root ProviderScope and most of these are keepAlive,
  /// so without this a second sign-in on the same device reuses the first
  /// account's trips, entitlements and unlocks. Invalidating rebuilds them
  /// against the now-empty database and the new session.
  ///
  /// Auth itself is deliberately absent: it is the provider driving this.
  void _resetUserScopedProviders() {
    ref.invalidate(tripsProvider);
    ref.invalidate(sharedTripsProvider);
    ref.invalidate(mapTripsProvider);
    ref.invalidate(statisticsProvider);
    ref.invalidate(yearInReviewProvider);
    ref.invalidate(travelTimelineProvider);
    ref.invalidate(achievementsProvider);
    ref.invalidate(leaderboardProvider);
    ref.invalidate(myTemplatesProvider);
    ref.invalidate(templateGalleryProvider);
    ref.invalidate(subscriptionProvider);
    ref.invalidate(temporaryUnlocksProvider);
    ref.invalidate(notificationHistoryProvider);
    ref.invalidate(unreadNotificationCountProvider);
    ref.invalidate(notificationPreferencesProvider);
  }

  /// Ties analytics to the signed-in account, and marks the accounts used for
  /// testing so reports can leave them out.
  ///
  /// Only ever sets the tag, never clears it: install_source_tagger.dart also
  /// marks sideloaded and debug installs, and an ordinary account signing in
  /// on a test device must not undo that.
  void _identifyForAnalytics(AnalyticsFacade analytics, UserModel user) {
    unawaited(analytics.setUserId(user.id));
    if (isInternalTester(user.email)) {
      unawaited(analytics.setUserProperty(
        name: 'internal_tester',
        value: 'true',
      ));
    }
  }

  /// Starts using the app without an account.
  ///
  /// Whatever is in the local database is cleared first. It can only belong
  /// to an account whose session ended without the usual reset, and a guest's
  /// trips are pushed to whichever account they later sign in to - left in
  /// place, that previous account's data would go with them.
  ///
  /// [source] is the screen the guest started from - `intro`, `login` or
  /// `register` - and is reported as-is.
  Future<void> continueAsGuest({required String source}) async {
    AppLogger.auth('Continuing as guest');
    await AccountStateReset().reset(userId: null, preserveUnsyncedWork: false);
    _resetUserScopedProviders();

    final storage = StorageService();
    await storage.setGuestMode(true);
    final onboarded =
        await storage.isOnboardingCompleted(StorageService.guestOnboardingId);

    state = state.copyWith(
      isGuest: true,
      isAuthenticated: false,
      needsOnboarding: !onboarded,
      error: null,
    );

    _setUpGuestNotifications();

    final analytics = ref.read(analyticsServiceProvider);
    unawaited(analytics.trackGuestStarted(source: source));
    unawaited(analytics.setUserProperty(name: 'account_type', value: 'guest'));
  }

  /// Hands a guest's local session to the account that just signed in.
  ///
  /// The trips themselves need nothing: sign-in never clears the database, so
  /// they and their queued operations are still there, and the session's first
  /// sync pushes them under the new account. What carries over by hand is the
  /// onboarding the guest already did, so they are not sent through it again.
  Future<void> _adoptGuestSession(String userId) async {
    if (!state.isGuest) return;

    final storage = StorageService();
    await storage.setGuestMode(false);
    if (await storage
        .isOnboardingCompleted(StorageService.guestOnboardingId)) {
      await storage.setOnboardingCompleted(userId, true);
    }
    await storage.setOnboardingCompleted(
        StorageService.guestOnboardingId, false);

    final analytics = ref.read(analyticsServiceProvider);
    unawaited(analytics.trackGuestConverted());
    unawaited(
        analytics.setUserProperty(name: 'account_type', value: 'registered'));
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Complete onboarding (mark as done and update state)
  /// [choice] is how the user left onboarding — `first_trip`, `sample_trips`
  /// or `skipped` — and is reported as-is.
  Future<void> completeOnboarding({required String choice}) async {
    final userId = state.isGuest
        ? StorageService.guestOnboardingId
        : state.user?.id;
    // Without a user there is no one to record this against, and writing it
    // device-wide is the bug this is scoped to avoid.
    if (userId == null) {
      AppLogger.auth(
        'Onboarding completed with no signed-in user; not recorded',
        isError: true,
      );
      return;
    }
    await StorageService().setOnboardingCompleted(userId, true);
    state = state.copyWith(needsOnboarding: false);
    final analytics = ref.read(analyticsServiceProvider);
    unawaited(analytics.trackOnboardingCompleted(choice: choice));
    unawaited(analytics.setUserProperty(name: 'has_completed_onboarding', value: 'true'));
  }

  /// Sign in with Google
  ///
  /// Returns true if account linking is required
  Future<bool> signInWithGoogle() async {
    AppLogger.auth('Starting Google Sign-In');
    state = state.copyWith(isGoogleLoading: true, error: null);

    try {
      final response = await _authRepository.signInWithGoogle();

      if (response == null) {
        // User cancelled
        AppLogger.auth('Google Sign-In cancelled by user');
        state = state.copyWith(isGoogleLoading: false);
        return false;
      }

      // Fetch user details
      final user = await _authRepository.getCurrentUser();
      await StorageService().saveUserData(jsonEncode(user.toJson()));
      await _adoptGuestSession(user.id);
      AppLogger.auth('Google Sign-In successful: ${user.email}');

      // Check if onboarding was completed
      final hasCompletedOnboarding = await StorageService()
          .isOnboardingCompleted(user.id);

      state = state.copyWith(
        user: user,
        isAuthenticated: true,
        isGuest: false,
        isGoogleLoading: false,
        needsOnboarding:
            !hasCompletedOnboarding, // Show onboarding if not completed
      );

      final analytics = ref.read(analyticsServiceProvider);
      unawaited(analytics.trackLogin(method: 'google'));
      _identifyForAnalytics(analytics, user);

      // Register device for push notifications
      _registerDeviceForNotifications();

      // Trigger initial sync
      _triggerInitialSync();

      return false;
    } on AccountLinkingRequiredException catch (e) {
      AppLogger.auth('Account linking required: ${e.message}');
      state = state.copyWith(
        isGoogleLoading: false,
        needsAccountLinking: true,
        pendingFirebaseToken: e.firebaseToken,
        error: e.message,
      );
      return true;
    } catch (e) {
      AppLogger.auth('Google Sign-In failed: $e', isError: true);
      state = state.copyWith(isGoogleLoading: false, error: e.toString());
      rethrow;
    }
  }

  /// Sign in with Apple
  ///
  /// Returns true if account linking is required
  Future<bool> signInWithApple() async {
    AppLogger.auth('Starting Sign in with Apple');
    state = state.copyWith(isAppleLoading: true, error: null);

    try {
      final response = await _authRepository.signInWithApple();

      if (response == null) {
        // User cancelled
        AppLogger.auth('Sign in with Apple cancelled by user');
        state = state.copyWith(isAppleLoading: false);
        return false;
      }

      // Fetch user details
      final user = await _authRepository.getCurrentUser();
      await StorageService().saveUserData(jsonEncode(user.toJson()));
      await _adoptGuestSession(user.id);
      AppLogger.auth('Sign in with Apple successful: ${user.email}');

      // Check if onboarding was completed
      final hasCompletedOnboarding = await StorageService()
          .isOnboardingCompleted(user.id);

      state = state.copyWith(
        user: user,
        isAuthenticated: true,
        isGuest: false,
        isAppleLoading: false,
        needsOnboarding: !hasCompletedOnboarding,
      );

      final analytics = ref.read(analyticsServiceProvider);
      unawaited(analytics.trackLogin(method: 'apple'));
      _identifyForAnalytics(analytics, user);

      // Register device for push notifications
      _registerDeviceForNotifications();

      // Trigger initial sync
      _triggerInitialSync();

      return false;
    } on AccountLinkingRequiredException catch (e) {
      AppLogger.auth('Account linking required: ${e.message}');
      state = state.copyWith(
        isAppleLoading: false,
        needsAccountLinking: true,
        pendingFirebaseToken: e.firebaseToken,
        error: e.message,
      );
      return true;
    } catch (e) {
      AppLogger.auth('Sign in with Apple failed: $e', isError: true);
      state = state.copyWith(isAppleLoading: false, error: e.toString());
      rethrow;
    }
  }

  /// Link Google account to existing email/password account
  Future<void> linkGoogleAccount(String password) async {
    if (state.pendingFirebaseToken == null) {
      throw Exception('No pending Firebase token for account linking');
    }

    AppLogger.auth('Linking Google account');
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _authRepository.linkGoogleAccount(
        firebaseToken: state.pendingFirebaseToken!,
        password: password,
      );

      // Fetch user details
      final user = await _authRepository.getCurrentUser();
      await StorageService().saveUserData(jsonEncode(user.toJson()));
      await _adoptGuestSession(user.id);
      AppLogger.auth('Account linking successful: ${user.email}');

      state = state.copyWith(
        user: user,
        isAuthenticated: true,
        isGuest: false,
        isLoading: false,
        needsAccountLinking: false,
        pendingFirebaseToken: null,
      );

      final analytics = ref.read(analyticsServiceProvider);
      unawaited(analytics.trackAccountLinked());
      _identifyForAnalytics(analytics, user);

      // Register device for push notifications
      _registerDeviceForNotifications();

      // Trigger initial sync
      _triggerInitialSync();
    } catch (e) {
      AppLogger.auth('Account linking failed: $e', isError: true);
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  /// Auto-link Google account to existing email/password account
  /// This uses Google's email verification for security (no password required)
  Future<void> autoLinkGoogleAccount() async {
    if (state.pendingFirebaseToken == null) {
      throw Exception('No pending Firebase token for account linking');
    }

    AppLogger.auth('Auto-linking Google account');
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _authRepository.autoLinkGoogleAccount(
        firebaseToken: state.pendingFirebaseToken!,
      );

      // Fetch user details
      final user = await _authRepository.getCurrentUser();
      await StorageService().saveUserData(jsonEncode(user.toJson()));
      await _adoptGuestSession(user.id);
      AppLogger.auth('Auto-link successful: ${user.email}');

      // Check if onboarding was completed
      final hasCompletedOnboarding = await StorageService()
          .isOnboardingCompleted(user.id);

      state = state.copyWith(
        user: user,
        isAuthenticated: true,
        isGuest: false,
        isLoading: false,
        needsAccountLinking: false,
        pendingFirebaseToken: null,
        needsOnboarding: !hasCompletedOnboarding,
      );

      final analytics = ref.read(analyticsServiceProvider);
      unawaited(analytics.trackAccountLinked());
      _identifyForAnalytics(analytics, user);

      // Register device for push notifications
      _registerDeviceForNotifications();

      // Trigger initial sync
      _triggerInitialSync();
    } catch (e) {
      AppLogger.auth('Auto-link failed: $e', isError: true);
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  /// Cancel account linking
  void cancelAccountLinking() {
    state = state.copyWith(
      needsAccountLinking: false,
      pendingFirebaseToken: null,
      error: null,
    );
  }

  /// Mark intro as seen (updates both storage and state)
  Future<void> setIntroSeen() async {
    await StorageService().setIntroSeen(true);
    state = state.copyWith(hasSeenIntro: true);
    unawaited(ref.read(analyticsServiceProvider).trackIntroSeen());
  }

  /// Mark the current legal documents as accepted (updates both storage and state)
  Future<void> setTermsAccepted() async {
    await StorageService().setTermsAccepted();
    state = state.copyWith(hasAcceptedTerms: true);
    unawaited(ref.read(analyticsServiceProvider).trackTermsAccepted());
  }

  /// Trigger initial sync to pull latest data (fire and forget)
  /// Opens the sync session for the signed-in account and runs the first sync.
  ///
  /// The session must be opened before any sync runs: it is what scopes the
  /// work to this account, restores anything this account left unsynced last
  /// time, and lets a result arriving after a sign-out be discarded.
  void _triggerInitialSync() {
    final userId = state.user?.id;
    Future.microtask(() async {
      try {
        if (userId != null) {
          await AccountStateReset().beginSession(userId);
        }
        await SyncService().performInitialSync();
        // Initial sync only pulls, and a push asked for while it ran was
        // dropped. Anything already queued - a guest's trips above all - would
        // otherwise wait for the next timer tick or local edit to go up.
        await SyncService().performSync();
        AppLogger.auth('Initial sync completed');
      } catch (e) {
        AppLogger.auth('Initial sync failed: $e', isError: true);
      }
    });
  }

  /// Handle notification tap by routing to the appropriate screen
  ///
  /// The one place every tap arrives - server pushes and the guest reminders
  /// scheduled on the device alike - so it is also where opens are counted.
  void _handleNotificationTap(Map<String, dynamic> data) {
    try {
      final router = ref.read(routerProvider);
      final type = data['type'] as String?;

      unawaited(ref.read(analyticsServiceProvider).trackNotificationOpened(
            type: type ?? 'unknown',
            local: TripReminderPlan.isLocal(data),
          ));

      switch (type) {
        case 'trip_invite':
        case 'invite_expiring':
          final inviteCode = data['invite_code'];
          if (inviteCode != null) {
            router.push('${AppRoutes.acceptInvite}/$inviteCode');
          }
          break;
        case 'invite_accepted':
        case 'invite_declined':
        case 'share_revoked':
        case 'permission_changed':
        case 'memory_added':
        case 'document_added':
        case 'activity_added':
        case 'expense_added':
        case 'trip_reminder':
          final tripId = data['trip_id'];
          if (tripId != null) {
            router.push('${AppRoutes.tripDetail}/$tripId');
          }
          break;
        case 'achievement_earned':
          router.push(AppRoutes.achievements);
          break;
        default:
          // Unknown type - navigate to notifications list
          router.push(AppRoutes.notifications);
          break;
      }
    } catch (e) {
      AppLogger.auth('Error handling notification tap: $e', isError: true);
    }
  }

  /// Handle foreground message by incrementing unread badge count
  void _handleForegroundMessage() {
    try {
      ref.read(unreadNotificationCountProvider.notifier).increment();
    } catch (e) {
      AppLogger.auth('Error incrementing notification count: $e', isError: true);
    }
  }

  /// Tap routing for a guest, and their on-device trip reminders.
  ///
  /// A guest never reaches [_registerDeviceForNotifications], so without this
  /// a tap on one of their reminders would wait forever for a handler. No
  /// device is registered: there is no account to register it to. The
  /// reminders are rebuilt from the local trips, which covers a reboot, an
  /// update, and a guest session that just started on an emptied database.
  void _setUpGuestNotifications() {
    Future.microtask(() async {
      try {
        await ref.read(notificationsProvider.notifier).initialize(
              onTap: _handleNotificationTap,
              onForegroundMessage: _handleForegroundMessage,
            );
      } catch (e) {
        AppLogger.auth('Error setting up guest notifications: $e', isError: true);
      }
      await ref.read(tripRepositoryProvider).resyncTripReminders();
    });
  }

  /// Register device for push notifications (fire and forget)
  ///
  /// Every sign-in passes through here, including a guest converting, so it
  /// is also where the guest's on-device trip reminders are dropped: the
  /// server sends them from now on, and keeping both would show each twice.
  void _registerDeviceForNotifications() {
    Future.microtask(() async {
      await TripReminderScheduler().cancelAll();
      try {
        final notificationsNotifier = ref.read(notificationsProvider.notifier);
        await notificationsNotifier.initialize(
          onTap: _handleNotificationTap,
          onForegroundMessage: _handleForegroundMessage,
        );
        final success = await notificationsNotifier.registerDevice();
        if (success) {
          AppLogger.auth('Device registered for push notifications');
        } else {
          AppLogger.auth('Failed to register device for push notifications');
        }
      } catch (e) {
        AppLogger.auth('Error registering device for notifications: $e', isError: true);
      }
    });
  }

  /// Unregister device from push notifications
  Future<void> _unregisterDeviceForNotifications() async {
    try {
      final notificationsNotifier = ref.read(notificationsProvider.notifier);
      final success = await notificationsNotifier.unregisterDevice();
      if (success) {
        AppLogger.auth('Device unregistered from push notifications');
      }
    } catch (e) {
      AppLogger.auth('Error unregistering device from notifications: $e', isError: true);
    }
  }
}
