import 'package:flutter/material.dart';
import '../models/recipe_model.dart';
import '../screens/cook_mode_paywall_screen.dart';
import '../services/analytics_service.dart';
import '../services/favorites_service.dart';
import '../services/purchase_service.dart';

/// Toggles a recipe's saved state, but once a free user is at the save limit,
/// adding another shows the unlock offer instead. Un-saving is always allowed,
/// and people who already have more than the limit keep what they saved.
Future<void> toggleSaveGated(BuildContext context, Recipe recipe) async {
  final adding = !FavoritesService.isFavorite(recipe.slug);
  final purchases = PurchaseService.instance;
  final atLimit = FavoritesService.favoritesNotifier.value.length >=
      FavoritesService.freeSaveLimit;

  if (!adding || purchases.isPurchased || !atLimit) {
    await FavoritesService.toggleFavorite(recipe.slug);
    return;
  }

  // Live StoreKit price only; no number if it hasn't loaded.
  final livePrice = purchases.product?.price;
  final oneTime = livePrice == null
      ? 'as a one-time purchase'
      : 'for $livePrice, one time';
  AnalyticsService.saveLimitShown(recipe.name);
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
            const Icon(Icons.favorite, color: Color(0xFFF58220), size: 30),
            const SizedBox(height: 12),
            Text(
              "You've saved ${FavoritesService.freeSaveLimit} recipes",
              style: const TextStyle(
                  color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Unlock unlimited saved recipes, hands-free Cook Mode and PDF '
              'export $oneTime.',
              style: const TextStyle(
                  color: Colors.white70, fontSize: 15, height: 1.4),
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
                child: const Text('Unlock everything',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(sheetContext, false),
                child: const Text('Not now',
                    style: TextStyle(color: Colors.white54)),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  if (unlock != true || !context.mounted) return;
  AnalyticsService.saveLimitTapped(recipe.name);
  final bought = await Navigator.push<bool>(
    context,
    MaterialPageRoute(builder: (_) => const CookModePaywallScreen()),
  );
  if (bought == true || purchases.isPurchased) {
    await FavoritesService.toggleFavorite(recipe.slug);
  }
}
