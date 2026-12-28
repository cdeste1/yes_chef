import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:yes_chef/models/recipe_model.dart';
import 'package:yes_chef/services/home_picks.dart';

void main() {
  test('one main, side and dessert, varied, with drinks held back', () {
    final data = jsonDecode(File('assets/recipes.json').readAsStringSync());
    final list = (data is List ? data : data['recipes']) as List;
    final pool = [
      for (final e in list)
        Recipe.fromJson((e['recipe'] ?? e) as Map<String, dynamic>)
    ].where((r) => r.imageUrl.isNotEmpty && r.hasCookableSteps).toList();

    final random = Random(1);
    final desserts = <String>{};
    var drinks = 0;
    for (var run = 0; run < 1000; run++) {
      final picks = homePicks(pool, random);
      int count(String course) =>
          picks.where((r) => r.category.contains(course)).length;
      expect(picks.map((r) => r.name).toSet(), hasLength(4));
      expect(count('Main'), 1);
      expect(count('Sides'), 1);
      expect(count('Dessert'), 1);
      expect(count('Cocktail'), lessThanOrEqualTo(1));
      drinks += count('Cocktail');
      desserts.addAll(
          picks.where((r) => r.category == 'Dessert').map((r) => r.name));
    }
    expect(desserts.length, greaterThan(2));
    expect(drinks, inInclusiveRange(150, 350));
  });
}
