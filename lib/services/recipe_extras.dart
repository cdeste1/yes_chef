import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import '../models/recipe_model.dart';

/// Two things bundled in assets/recipe_extras.json: how long each recipe takes
/// from start to finish, and which recipes have their dish cut out of its photo
/// in assets/dishes/. The time is only used when the recipe data has none:
/// change a time in the portal, not here. Both are optional. A
/// recipe without a time shows its number of steps, and one without a cut-out
/// shows its photo as a round plate.
class RecipeExtras {
  RecipeExtras._();

  static Map<String, int> _minutes = const {};
  static Set<String> _dishes = const {};
  // Recipes saved on the phone before web slugs existed only know the old one.
  static Map<String, String> _oldSlugs = const {};

  static Future<void> init() async {
    try {
      load(await rootBundle.loadString('assets/recipe_extras.json'));
    } catch (_) {
      // Missing or bad file: the app works without times and cut-outs.
    }
  }

  static void load(String body) {
    final data = json.decode(body) as Map<String, dynamic>;
    _minutes = (data['minutes'] as Map<String, dynamic>)
        .map((slug, m) => MapEntry(slug, (m as num).toInt()));
    _dishes = (data['dishes'] as List).cast<String>().toSet();
    _oldSlugs = (data['old_slugs'] as Map<String, dynamic>).cast<String, String>();
  }

  static String _slug(Recipe r) => _oldSlugs[r.urlSlug] ?? r.urlSlug;

  /// Minutes from start to finish, or null to show the number of steps. The
  /// recipe's own time wins, and a time of 0 there means "show none".
  static int? minutes(Recipe r) {
    final own = r.totalMinutes;
    if (own != null) return own > 0 ? own : null;
    return _minutes[_slug(r)];
  }

  /// The cut-out's asset path, or null when there is none.
  static String? dish(Recipe r) {
    final slug = _slug(r);
    return _dishes.contains(slug) ? 'assets/dishes/$slug.webp' : null;
  }
}
