import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:yes_chef/models/recipe_model.dart';
import 'package:yes_chef/services/daily_picks.dart';
import 'package:yes_chef/services/recipe_extras.dart';

void main() {
  test('every day has one main, one side, one dessert and one other', () {
    RecipeExtras.load(File('assets/recipe_extras.json').readAsStringSync());
    final data = jsonDecode(File('assets/recipes.json').readAsStringSync());
    final list = (data is List ? data : data['recipes']) as List;
    final pool = [
      for (final e in list)
        Recipe.fromJson((e['recipe'] ?? e) as Map<String, dynamic>)
    ].where((r) => RecipeExtras.dish(r) != null && r.hasCookableSteps).toList();

    for (var d = 0; d < 366; d++) {
      final day = DateTime(2027, 1, 1 + d);
      final picks = dailyPicks(pool, day);
      int count(String course) =>
          picks.where((r) => r.category.contains(course)).length;
      expect(picks.map((r) => r.name).toSet(), hasLength(4), reason: '$day');
      expect(count('Main'), 1, reason: '$day');
      expect(count('Sides'), 1, reason: '$day');
      expect(count('Dessert'), 1, reason: '$day');
    }
  });
}
