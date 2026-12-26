import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/recipe_model.dart';

/// Remembers the last cook that was closed before the end, for two days, so
/// Cook Mode opens where someone left off. That matters most for long recipes:
/// nobody keeps the screen open while a custard chills for four hours.
///
/// If it was their free cook, they can come back to it for free as well.
class CookProgress {
  final String slug;
  final int step;
  final bool free;
  final DateTime at;

  const CookProgress(
      {required this.slug, required this.step, required this.free, required this.at});

  static const String _key = 'cook_in_progress';
  static const Duration _keptFor = Duration(days: 2);

  static final ValueNotifier<CookProgress?> current = ValueNotifier(null);

  /// The unfinished cook of [recipe], or null.
  static CookProgress? of(Recipe recipe) {
    final c = current.value;
    if (c == null || c.slug != recipe.slug || c.step == 0) return null;
    return DateTime.now().difference(c.at) < _keptFor ? c : null;
  }

  /// Call once from main(), before runApp.
  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved == null) return;
      final j = json.decode(saved) as Map<String, dynamic>;
      current.value = CookProgress(
        slug: j['slug'] as String,
        step: j['step'] as int,
        free: j['free'] as bool,
        at: DateTime.parse(j['at'] as String),
      );
    } catch (_) {
      // Unreadable: start from the first step.
    }
  }

  static Future<void> save(Recipe recipe, int step, {required bool free}) async {
    final now = DateTime.now();
    current.value =
        CookProgress(slug: recipe.slug, step: step, free: free, at: now);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key,
        json.encode({
          'slug': recipe.slug,
          'step': step,
          'free': free,
          'at': now.toIso8601String(),
        }));
  }

  static Future<void> clear() async {
    current.value = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
