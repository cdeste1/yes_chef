import 'dart:math';
import '../models/recipe_model.dart';

/// The four dishes on the home carousel: one main, one side, one dessert and
/// one from any other category, in a new mix and order every day.
///
/// If a course has nothing to offer, another recipe takes its place.
List<Recipe> dailyPicks(List<Recipe> pool, DateTime day) {
  final random = Random(day.year * 10000 + day.month * 100 + day.day);
  final left = List<Recipe>.of(pool)..shuffle(random);
  final picks = <Recipe>[];

  void take(bool Function(Recipe) wanted) {
    final i = left.indexWhere(wanted);
    if (i >= 0) picks.add(left.removeAt(i));
  }

  const courses = ['Main', 'Sides', 'Dessert'];
  for (final course in courses) {
    take((r) => r.category.contains(course));
  }
  take((r) => !courses.any(r.category.contains));
  while (picks.length < 4 && left.isNotEmpty) {
    take((r) => true);
  }
  return picks..shuffle(random);
}
