import 'dart:math';
import '../models/recipe_model.dart';

/// The four dishes on the home carousel: one main, one side, one dessert and
/// one from another category, in a random order.
///
/// The fourth is chosen by category first, so that drinks, which outnumber the
/// rest, don't fill it most of the time. If a course has nothing to offer,
/// another recipe takes its place.
List<Recipe> homePicks(List<Recipe> pool, Random random) {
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

  final others = {
    for (final r in left)
      if (!courses.any(r.category.contains)) r.category
  }.toList();
  if (others.isNotEmpty) {
    final category = others[random.nextInt(others.length)];
    take((r) => r.category == category);
  }

  while (picks.length < 4 && left.isNotEmpty) {
    take((r) => true);
  }
  return picks..shuffle(random);
}
