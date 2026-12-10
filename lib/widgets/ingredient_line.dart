import 'package:flutter/material.dart';
import '../models/recipe_model.dart';
import '../screens/cook_mode_paywall_screen.dart';
import '../services/analytics_service.dart';
import '../services/purchase_service.dart';
import '../services/substitution_service.dart';

/// One ingredient row. If a curated swap exists, shows a small swap icon and
/// opens the substitution sheet on tap.
class IngredientLine extends StatelessWidget {
  final Ingredient ingredient;
  final TextStyle style;
  final double verticalPadding;

  const IngredientLine({
    super.key,
    required this.ingredient,
    required this.style,
    this.verticalPadding = 2,
  });

  static const Color _flame = Color(0xFFF58220);

  @override
  Widget build(BuildContext context) {
    final ing = ingredient;
    final text = '• '
        '${ing.quantity.isNotEmpty ? '${ing.quantity} - ' : ''}'
        '${ing.item}'
        '${ing.note.isNotEmpty ? ' (${ing.note})' : ''}';
    final entry = SubstitutionService.lookup(ing.item);

    if (entry == null) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: verticalPadding),
        child: Text(text, style: style),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      child: InkWell(
        onTap: () => showSubstitutionSheet(context, ing, entry),
        child: Text.rich(
          TextSpan(
            style: style,
            children: [
              TextSpan(text: '$text '),
              const WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(Icons.swap_horiz, size: 18, color: _flame),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everyone sees that a swap exists and the top suggestion's name; buyers get
/// every option with amounts and notes. Flip [showFullToEveryone] to make the
/// whole feature free.
const bool showFullToEveryone = false;

Future<void> showSubstitutionSheet(
    BuildContext context, Ingredient ing, SubstitutionEntry entry) {
  AnalyticsService.substitutionViewed(ing.item);
  final unlocked =
      showFullToEveryone || PurchaseService.instance.isPurchased;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1E1E1E),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Can\'t find ${ing.item}?',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text('Swap ideas, best first',
                  style: TextStyle(color: Colors.white54, fontSize: 13)),
              const SizedBox(height: 16),
              for (var i = 0; i < entry.options.length; i++)
                if (unlocked || i == 0)
                  _optionTile(entry.options[i], showDetail: unlocked),
              if (!unlocked) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: IngredientLine._flame,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () {
                      AnalyticsService.substitutionUnlockTapped(ing.item);
                      Navigator.pop(sheetContext);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const CookModePaywallScreen()),
                      );
                    },
                    child: const Text('Unlock amounts and more swaps',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              const Text(
                'Swaps change flavor and texture. Always check allergens '
                'yourself.',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _optionTile(SubstitutionOption o, {required bool showDetail}) {
  final fitColor = switch (o.fit) {
    'close' => const Color(0xFF4CAF50),
    'different' => const Color(0xFFE5A04B),
    _ => Colors.white54,
  };
  final fitLabel = switch (o.fit) {
    'close' => 'Close match',
    'different' => 'Different, but works',
    _ => 'Good swap',
  };
  return Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(o.name,
            style: const TextStyle(
                color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
        if (showDetail) ...[
          const SizedBox(height: 2),
          Text(fitLabel, style: TextStyle(color: fitColor, fontSize: 12)),
          if (o.amount.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Amount: ${o.amount}',
                  style: const TextStyle(color: Colors.white70, fontSize: 14)),
            ),
          if (o.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(o.note,
                  style: const TextStyle(
                      color: Colors.white60, fontSize: 14, height: 1.3)),
            ),
        ],
      ],
    ),
  );
}
