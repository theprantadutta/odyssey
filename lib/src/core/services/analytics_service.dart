import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:odyssey/src/core/services/logger_service.dart';

// ─────────────────────────────────────────────────────────────────
// Abstract Analytics Client
// ─────────────────────────────────────────────────────────────────

abstract class AnalyticsClient {
  // Navigation
  Future<void> trackScreenView({required String screenName});

  // Auth
  Future<void> trackIntroShown();
  Future<void> trackIntroSlideViewed({required int slide});
  Future<void> trackIntroChoice({required String choice});
  Future<void> trackIntroSeen();
  Future<void> trackTermsAccepted();
  Future<void> trackSignUp({required String method});
  Future<void> trackLogin({required String method});
  Future<void> trackOnboardingCompleted({required String choice});
  Future<void> trackAccountLinked();
  Future<void> trackLogout();
  Future<void> trackGuestStarted({required String source});
  Future<void> trackGuestConverted();
  Future<void> trackAccountPromptShown({required String feature});

  // Trips
  /// [isFirst] is true for the first trip created on this install.
  Future<void> trackTripCreated({required String source, bool isFirst = false});
  Future<void> trackTripUpdated();
  Future<void> trackTripDeleted();
  Future<void> trackTripSearch({required bool hasResults});
  Future<void> trackTripFilterApplied({required String filterType});
  Future<void> trackTripSectionViewed({required String section});

  // Content
  Future<void> trackActivityCreated({required String category});
  Future<void> trackExpenseCreated({
    required String category,
    required String currency,
  });
  Future<void> trackMemoryUploaded({required String mediaType});
  Future<void> trackDocumentUploaded({required String type});
  Future<void> trackPackingItemCreated({required String category});
  Future<void> trackPackingItemToggled({required bool packed});

  // Templates
  Future<void> trackTemplateCreated({required String source});
  Future<void> trackTemplateUsed({
    required String templateId,
    required bool isPublic,
  });
  Future<void> trackTemplateForked({required String templateId});
  Future<void> trackTemplateGallerySearched({required String category});

  // Sharing
  Future<void> trackTripShared({required String permission});
  Future<void> trackSharePermissionChanged({required String newPermission});
  Future<void> trackShareRevoked();
  Future<void> trackInviteAccepted();
  Future<void> trackInviteDeclined();

  // Subscription
  /// [hasTrial]: the store offered this user a free trial on a plan shown.
  Future<void> trackPaywallShown({
    required String featureName,
    bool hasTrial = false,
  });

  /// [hasTrial]: the plan being bought starts with a free trial.
  Future<void> trackPurchaseInitiated({
    required String plan,
    bool hasTrial = false,
  });
  Future<void> trackPurchaseCompleted({required String plan});
  Future<void> trackPurchaseFailed({
    required String plan,
    required String error,
  });
  Future<void> trackRestoreInitiated();
  Future<void> trackRestoreCompleted({required int restored});
  Future<void> trackRestoreFailed({required String error});

  // Achievements
  Future<void> trackAchievementEarned({
    required String achievementId,
    required String type,
  });
  Future<void> trackAchievementsViewed();
  Future<void> trackLeaderboardViewed();

  // Statistics
  Future<void> trackStatisticsViewed();
  Future<void> trackYearInReviewViewed({required int year});

  // Ads
  Future<void> trackRewardedEarned({required String featureName});
  Future<void> trackTemporaryUnlock({
    required String featureName,
    required int hours,
  });
  Future<void> trackAdRevenue({
    required String format,
    required double valueMicros,
    required String currency,
    required int precision,
  });

  // Settings
  Future<void> trackDarkModeToggled({required bool enabled});
  Future<void> trackNotificationPermission({required bool granted});

  // Notifications & reminders
  /// A trip reminder scheduled on the device ([type]: starts_tomorrow, starts_today).
  Future<void> trackLocalReminderScheduled({required String type});
  /// A notification was tapped. [type] is the payload type, [local] whether the
  /// device scheduled it rather than the server sending it.
  Future<void> trackNotificationOpened({required String type, required bool local});

  // Ratings
  /// The in-app review sheet was requested. [trigger] says what earned it.
  Future<void> trackReviewPromptShown({required String trigger});

  // User properties
  Future<void> setUserId(String? id);
  Future<void> setUserProperty({required String name, required String? value});
}

// ─────────────────────────────────────────────────────────────────
// Firebase Analytics Client
// ─────────────────────────────────────────────────────────────────

class FirebaseAnalyticsClient implements AnalyticsClient {
  FirebaseAnalyticsClient(this._analytics);

  final FirebaseAnalytics _analytics;

  /// Analytics drops a string parameter longer than 100 characters, and a
  /// store error can run to several sentences.
  static String _paramValue(String value) =>
      value.length <= 100 ? value : value.substring(0, 100);

  /// Logs through Firebase with parameters it can actually store.
  ///
  /// Analytics keeps only string and number parameter values. A bool passes
  /// the native bridge as a boolean, which Analytics silently discards (and
  /// trips an assert in debug), so every bool is sent as 1 or 0 instead.
  Future<void> _logEvent({
    required String name,
    Map<String, Object>? parameters,
  }) =>
      _analytics.logEvent(
        name: name,
        parameters: parameters?.map(
          (key, value) => MapEntry(key, value is bool ? (value ? 1 : 0) : value),
        ),
      );

  Future<void> _safeLog(Future<void> Function() action) async {
    try {
      await action();
    } catch (e, st) {
      AppLogger.error('Firebase Analytics error', e, st);
    }
  }

  // Navigation
  // screen_class carries the name too. Left unset it falls back to the native
  // host (MainActivity / FlutterViewController), and every screen in the
  // default report collapses into one row.
  @override
  Future<void> trackScreenView({required String screenName}) =>
      _safeLog(() => _analytics.logScreenView(
        screenName: screenName,
        screenClass: screenName,
      ));

  // Auth
  @override
  Future<void> trackIntroShown() =>
      _safeLog(() => _logEvent(name: 'intro_shown'));

  @override
  Future<void> trackIntroSlideViewed({required int slide}) =>
      _safeLog(() => _logEvent(
        name: 'intro_slide_viewed',
        parameters: {'slide': slide},
      ));

  @override
  Future<void> trackIntroChoice({required String choice}) =>
      _safeLog(() => _logEvent(
        name: 'intro_choice',
        parameters: {'choice': choice},
      ));

  @override
  Future<void> trackIntroSeen() =>
      _safeLog(() => _logEvent(name: 'intro_seen'));

  @override
  Future<void> trackTermsAccepted() =>
      _safeLog(() => _logEvent(name: 'terms_accepted'));

  @override
  Future<void> trackSignUp({required String method}) =>
      _safeLog(() => _analytics.logSignUp(signUpMethod: method));

  @override
  Future<void> trackLogin({required String method}) =>
      _safeLog(() => _analytics.logLogin(loginMethod: method));

  @override
  Future<void> trackOnboardingCompleted({required String choice}) =>
      _safeLog(() => _logEvent(
        name: 'onboarding_completed',
        parameters: {'choice': choice},
      ));

  @override
  Future<void> trackAccountLinked() =>
      _safeLog(() => _logEvent(name: 'account_linked'));

  @override
  Future<void> trackLogout() =>
      _safeLog(() => _logEvent(name: 'logout'));

  @override
  Future<void> trackGuestStarted({required String source}) =>
      _safeLog(() => _logEvent(
        name: 'guest_started',
        parameters: {'source': source},
      ));

  @override
  Future<void> trackGuestConverted() =>
      _safeLog(() => _logEvent(name: 'guest_converted'));

  @override
  Future<void> trackAccountPromptShown({required String feature}) =>
      _safeLog(() => _logEvent(
        name: 'account_prompt_shown',
        parameters: {'feature': feature},
      ));

  // Trips
  @override
  Future<void> trackTripCreated({required String source, bool isFirst = false}) =>
      _safeLog(() => _logEvent(
        name: 'trip_created',
        parameters: {'source': source, 'is_first': isFirst},
      ));

  @override
  Future<void> trackTripUpdated() =>
      _safeLog(() => _logEvent(name: 'trip_updated'));

  @override
  Future<void> trackTripDeleted() =>
      _safeLog(() => _logEvent(name: 'trip_deleted'));

  @override
  Future<void> trackTripSearch({required bool hasResults}) =>
      _safeLog(() => _logEvent(
        name: 'trip_search',
        parameters: {'has_results': hasResults},
      ));

  @override
  Future<void> trackTripFilterApplied({required String filterType}) =>
      _safeLog(() => _logEvent(
        name: 'trip_filter_applied',
        parameters: {'filter_type': filterType},
      ));

  @override
  Future<void> trackTripSectionViewed({required String section}) =>
      _safeLog(() => _logEvent(
        name: 'trip_section_viewed',
        parameters: {'section': section},
      ));

  // Content
  @override
  Future<void> trackActivityCreated({required String category}) =>
      _safeLog(() => _logEvent(
        name: 'activity_created',
        parameters: {'category': category},
      ));

  @override
  Future<void> trackExpenseCreated({
    required String category,
    required String currency,
  }) =>
      _safeLog(() => _logEvent(
        name: 'expense_created',
        parameters: {'category': category, 'currency': currency},
      ));

  @override
  Future<void> trackMemoryUploaded({required String mediaType}) =>
      _safeLog(() => _logEvent(
        name: 'memory_uploaded',
        parameters: {'media_type': mediaType},
      ));

  @override
  Future<void> trackDocumentUploaded({required String type}) =>
      _safeLog(() => _logEvent(
        name: 'document_uploaded',
        parameters: {'type': type},
      ));

  @override
  Future<void> trackPackingItemCreated({required String category}) =>
      _safeLog(() => _logEvent(
        name: 'packing_item_created',
        parameters: {'category': category},
      ));

  @override
  Future<void> trackPackingItemToggled({required bool packed}) =>
      _safeLog(() => _logEvent(
        name: 'packing_item_toggled',
        parameters: {'packed': packed},
      ));

  // Templates
  @override
  Future<void> trackTemplateCreated({required String source}) =>
      _safeLog(() => _logEvent(
        name: 'template_created',
        parameters: {'source': source},
      ));

  @override
  Future<void> trackTemplateUsed({
    required String templateId,
    required bool isPublic,
  }) =>
      _safeLog(() => _logEvent(
        name: 'template_used',
        parameters: {'template_id': templateId, 'is_public': isPublic},
      ));

  @override
  Future<void> trackTemplateForked({required String templateId}) =>
      _safeLog(() => _logEvent(
        name: 'template_forked',
        parameters: {'template_id': templateId},
      ));

  @override
  Future<void> trackTemplateGallerySearched({required String category}) =>
      _safeLog(() => _logEvent(
        name: 'template_gallery_searched',
        parameters: {'category': category},
      ));

  // Sharing
  @override
  Future<void> trackTripShared({required String permission}) =>
      _safeLog(() => _logEvent(
        name: 'trip_shared',
        parameters: {'permission': permission},
      ));

  @override
  Future<void> trackSharePermissionChanged({required String newPermission}) =>
      _safeLog(() => _logEvent(
        name: 'share_permission_changed',
        parameters: {'new_permission': newPermission},
      ));

  @override
  Future<void> trackShareRevoked() =>
      _safeLog(() => _logEvent(name: 'share_revoked'));

  @override
  Future<void> trackInviteAccepted() =>
      _safeLog(() => _logEvent(name: 'invite_accepted'));

  @override
  Future<void> trackInviteDeclined() =>
      _safeLog(() => _logEvent(name: 'invite_declined'));

  // Subscription
  @override
  Future<void> trackPaywallShown({
    required String featureName,
    bool hasTrial = false,
  }) =>
      // Firebase accepts only string and number values, so the flag goes as 1/0.
      _safeLog(() => _logEvent(
        name: 'paywall_shown',
        parameters: {'feature_name': featureName, 'has_trial': hasTrial ? 1 : 0},
      ));

  @override
  Future<void> trackPurchaseInitiated({
    required String plan,
    bool hasTrial = false,
  }) =>
      _safeLog(() => _logEvent(
        name: 'purchase_initiated',
        parameters: {'plan': plan, 'has_trial': hasTrial ? 1 : 0},
      ));

  @override
  Future<void> trackPurchaseCompleted({required String plan}) =>
      _safeLog(() => _logEvent(
        name: 'purchase_completed',
        parameters: {'plan': plan},
      ));

  @override
  Future<void> trackPurchaseFailed({
    required String plan,
    required String error,
  }) =>
      _safeLog(() => _logEvent(
        name: 'purchase_failed',
        parameters: {'plan': plan, 'error': _paramValue(error)},
      ));

  @override
  Future<void> trackRestoreInitiated() =>
      _safeLog(() => _logEvent(name: 'restore_initiated'));

  @override
  Future<void> trackRestoreCompleted({required int restored}) =>
      _safeLog(() => _logEvent(
        name: 'restore_completed',
        parameters: {'restored': restored},
      ));

  @override
  Future<void> trackRestoreFailed({required String error}) =>
      _safeLog(() => _logEvent(
        name: 'restore_failed',
        parameters: {'error': _paramValue(error)},
      ));

  // Achievements
  @override
  Future<void> trackAchievementEarned({
    required String achievementId,
    required String type,
  }) =>
      _safeLog(() => _logEvent(
        name: 'achievement_earned',
        parameters: {'achievement_id': achievementId, 'type': type},
      ));

  @override
  Future<void> trackAchievementsViewed() =>
      _safeLog(() => _logEvent(name: 'achievements_viewed'));

  @override
  Future<void> trackLeaderboardViewed() =>
      _safeLog(() => _logEvent(name: 'leaderboard_viewed'));

  // Statistics
  @override
  Future<void> trackStatisticsViewed() =>
      _safeLog(() => _logEvent(name: 'statistics_viewed'));

  @override
  Future<void> trackYearInReviewViewed({required int year}) =>
      _safeLog(() => _logEvent(
        name: 'year_in_review_viewed',
        parameters: {'year': year},
      ));

  // Ads
  @override
  Future<void> trackRewardedEarned({required String featureName}) =>
      _safeLog(() => _logEvent(
        name: 'rewarded_earned',
        parameters: {'feature_name': featureName},
      ));

  @override
  Future<void> trackTemporaryUnlock({
    required String featureName,
    required int hours,
  }) =>
      _safeLog(() => _logEvent(
        name: 'temporary_unlock',
        parameters: {'feature_name': featureName, 'hours': hours},
      ));

  @override
  Future<void> trackAdRevenue({
    required String format,
    required double valueMicros,
    required String currency,
    required int precision,
  }) =>
      _safeLog(() => _logEvent(
        name: 'ad_revenue',
        parameters: {
          'format': format,
          // Firebase stores value in standard currency units; AdMob reports micros.
          'value': valueMicros / 1000000.0,
          'value_micros': valueMicros,
          'currency': currency,
          'precision': precision,
        },
      ));

  // Settings
  @override
  Future<void> trackDarkModeToggled({required bool enabled}) =>
      _safeLog(() => _logEvent(
        name: 'dark_mode_toggled',
        parameters: {'enabled': enabled},
      ));

  @override
  Future<void> trackNotificationPermission({required bool granted}) =>
      _safeLog(() => _logEvent(
        name: 'notification_permission',
        parameters: {'granted': granted},
      ));

  @override
  Future<void> trackLocalReminderScheduled({required String type}) =>
      _safeLog(() => _logEvent(
        name: 'local_reminder_scheduled',
        parameters: {'type': type},
      ));

  @override
  Future<void> trackNotificationOpened({required String type, required bool local}) =>
      _safeLog(() => _logEvent(
        name: 'notification_opened',
        parameters: {'type': _paramValue(type), 'local': local},
      ));

  @override
  Future<void> trackReviewPromptShown({required String trigger}) =>
      _safeLog(() => _logEvent(
        name: 'review_prompt_shown',
        parameters: {'trigger': trigger},
      ));

  // User properties
  @override
  Future<void> setUserId(String? id) =>
      _safeLog(() => _analytics.setUserId(id: id));

  @override
  Future<void> setUserProperty({required String name, required String? value}) =>
      _safeLog(() => _analytics.setUserProperty(name: name, value: value));
}

// ─────────────────────────────────────────────────────────────────
// Logger Analytics Client (debug only)
// ─────────────────────────────────────────────────────────────────

class LoggerAnalyticsClient implements AnalyticsClient {
  void _log(String event, [Map<String, Object?>? params]) {
    final paramStr = params != null && params.isNotEmpty ? ' $params' : '';
    AppLogger.info('ANALYTICS: $event$paramStr');
  }

  // Navigation
  @override
  Future<void> trackScreenView({required String screenName}) async =>
      _log('screen_view', {'screen_name': screenName});

  // Auth
  @override
  Future<void> trackIntroShown() async => _log('intro_shown');

  @override
  Future<void> trackIntroSlideViewed({required int slide}) async =>
      _log('intro_slide_viewed', {'slide': slide});

  @override
  Future<void> trackIntroChoice({required String choice}) async =>
      _log('intro_choice', {'choice': choice});

  @override
  Future<void> trackIntroSeen() async => _log('intro_seen');

  @override
  Future<void> trackTermsAccepted() async => _log('terms_accepted');

  @override
  Future<void> trackSignUp({required String method}) async =>
      _log('sign_up', {'method': method});

  @override
  Future<void> trackLogin({required String method}) async =>
      _log('login', {'method': method});

  @override
  Future<void> trackOnboardingCompleted({required String choice}) async =>
      _log('onboarding_completed', {'choice': choice});

  @override
  Future<void> trackAccountLinked() async => _log('account_linked');

  @override
  Future<void> trackLogout() async => _log('logout');

  @override
  Future<void> trackGuestStarted({required String source}) async =>
      _log('guest_started', {'source': source});

  @override
  Future<void> trackGuestConverted() async => _log('guest_converted');

  @override
  Future<void> trackAccountPromptShown({required String feature}) async =>
      _log('account_prompt_shown', {'feature': feature});

  // Trips
  @override
  Future<void> trackTripCreated({required String source, bool isFirst = false}) async =>
      _log('trip_created', {'source': source, 'is_first': isFirst});

  @override
  Future<void> trackTripUpdated() async => _log('trip_updated');

  @override
  Future<void> trackTripDeleted() async => _log('trip_deleted');

  @override
  Future<void> trackTripSearch({required bool hasResults}) async =>
      _log('trip_search', {'has_results': hasResults});

  @override
  Future<void> trackTripFilterApplied({required String filterType}) async =>
      _log('trip_filter_applied', {'filter_type': filterType});

  @override
  Future<void> trackTripSectionViewed({required String section}) async =>
      _log('trip_section_viewed', {'section': section});

  // Content
  @override
  Future<void> trackActivityCreated({required String category}) async =>
      _log('activity_created', {'category': category});

  @override
  Future<void> trackExpenseCreated({
    required String category,
    required String currency,
  }) async =>
      _log('expense_created', {'category': category, 'currency': currency});

  @override
  Future<void> trackMemoryUploaded({required String mediaType}) async =>
      _log('memory_uploaded', {'media_type': mediaType});

  @override
  Future<void> trackDocumentUploaded({required String type}) async =>
      _log('document_uploaded', {'type': type});

  @override
  Future<void> trackPackingItemCreated({required String category}) async =>
      _log('packing_item_created', {'category': category});

  @override
  Future<void> trackPackingItemToggled({required bool packed}) async =>
      _log('packing_item_toggled', {'packed': packed});

  // Templates
  @override
  Future<void> trackTemplateCreated({required String source}) async =>
      _log('template_created', {'source': source});

  @override
  Future<void> trackTemplateUsed({
    required String templateId,
    required bool isPublic,
  }) async =>
      _log('template_used', {'template_id': templateId, 'is_public': isPublic});

  @override
  Future<void> trackTemplateForked({required String templateId}) async =>
      _log('template_forked', {'template_id': templateId});

  @override
  Future<void> trackTemplateGallerySearched({required String category}) async =>
      _log('template_gallery_searched', {'category': category});

  // Sharing
  @override
  Future<void> trackTripShared({required String permission}) async =>
      _log('trip_shared', {'permission': permission});

  @override
  Future<void> trackSharePermissionChanged({
    required String newPermission,
  }) async =>
      _log('share_permission_changed', {'new_permission': newPermission});

  @override
  Future<void> trackShareRevoked() async => _log('share_revoked');

  @override
  Future<void> trackInviteAccepted() async => _log('invite_accepted');

  @override
  Future<void> trackInviteDeclined() async => _log('invite_declined');

  // Subscription
  @override
  Future<void> trackPaywallShown({
    required String featureName,
    bool hasTrial = false,
  }) async =>
      _log('paywall_shown', {'feature_name': featureName, 'has_trial': hasTrial});

  @override
  Future<void> trackPurchaseInitiated({
    required String plan,
    bool hasTrial = false,
  }) async =>
      _log('purchase_initiated', {'plan': plan, 'has_trial': hasTrial});

  @override
  Future<void> trackPurchaseCompleted({required String plan}) async =>
      _log('purchase_completed', {'plan': plan});

  @override
  Future<void> trackPurchaseFailed({
    required String plan,
    required String error,
  }) async =>
      _log('purchase_failed', {'plan': plan, 'error': error});

  @override
  Future<void> trackRestoreInitiated() async => _log('restore_initiated');

  @override
  Future<void> trackRestoreCompleted({required int restored}) async =>
      _log('restore_completed', {'restored': restored});

  @override
  Future<void> trackRestoreFailed({required String error}) async =>
      _log('restore_failed', {'error': error});

  // Achievements
  @override
  Future<void> trackAchievementEarned({
    required String achievementId,
    required String type,
  }) async =>
      _log('achievement_earned', {
        'achievement_id': achievementId,
        'type': type,
      });

  @override
  Future<void> trackAchievementsViewed() async =>
      _log('achievements_viewed');

  @override
  Future<void> trackLeaderboardViewed() async => _log('leaderboard_viewed');

  // Statistics
  @override
  Future<void> trackStatisticsViewed() async => _log('statistics_viewed');

  @override
  Future<void> trackYearInReviewViewed({required int year}) async =>
      _log('year_in_review_viewed', {'year': year});

  // Ads
  @override
  Future<void> trackRewardedEarned({required String featureName}) async =>
      _log('rewarded_earned', {'feature_name': featureName});

  @override
  Future<void> trackTemporaryUnlock({
    required String featureName,
    required int hours,
  }) async =>
      _log('temporary_unlock', {'feature_name': featureName, 'hours': hours});

  @override
  Future<void> trackAdRevenue({
    required String format,
    required double valueMicros,
    required String currency,
    required int precision,
  }) async =>
      _log('ad_revenue', {
        'format': format,
        'value': valueMicros / 1000000.0,
        'currency': currency,
        'precision': precision,
      });

  // Settings
  @override
  Future<void> trackDarkModeToggled({required bool enabled}) async =>
      _log('dark_mode_toggled', {'enabled': enabled});

  @override
  Future<void> trackNotificationPermission({required bool granted}) async =>
      _log('notification_permission', {'granted': granted});

  @override
  Future<void> trackLocalReminderScheduled({required String type}) async =>
      _log('local_reminder_scheduled', {'type': type});

  @override
  Future<void> trackNotificationOpened({required String type, required bool local}) async =>
      _log('notification_opened', {'type': type, 'local': local});

  @override
  Future<void> trackReviewPromptShown({required String trigger}) async =>
      _log('review_prompt_shown', {'trigger': trigger});

  // User properties
  @override
  Future<void> setUserId(String? id) async =>
      _log('set_user_id', {'id': id});

  @override
  Future<void> setUserProperty({
    required String name,
    required String? value,
  }) async =>
      _log('set_user_property', {'name': name, 'value': value});
}

// ─────────────────────────────────────────────────────────────────
// Analytics Facade
// ─────────────────────────────────────────────────────────────────

class AnalyticsFacade implements AnalyticsClient {
  AnalyticsFacade(this._clients);

  final List<AnalyticsClient> _clients;

  void _dispatch(Future<void> Function(AnalyticsClient c) action) {
    for (final client in _clients) {
      unawaited(
        action(client).catchError((Object e, StackTrace st) {
          AppLogger.error(
            'Analytics dispatch error for ${client.runtimeType}',
            e,
            st,
          );
        }),
      );
    }
  }

  // Navigation
  @override
  Future<void> trackScreenView({required String screenName}) async =>
      _dispatch((c) => c.trackScreenView(screenName: screenName));

  // Auth
  @override
  Future<void> trackIntroShown() async =>
      _dispatch((c) => c.trackIntroShown());

  @override
  Future<void> trackIntroSlideViewed({required int slide}) async =>
      _dispatch((c) => c.trackIntroSlideViewed(slide: slide));

  @override
  Future<void> trackIntroChoice({required String choice}) async =>
      _dispatch((c) => c.trackIntroChoice(choice: choice));

  @override
  Future<void> trackIntroSeen() async =>
      _dispatch((c) => c.trackIntroSeen());

  @override
  Future<void> trackTermsAccepted() async =>
      _dispatch((c) => c.trackTermsAccepted());

  @override
  Future<void> trackSignUp({required String method}) async =>
      _dispatch((c) => c.trackSignUp(method: method));

  @override
  Future<void> trackLogin({required String method}) async =>
      _dispatch((c) => c.trackLogin(method: method));

  @override
  Future<void> trackOnboardingCompleted({required String choice}) async =>
      _dispatch((c) => c.trackOnboardingCompleted(choice: choice));

  @override
  Future<void> trackAccountLinked() async =>
      _dispatch((c) => c.trackAccountLinked());

  @override
  Future<void> trackLogout() async =>
      _dispatch((c) => c.trackLogout());

  @override
  Future<void> trackGuestStarted({required String source}) async =>
      _dispatch((c) => c.trackGuestStarted(source: source));

  @override
  Future<void> trackGuestConverted() async =>
      _dispatch((c) => c.trackGuestConverted());

  @override
  Future<void> trackAccountPromptShown({required String feature}) async =>
      _dispatch((c) => c.trackAccountPromptShown(feature: feature));

  // Trips
  @override
  Future<void> trackTripCreated({required String source, bool isFirst = false}) async =>
      _dispatch((c) => c.trackTripCreated(source: source, isFirst: isFirst));

  @override
  Future<void> trackTripUpdated() async =>
      _dispatch((c) => c.trackTripUpdated());

  @override
  Future<void> trackTripDeleted() async =>
      _dispatch((c) => c.trackTripDeleted());

  @override
  Future<void> trackTripSearch({required bool hasResults}) async =>
      _dispatch((c) => c.trackTripSearch(hasResults: hasResults));

  @override
  Future<void> trackTripFilterApplied({required String filterType}) async =>
      _dispatch((c) => c.trackTripFilterApplied(filterType: filterType));

  @override
  Future<void> trackTripSectionViewed({required String section}) async =>
      _dispatch((c) => c.trackTripSectionViewed(section: section));

  // Content
  @override
  Future<void> trackActivityCreated({required String category}) async =>
      _dispatch((c) => c.trackActivityCreated(category: category));

  @override
  Future<void> trackExpenseCreated({
    required String category,
    required String currency,
  }) async =>
      _dispatch(
        (c) => c.trackExpenseCreated(category: category, currency: currency),
      );

  @override
  Future<void> trackMemoryUploaded({required String mediaType}) async =>
      _dispatch((c) => c.trackMemoryUploaded(mediaType: mediaType));

  @override
  Future<void> trackDocumentUploaded({required String type}) async =>
      _dispatch((c) => c.trackDocumentUploaded(type: type));

  @override
  Future<void> trackPackingItemCreated({required String category}) async =>
      _dispatch((c) => c.trackPackingItemCreated(category: category));

  @override
  Future<void> trackPackingItemToggled({required bool packed}) async =>
      _dispatch((c) => c.trackPackingItemToggled(packed: packed));

  // Templates
  @override
  Future<void> trackTemplateCreated({required String source}) async =>
      _dispatch((c) => c.trackTemplateCreated(source: source));

  @override
  Future<void> trackTemplateUsed({
    required String templateId,
    required bool isPublic,
  }) async =>
      _dispatch(
        (c) => c.trackTemplateUsed(templateId: templateId, isPublic: isPublic),
      );

  @override
  Future<void> trackTemplateForked({required String templateId}) async =>
      _dispatch((c) => c.trackTemplateForked(templateId: templateId));

  @override
  Future<void> trackTemplateGallerySearched({required String category}) async =>
      _dispatch((c) => c.trackTemplateGallerySearched(category: category));

  // Sharing
  @override
  Future<void> trackTripShared({required String permission}) async =>
      _dispatch((c) => c.trackTripShared(permission: permission));

  @override
  Future<void> trackSharePermissionChanged({
    required String newPermission,
  }) async =>
      _dispatch(
        (c) => c.trackSharePermissionChanged(newPermission: newPermission),
      );

  @override
  Future<void> trackShareRevoked() async =>
      _dispatch((c) => c.trackShareRevoked());

  @override
  Future<void> trackInviteAccepted() async =>
      _dispatch((c) => c.trackInviteAccepted());

  @override
  Future<void> trackInviteDeclined() async =>
      _dispatch((c) => c.trackInviteDeclined());

  // Subscription
  @override
  Future<void> trackPaywallShown({
    required String featureName,
    bool hasTrial = false,
  }) async =>
      _dispatch((c) =>
          c.trackPaywallShown(featureName: featureName, hasTrial: hasTrial));

  @override
  Future<void> trackPurchaseInitiated({
    required String plan,
    bool hasTrial = false,
  }) async =>
      _dispatch((c) => c.trackPurchaseInitiated(plan: plan, hasTrial: hasTrial));

  @override
  Future<void> trackPurchaseCompleted({required String plan}) async =>
      _dispatch((c) => c.trackPurchaseCompleted(plan: plan));

  @override
  Future<void> trackPurchaseFailed({
    required String plan,
    required String error,
  }) async =>
      _dispatch((c) => c.trackPurchaseFailed(plan: plan, error: error));

  @override
  Future<void> trackRestoreInitiated() async =>
      _dispatch((c) => c.trackRestoreInitiated());

  @override
  Future<void> trackRestoreCompleted({required int restored}) async =>
      _dispatch((c) => c.trackRestoreCompleted(restored: restored));

  @override
  Future<void> trackRestoreFailed({required String error}) async =>
      _dispatch((c) => c.trackRestoreFailed(error: error));

  // Achievements
  @override
  Future<void> trackAchievementEarned({
    required String achievementId,
    required String type,
  }) async =>
      _dispatch(
        (c) => c.trackAchievementEarned(
          achievementId: achievementId,
          type: type,
        ),
      );

  @override
  Future<void> trackAchievementsViewed() async =>
      _dispatch((c) => c.trackAchievementsViewed());

  @override
  Future<void> trackLeaderboardViewed() async =>
      _dispatch((c) => c.trackLeaderboardViewed());

  // Statistics
  @override
  Future<void> trackStatisticsViewed() async =>
      _dispatch((c) => c.trackStatisticsViewed());

  @override
  Future<void> trackYearInReviewViewed({required int year}) async =>
      _dispatch((c) => c.trackYearInReviewViewed(year: year));

  // Ads
  @override
  Future<void> trackRewardedEarned({required String featureName}) async =>
      _dispatch((c) => c.trackRewardedEarned(featureName: featureName));

  @override
  Future<void> trackTemporaryUnlock({
    required String featureName,
    required int hours,
  }) async =>
      _dispatch(
        (c) => c.trackTemporaryUnlock(featureName: featureName, hours: hours),
      );

  @override
  Future<void> trackAdRevenue({
    required String format,
    required double valueMicros,
    required String currency,
    required int precision,
  }) async =>
      _dispatch(
        (c) => c.trackAdRevenue(
          format: format,
          valueMicros: valueMicros,
          currency: currency,
          precision: precision,
        ),
      );

  // Settings
  @override
  Future<void> trackDarkModeToggled({required bool enabled}) async =>
      _dispatch((c) => c.trackDarkModeToggled(enabled: enabled));

  @override
  Future<void> trackNotificationPermission({required bool granted}) async =>
      _dispatch((c) => c.trackNotificationPermission(granted: granted));

  @override
  Future<void> trackLocalReminderScheduled({required String type}) async =>
      _dispatch((c) => c.trackLocalReminderScheduled(type: type));

  @override
  Future<void> trackNotificationOpened({required String type, required bool local}) async =>
      _dispatch((c) => c.trackNotificationOpened(type: type, local: local));

  @override
  Future<void> trackReviewPromptShown({required String trigger}) async =>
      _dispatch((c) => c.trackReviewPromptShown(trigger: trigger));

  // User properties
  @override
  Future<void> setUserId(String? id) async =>
      _dispatch((c) => c.setUserId(id));

  @override
  Future<void> setUserProperty({
    required String name,
    required String? value,
  }) async =>
      _dispatch((c) => c.setUserProperty(name: name, value: value));
}
