import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:yes_chef/models/recipe_model.dart';
import 'package:yes_chef/screens/cook_mode_screen.dart';
import 'package:yes_chef/screens/home_screen.dart';
import 'package:yes_chef/screens/recipe_detail_screen.dart';
import 'package:yes_chef/services/recipe_extras.dart';
import 'package:yes_chef/services/recipe_service.dart';
import 'package:yes_chef/services/recipe_text.dart';
import 'package:yes_chef/widgets/pass_style.dart';

typedef _Screen = ({String name, Size size, FakeViewPadding bars});

/// Sizes in points. The bars are the room the camera, the clock and the home
/// indicator take. The iPhone Duo ones are uneven on purpose: its camera and
/// clock sit on one side.
const List<_Screen> _screens = [
  (
    name: 'iPhone upright',
    size: Size(402, 874),
    bars: FakeViewPadding(top: 62, bottom: 34)
  ),
  (
    name: 'iPhone on its side',
    size: Size(874, 402),
    bars: FakeViewPadding(left: 62, right: 62, bottom: 21)
  ),
  (
    name: 'iPhone SE on its side',
    size: Size(667, 375),
    bars: FakeViewPadding.zero
  ),
  (
    name: 'iPhone Duo closed, upright',
    size: Size(466, 678),
    bars: FakeViewPadding(top: 50, bottom: 21)
  ),
  (
    name: 'iPhone Duo closed, on its side',
    size: Size(678, 466),
    bars: FakeViewPadding(right: 70, bottom: 21)
  ),
  (
    name: 'iPhone Duo open, on its side',
    size: Size(951, 669),
    bars: FakeViewPadding(right: 70, bottom: 21)
  ),
  (
    name: 'iPhone Duo open, bars on the left',
    size: Size(951, 669),
    bars: FakeViewPadding(left: 70, bottom: 21)
  ),
  (
    name: 'iPhone Duo open, upright',
    size: Size(669, 951),
    bars: FakeViewPadding(top: 50, bottom: 21)
  ),
];

Recipe _recipe(String file) {
  final json = jsonDecode(File('recipes/$file.json').readAsStringSync())
      as Map<String, dynamic>;
  return Recipe.fromJson((json['recipe'] ?? json) as Map<String, dynamic>);
}

void _show(WidgetTester tester, _Screen screen) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = screen.size;
  tester.view.padding = screen.bars;
  tester.view.viewPadding = screen.bars;
}

/// The voice, timer and analytics plugins have nothing to talk to in a test,
/// so every call to them gets an empty answer.
void _fakePlugins(WidgetTester tester) {
  // A real launch registers this; a widget test has to do it itself
  AndroidFlutterLocalNotificationsPlugin.registerWith();
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.allMessagesHandler = (channel, handler, message) {
    if (handler != null) return handler(message);
    if (channel.startsWith('flutter/')) {
      return messenger.delegate.send(channel, message);
    }
    // Downloaded pictures are kept in the phone's folders
    if (channel == 'plugins.flutter.io/path_provider') {
      return Future.value(const StandardMethodCodec()
          .encodeSuccessEnvelope(Directory.systemTemp.path));
    }
    // The store needs real answers, so it gets none, as on a dead connection
    if (channel.startsWith('dev.flutter.pigeon.in_app_purchase')) {
      return Completer<ByteData?>().future;
    }
    if (channel.startsWith('dev.flutter.pigeon')) {
      return Future.value(
          const StandardMessageCodec().encodeMessage(<Object?>[null]));
    }
    return Future.value(
        const StandardMethodCodec().encodeSuccessEnvelope(null));
  };
  addTearDown(() => messenger.allMessagesHandler = null);
  addTearDown(tester.view.reset);
}

/// It can be tapped, and no bar covers any of it.
void _expectInReach(WidgetTester tester, Finder finder, _Screen screen) {
  expect(finder.hitTestable(), findsOneWidget, reason: screen.name);
  final box = tester.getRect(finder);
  final free = Rect.fromLTRB(
    screen.bars.left,
    screen.bars.top,
    screen.size.width - screen.bars.right,
    screen.size.height - screen.bars.bottom,
  );
  expect(free.expandToInclude(box), free,
      reason: '${screen.name}: $box is outside $free');
}

Future<void> _cook(WidgetTester tester, Recipe recipe, int page) async {
  await tester.pumpWidget(MaterialApp(
    home: CookModeScreen(key: UniqueKey(), recipe: recipe, startAt: page),
  ));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  // One ticket and thirteen steps; step 9 bakes for 25 minutes
  final corn = _recipe('corn-cr-me-br-l-e');
  final lasagna = _recipe('pinwheel-lasagna');

  setUpAll(() async {
    tz_data.initializeTimeZones();
    RecipeExtras.load(File('assets/recipe_extras.json').readAsStringSync());
    // Tests draw every letter as a wide square unless the real fonts are loaded
    for (final (family, files) in [
      (Pass.display, ['PlayfairDisplay-Black']),
      (
        Pass.body,
        ['DMSans-Regular', 'DMSans-Medium', 'DMSans-SemiBold', 'DMSans-Bold', 'DMSans-ExtraBold']
      ),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(Future.value(ByteData.sublistView(
            File('assets/fonts/$file.ttf').readAsBytesSync())));
      }
      await loader.load();
    }
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final screen in _screens) {
    testWidgets('Cook Mode keeps the timer and Next in reach: ${screen.name}',
        (tester) async {
      _fakePlugins(tester);
      _show(tester, screen);
      await _cook(tester, corn, 8);

      final start = find.text('Start 25 min');
      _expectInReach(tester, start, screen);
      _expectInReach(tester, find.text('Next'), screen);
      _expectInReach(tester, find.byTooltip('Close Cook Mode'), screen);

      await tester.tap(start);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      _expectInReach(tester, find.byTooltip('Pause timer'), screen);

      // The timer stays in reach from the next step
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      _expectInReach(tester, find.byTooltip('Stop this timer'), screen);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every step fits: ${screen.name}', (tester) async {
      _fakePlugins(tester);
      _show(tester, screen);
      for (var page = 0; page < 13; page++) {
        for (final recipe in [corn, lasagna]) {
          await _cook(tester, recipe, page);
          expect(tester.takeException(), isNull,
              reason: '${recipe.name}, page $page');
        }
      }
    });

    testWidgets('the recipe page fits: ${screen.name}', (tester) async {
      _fakePlugins(tester);
      _show(tester, screen);
      for (final recipe in [corn, lasagna]) {
        await tester.pumpWidget(MaterialApp(
          home: RecipeDetailScreen(key: UniqueKey(), recipe: recipe),
        ));
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull, reason: recipe.name);
        // The big button, or the one that stays at the bottom
        expect(find.byType(StartCookMode).hitTestable(), findsWidgets,
            reason: recipe.name);
      }
    });
  }

  testWidgets('Cook Mode fits with large text on a phone on its side',
      (tester) async {
    _fakePlugins(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final screen = _screens[1];
    _show(tester, screen);
    await _cook(tester, corn, 8);
    expect(tester.takeException(), isNull);
    _expectInReach(tester, find.text('Next'), screen);
  });

  testWidgets('words in Cook Mode stop above the torn edge', (tester) async {
    _fakePlugins(tester);
    for (final screen in _screens) {
      _show(tester, screen);
      await _cook(tester, lasagna, 14);
      final pages = find.byType(PageView);
      final words = find
          .descendant(of: pages, matching: find.byType(SingleChildScrollView))
          .first;
      expect(tester.getRect(words).bottom,
          lessThanOrEqualTo(tester.getRect(pages).bottom - 12),
          reason: screen.name);
    }
  });

  testWidgets('turning or folding keeps the step and its timer',
      (tester) async {
    _fakePlugins(tester);
    _show(tester, _screens.first);
    await _cook(tester, corn, 7);
    await tester.tap(find.text('Next')); // so it isn't just where it opened
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Start 25 min'));
    await tester.pump();
    for (final screen in [..._screens.skip(1), _screens.first]) {
      _show(tester, screen);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Step 9 of 13').hitTestable(), findsOneWidget,
          reason: screen.name);
      _expectInReach(tester, find.byTooltip('Pause timer'), screen);
      expect(tester.takeException(), isNull, reason: screen.name);
    }
  });

  testWidgets('turning or folding keeps your place on the recipe page',
      (tester) async {
    _fakePlugins(tester);
    _show(tester, _screens.first);
    await tester.pumpWidget(MaterialApp(home: RecipeDetailScreen(recipe: corn)));
    await tester.pump();
    final scroll = find.byType(SingleChildScrollView).first;
    await tester.drag(scroll, const Offset(0, -600));
    await tester.pump(const Duration(seconds: 1));
    double place() =>
        tester.widget<SingleChildScrollView>(scroll).controller!.offset;
    final before = place();
    expect(before, greaterThan(300));
    for (final screen in _screens) {
      _show(tester, screen);
      await tester.pump();
      await tester.pump();
      expect(place(), before, reason: screen.name);
      expect(tester.takeException(), isNull, reason: screen.name);
    }
  });

  test('every cut-out dish has its picture', () {
    final data = jsonDecode(File('assets/recipe_extras.json').readAsStringSync())
        as Map<String, dynamic>;
    final pictures = {
      for (final f in Directory('assets/dishes').listSync())
        f.uri.pathSegments.last.replaceAll('.webp', '')
    };
    expect((data['dishes'] as List).toSet(), pictures);
  });

  testWidgets('tickets start closed, unless there is only one',
      (tester) async {
    _fakePlugins(tester);
    _show(tester, _screens.first);
    Future<void> open(Recipe recipe) async {
      await tester.pumpWidget(MaterialApp(
        home: RecipeDetailScreen(key: UniqueKey(), recipe: recipe),
      ));
      await tester.pump();
    }

    await open(lasagna);
    expect(find.text('You need'), findsNothing);
    final first = find.text(partsOf(lasagna).first.title);
    await tester.ensureVisible(first);
    await tester.pump();
    await tester.tap(first);
    await tester.pump();
    expect(find.text('You need'), findsOneWidget);

    await open(corn);
    expect(find.text('You need'), findsOneWidget);
  });

  testWidgets('the first dish on home clears the tab bar', (tester) async {
    _fakePlugins(tester);
    // The four that home shows, one with a long name
    SharedPreferences.setMockInitialValues({
      'cached_recipes': jsonEncode([
        for (final file in const ['corn-cr-me-br-l-e', 'pinwheel-lasagna', 'inception', 'beef-wellington'])
          jsonDecode(File('recipes/$file.json').readAsStringSync()),
      ]),
    });
    await tester.runAsync(RecipeService.loadRecipes);
    for (final screen in [
      ..._screens,
      const (
        name: 'iPad upright',
        size: Size(1032, 1376),
        bars: FakeViewPadding(top: 32, bottom: 20)
      ),
      const (
        name: 'iPad on its side',
        size: Size(1376, 1032),
        bars: FakeViewPadding(top: 32, bottom: 20)
      ),
    ]) {
      _show(tester, screen);
      await tester.pumpWidget(MaterialApp(home: HomeScreen(key: UniqueKey())));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull, reason: screen.name);
      final cook = find.byType(CookButton).first;
      expect(cook.hitTestable(), findsOneWidget, reason: screen.name);
      expect(tester.getRect(cook).bottom,
          lessThan(tester.getRect(find.text('Saved').last).top),
          reason: screen.name);
      // The logo is there, and the recipe's name stays clear of it
      final logo = tester.getRect(find.byType(LogoBadge));
      expect(logo.top, greaterThanOrEqualTo(screen.bars.top),
          reason: screen.name);
      expect(logo.overlaps(tester.getRect(find.byType(NameBubble).first)),
          isFalse,
          reason: screen.name);
    }
  });
}
