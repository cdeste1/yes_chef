import 'package:flutter/material.dart';
import '../models/recipe_model.dart';
import '../services/purchase_service.dart';

/// Small "Cook Mode" chip overlaid on recipe images. Surfaces the premium
/// feature before a recipe is even opened. Hidden for buyers and for recipes
/// with nothing to cook through.
class CookModeBadge extends StatelessWidget {
  final Recipe recipe;
  const CookModeBadge({super.key, required this.recipe});

  @override
  Widget build(BuildContext context) {
    if (!recipe.hasCookableSteps) return const SizedBox.shrink();
    // Listen so the badge disappears the moment a purchase or restore lands,
    // even on cards in screens that stay mounted underneath the paywall.
    return ListenableBuilder(
      listenable: PurchaseService.instance,
      builder: (context, _) => PurchaseService.instance.isPurchased
          ? const SizedBox.shrink()
          : _chip(),
    );
  }

  Widget _chip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF58220),
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.mic, size: 13, color: Colors.white),
          SizedBox(width: 3),
          Text('Cook Mode',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
