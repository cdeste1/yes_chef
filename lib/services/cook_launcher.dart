import 'package:flutter/material.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/recipe_model.dart';
import '../screens/cook_mode_paywall_screen.dart';
import '../screens/cook_mode_screen.dart';
import '../widgets/save_gate.dart';
import 'analytics_service.dart';
import 'cook_progress.dart';
import 'favorites_service.dart';
import 'purchase_service.dart';

/// Opens Cook Mode from any screen.
///
/// Cook Mode is free once, for one recipe, and then a single non-consumable
/// purchase. Every button that leads here says so ("Your first cook is free"),
/// so there is no pop-up in between. The free cook counts once three steps are
/// done, so someone who only looks, or backs out early, still has it. Closing it
/// keeps their place, and coming back to that same free cook stays free.
Future<void> openCookMode(
  BuildContext context,
  Recipe recipe, {
  required String source,
}) async {
  AnalyticsService.cookModeButtonTapped(recipe.name, source: source);
  final purchases = PurchaseService.instance;
  final unfinished = CookProgress.of(recipe);

  if (!purchases.isPurchased &&
      purchases.freeUseUsed &&
      !(unfinished?.free ?? false)) {
    AnalyticsService.cookModePaywallShown(recipe.name);
    final unlocked = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const CookModePaywallScreen()),
    );
    if (unlocked != true || !purchases.isPurchased) return;
  }

  final wasFreeUse = !purchases.isPurchased;
  AnalyticsService.cookModeOpened(recipe.name, wasFreeUse: wasFreeUse);
  if (!context.mounted) return;
  // CookModeScreen pops with true only when the user steps past the last
  // step; backing out early returns null, so we don't prompt people who
  // bailed halfway.
  final finished = await Navigator.push<bool>(
    context,
    MaterialPageRoute<bool>(
      builder: (_) => CookModeScreen(
        recipe: recipe,
        startAt: unfinished?.step ?? 0,
        onStep: (step) => CookProgress.save(recipe, step, free: wasFreeUse),
        onUnderWay: !wasFreeUse || purchases.freeUseUsed
            ? null
            : () {
                AnalyticsService.cookModeFreeUseCounted(recipe.name);
                purchases.markFreeUseUsed();
              },
      ),
    ),
  );
  if (finished == true) await CookProgress.clear();
  if (finished == true && context.mounted) {
    await _afterFinishedCook(context, recipe, wasFreeUse: wasFreeUse);
  }
}

const String _completedCountKey = 'cook_mode_completed_count';
const String _reviewAskedKey = 'review_requested';

// Runs once per completed cook, at the moment of peak satisfaction. At most
// one prompt fires: the unlock offer (non-buyers) or the App Store rating
// (buyers, from their 2nd finished cook). The save-recipe nudge is a quiet
// snackbar and only shows when no rating prompt did.
Future<void> _afterFinishedCook(
  BuildContext context,
  Recipe recipe, {
  required bool wasFreeUse,
}) async {
  AnalyticsService.cookModeCompleted(recipe.name, wasFreeUse: wasFreeUse);

  var count = 1;
  var alreadyAsked = false;
  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
    count = (prefs.getInt(_completedCountKey) ?? 0) + 1;
    await prefs.setInt(_completedCountKey, count);
    alreadyAsked = prefs.getBool(_reviewAskedKey) ?? false;
  } catch (_) {}
  if (!context.mounted) return;

  var requestedReview = false;
  if (!PurchaseService.instance.isPurchased) {
    await _showPostFreePrompt(context, recipe);
  } else if (count >= 2 && !alreadyAsked) {
    try {
      final review = InAppReview.instance;
      if (await review.isAvailable()) {
        await prefs?.setBool(_reviewAskedKey, true);
        AnalyticsService.reviewRequested(count);
        await review.requestReview();
        requestedReview = true;
      }
    } catch (_) {}
  }

  if (!requestedReview &&
      context.mounted &&
      !FavoritesService.isFavorite(recipe.slug)) {
    AnalyticsService.saveNudgeShown(recipe.name);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Nice cook! Save this recipe for next time?'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Save',
          onPressed: () {
            AnalyticsService.saveNudgeTapped(recipe.name);
            if (context.mounted) toggleSaveGated(context, recipe);
          },
        ),
      ),
    );
  }
}

Future<void> _showPostFreePrompt(BuildContext context, Recipe recipe) async {
  // Live StoreKit price only; no number if it hasn't loaded.
  final livePrice = PurchaseService.instance.product?.price;
  final oneTime = livePrice == null
      ? 'as a one-time purchase'
      : 'for $livePrice, one time';
  AnalyticsService.postFreePromptShown(recipe.name);
  final unlock = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: const Color(0xFF1E1E1E),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Liked cooking hands-free?',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'That was your free cook. Unlock unlimited Cook Mode and PDF '
              'export $oneTime.',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 15,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF58220),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => Navigator.pop(sheetContext, true),
                child: const Text(
                  'Unlock Cook Mode',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(sheetContext, false),
                child: const Text(
                  'Maybe later',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  if (unlock == true && context.mounted) {
    AnalyticsService.postFreePromptTapped(recipe.name);
    AnalyticsService.cookModePaywallShown(recipe.name);
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const CookModePaywallScreen()),
    );
  } else {
    AnalyticsService.postFreePromptDismissed(recipe.name);
  }
}

