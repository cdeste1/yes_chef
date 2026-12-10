import 'package:posthog_flutter/posthog_flutter.dart';

/// Thin wrapper around PostHog so call sites fire named events instead of
/// touching the SDK directly — keeps event names consolidated in one place
/// and makes it obvious at a glance which events exist across the app.
///
/// Autocapture (screen views, taps) is enabled via PosthogConfig in init(),
/// so this only needs to cover events autocapture can't infer — Cook Mode's
/// purchase funnel being the main one, since "a button was tapped" doesn't
/// tell you whether that tap resulted in a sale.
class AnalyticsService {
  AnalyticsService._();

  static Future<void> init() async {
    final config = PostHogConfig('phc_qeCdkTwbRZK4rUKGT8JHA5KbYXEg4d2cJ5AABLVYVYWA')
      ..host = 'https://us.i.posthog.com'
      ..captureApplicationLifecycleEvents = true;
    await Posthog().setup(config);
  }

  static void recipeViewed(String recipeName) {
    Posthog().capture(
      eventName: 'recipe_viewed',
      properties: {'recipe_name': recipeName},
    );
  }

  static void cookModeOpened(String recipeName, {required bool wasFreeUse}) {
    Posthog().capture(
      eventName: 'cook_mode_opened',
      properties: {'recipe_name': recipeName, 'was_free_use': wasFreeUse},
    );
  }

  // Discovery funnel: button seen -> button/teaser tapped -> cook_mode_opened
  // -> paywall. These exist because the first two weeks showed ~1 Cook Mode
  // open total, i.e. the paywall was unreachable, not unconvincing.
  static void cookModeButtonSeen(String recipeName) {
    Posthog().capture(
      eventName: 'cook_mode_button_seen',
      properties: {'recipe_name': recipeName},
    );
  }

  static void cookModeButtonTapped(String recipeName, {required String source}) {
    Posthog().capture(
      eventName: 'cook_mode_button_tapped',
      properties: {'recipe_name': recipeName, 'source': source},
    );
  }

  static void cookModeTeaserShown(String recipeName) {
    Posthog().capture(
      eventName: 'cook_mode_teaser_shown',
      properties: {'recipe_name': recipeName},
    );
  }

  static void cookModeTeaserTapped(String recipeName) {
    Posthog().capture(
      eventName: 'cook_mode_teaser_tapped',
      properties: {'recipe_name': recipeName},
    );
  }

  static void cookModeTeaserDismissed(String recipeName) {
    Posthog().capture(
      eventName: 'cook_mode_teaser_dismissed',
      properties: {'recipe_name': recipeName},
    );
  }

  static void cookModeCompleted(String recipeName, {required bool wasFreeUse}) {
    Posthog().capture(
      eventName: 'cook_mode_completed',
      properties: {'recipe_name': recipeName, 'was_free_use': wasFreeUse},
    );
  }

  static void postFreePromptShown(String recipeName) {
    Posthog().capture(
      eventName: 'cook_mode_post_free_prompt_shown',
      properties: {'recipe_name': recipeName},
    );
  }

  static void postFreePromptTapped(String recipeName) {
    Posthog().capture(
      eventName: 'cook_mode_post_free_prompt_tapped',
      properties: {'recipe_name': recipeName},
    );
  }

  static void postFreePromptDismissed(String recipeName) {
    Posthog().capture(
      eventName: 'cook_mode_post_free_prompt_dismissed',
      properties: {'recipe_name': recipeName},
    );
  }

  static void menuOfferTapped() {
    Posthog().capture(eventName: 'cook_mode_menu_offer_tapped');
  }

  static void reviewRequested(int completedCooks) {
    Posthog().capture(
      eventName: 'review_requested',
      properties: {'completed_cooks': completedCooks},
    );
  }

  static void saveNudgeShown(String recipeName) {
    Posthog().capture(
      eventName: 'save_nudge_shown',
      properties: {'recipe_name': recipeName},
    );
  }

  static void saveNudgeTapped(String recipeName) {
    Posthog().capture(
      eventName: 'save_nudge_tapped',
      properties: {'recipe_name': recipeName},
    );
  }

  static void saveLimitShown(String recipeName) {
    Posthog().capture(
      eventName: 'save_limit_shown',
      properties: {'recipe_name': recipeName},
    );
  }

  static void saveLimitTapped(String recipeName) {
    Posthog().capture(
      eventName: 'save_limit_tapped',
      properties: {'recipe_name': recipeName},
    );
  }

  static void substitutionViewed(String ingredient) {
    Posthog().capture(
      eventName: 'substitution_viewed',
      properties: {'ingredient': ingredient},
    );
  }

  static void substitutionUnlockTapped(String ingredient) {
    Posthog().capture(
      eventName: 'substitution_unlock_tapped',
      properties: {'ingredient': ingredient},
    );
  }

  static void cookModePaywallShown(String recipeName) {
    Posthog().capture(
      eventName: 'cook_mode_paywall_shown',
      properties: {'recipe_name': recipeName},
    );
  }

  // Between paywall_shown and purchased: without these, a drop at the
  // paywall can't be told apart (never tapped Buy vs. cancelled the Apple
  // sheet vs. payment error).
  static void cookModePurchaseStarted() {
    Posthog().capture(eventName: 'cook_mode_purchase_started');
  }

  static void cookModePurchaseCanceled() {
    Posthog().capture(eventName: 'cook_mode_purchase_canceled');
  }

  static void cookModePurchaseFailed(String message) {
    Posthog().capture(
      eventName: 'cook_mode_purchase_failed',
      properties: {'error': message},
    );
  }

  // Redeem-code unlocks (comps, contributors, testers) are NOT sales. Kept as
  // a separate event so cook_mode_purchased stays a clean count of paid
  // App Store purchases.
  static void cookModeCodeRedeemed() {
    Posthog().capture(eventName: 'cook_mode_code_redeemed');
  }

  static void cookModePurchased({
    required String productId,
    String? price,
    String? currency,
    double? rawPrice,
  }) {
    Posthog().capture(
      eventName: 'cook_mode_purchased',
      properties: {
        'product_id': productId,
        if (price != null) 'price': price,
        if (currency != null) 'currency': currency,
        // Numeric so PostHog can SUM it (revenue) in insights.
        if (rawPrice != null) 'revenue': rawPrice,
      },
    );
  }

  static void cookModeRestored() {
    Posthog().capture(eventName: 'cook_mode_restored');
  }

  static void specialtyItemTapped(String itemName) {
    Posthog().capture(
      eventName: 'specialty_item_tapped',
      properties: {'item_name': itemName},
    );
  }
}
