import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yes_chef/models/recipe_model.dart';
import 'package:yes_chef/services/recipe_extras.dart';
import 'package:yes_chef/services/recipe_text.dart';
import 'package:yes_chef/widgets/pass_style.dart';

List<Recipe> _allRecipes() => [
      for (final f in Directory('recipes').listSync().whereType<File>())
        if (f.path.endsWith('.json'))
          () {
            final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
            return Recipe.fromJson(
                (json['recipe'] ?? json) as Map<String, dynamic>);
          }(),
    ];

void main() {
  final recipes = _allRecipes();
  final corn = recipes.firstWhere((r) => r.name == 'Corn Crème Brûlée');

  test('names break into even lines', () {
    expect(evenLines('Corn Crème Brûlée'), ['Corn Crème', 'Brûlée']);
    expect(evenLines('Inception'), ['Inception']);
    expect(splitName('Lobster Taco with Saffron Tortilla and Caviar'),
        ('Lobster Taco', 'with Saffron Tortilla and Caviar'));
  });

  test('times read naturally', () {
    expect(prettyTime(320), '5.5 hr');
    expect(prettyTime(120), '2 hr');
    expect(prettyTime(25), '25 min');
    expect(prettyTime(1520), '1 day');
  });

  test('a step offers a timer for each time it names', () {
    final steps = corn.steps.map((s) => timersIn(s.instruction)).toList();
    expect(steps[8].single.duration, const Duration(minutes: 25));
    expect(steps[10].single.label, '4 hr');
    expect(steps[11].single.label, '10 min');
    expect(steps[0], isEmpty);
  });

  test('a step lists only the ingredients it names', () {
    List<String> used(int step) => usedIn(
            corn.ingredients, corn.steps[step - 1].instruction)
        .map((i) => i.item)
        .toList();
    expect(used(4), [
      'Ears of Yellow or Bi-color Corn', 'Half & Half', 'Granulated Sugar', //
      'Salt', 'Ground White Pepper',
    ]);
    expect(used(5), isEmpty); // "corn mixture" is not the corn
    expect(used(7), ['Egg Yolks']);
    expect(used(13), ['Granulated Sugar']);
  });

  test('every recipe has parts and a ticket title', () {
    expect(recipes.length, greaterThan(100));
    for (final r in recipes) {
      expect(partsOf(r), isNotEmpty, reason: r.name);
      expect(ticketsTitle(r), contains('ticket'), reason: r.name);
      final lines = evenLines(splitName(r.name).$1);
      expect(nameFactor(lines), greaterThan(3), reason: r.name);
    }
  });

  test('a recipe that needs a pasta roller says so', () {
    final lasagna = recipes.firstWhere((r) => r.name == 'Pinwheel Lasagna');
    expect(gearOf(lasagna), contains('pasta roller'));
  });

  test('the time in the recipe data wins over the bundled one', () {
    RecipeExtras.load(
        '{"minutes": {"toast": 40}, "dishes": [], "old_slugs": {}}');
    int? minutes(Map<String, dynamic> data) =>
        RecipeExtras.minutes(Recipe.fromJson({'name': 'Toast', ...data}));
    expect(minutes({'total_minutes': 25}), 25);
    expect(minutes({}), 40, reason: 'older recipe data has no time');
    expect(minutes({'total_minutes': null}), 40);
    expect(minutes({'total_minutes': 0}), isNull, reason: 'cleared in the portal');
    expect(minutes({'total_minutes': 'soon'}), 40);
  });

  test('the cut-out named in the recipe data wins over the bundled one', () {
    RecipeExtras.load('{"minutes": {}, "dishes": ["toast"], "old_slugs": {}}');
    Recipe toast(Map<String, dynamic> data) =>
        Recipe.fromJson({'name': 'Toast', ...data});
    Recipe jam(Map<String, dynamic> data) =>
        Recipe.fromJson({'name': 'Jam', ...data});
    const url = 'https://example.test/jam.webp';

    expect(jam({'cutoutUrl': url}).cutoutUrl, url);
    expect(RecipeExtras.hasCutout(jam({'cutoutUrl': url})), isTrue,
        reason: 'a new recipe needs nothing bundled');
    expect(RecipeExtras.hasCutout(jam({})), isFalse);
    expect(RecipeExtras.dish(toast({})), 'assets/dishes/toast.webp',
        reason: 'older recipe data names no cut-out');
    expect(RecipeExtras.dish(toast({'cutoutUrl': url})), isNotNull,
        reason: 'stands in while offline');
    expect(RecipeExtras.hasCutout(toast({'cutoutUrl': ''})), isFalse,
        reason: 'cleared in the portal');
    expect(toast({'cutoutUrl': 5}).cutoutUrl, isNull);
  });

  test('tickets run from cream to orange', () {
    expect(Pass.ticket(0, 4), Pass.paper);
    expect(Pass.ticket(3, 4), Pass.flame);
  });

  testWidgets('every name fits its bubble on a small phone', (tester) async {
    // Tests draw every letter as a wide square unless the real font is loaded
    final font = File('assets/fonts/PlayfairDisplay-Black.ttf').readAsBytesSync();
    await (FontLoader(Pass.display)
          ..addFont(Future.value(ByteData.sublistView(font))))
        .load();
    RecipeExtras.load(File('assets/recipe_extras.json').readAsStringSync());
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final r in recipes) {
      await tester.pumpWidget(MaterialApp(
        home: Center(child: NameBubble(name: r.name, unit: 3.2)),
      ));
      expect(tester.takeException(), isNull, reason: r.name);
      expect(tester.getSize(find.byType(NameBubble)).width, lessThan(320),
          reason: r.name);
    }
  });
}
