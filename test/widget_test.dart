import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yes_chef/main.dart';

void main() {
  testWidgets('App launches and shows the splash screen', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const MyApp());

    expect(find.text('Cook Bold. Elevate Your Dish.'), findsOneWidget);

    // Remove the app first so the splash screen doesn't go on to the home
    // screen, then run out its startup timers: up to 5 s waiting for the app to
    // become active, then 1 s before the tracking prompt.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
  });
}
