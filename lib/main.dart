import 'package:flutter/material.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'screens/splash_screen.dart';
import 'services/cook_progress.dart';
import 'services/favorites_service.dart';
import 'services/purchase_service.dart';
import 'services/recipe_extras.dart';
import 'services/substitution_service.dart';
import 'services/timer_notification_service.dart';
import 'widgets/theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // AnalyticsService.init() runs in SplashScreen after the ATT prompt.
  await FavoritesService.init();
  await RecipeExtras.init();
  await CookProgress.init();
  await TimerNotificationService.initialize();
  // Not awaited — the store query can be slow/stalled on a bad connection,
  // and launch shouldn't block on it. Cook Mode's own gating check reads
  // whatever PurchaseService knows by the time the user actually taps it.
  PurchaseService.instance.init();
  // Tiny bundled JSON; not awaited so it can't delay launch.
  SubstitutionService.init();

  // MobileAds is initialized in SplashScreen after the ATT prompt resolves.

  // Run the app immediately
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Yes Chef!',
      debugShowCheckedModeBanner: false,
      theme: YesChefTheme.buildTheme(),
      navigatorObservers: [PosthogObserver()],
      home: const SplashScreen(),
    );
  }
}