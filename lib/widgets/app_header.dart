import 'package:flutter/material.dart';
import '../screens/cook_mode_paywall_screen.dart';
import '../screens/legal_screen.dart';
import '../services/analytics_service.dart';
import '../services/purchase_service.dart';

class AppHeader extends StatelessWidget {
  final VoidCallback onOpenSavedRecipes;

  const AppHeader({super.key, required this.onOpenSavedRecipes});

  void _openSettings(BuildContext outerContext) {
    showModalBottomSheet(
      context: outerContext,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final context = sheetContext;
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Settings",
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),
              ListTile(
                leading: const Icon(Icons.bookmark_outline),
                title: const Text("Saved Recipes"),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () {
                  Navigator.pop(context);
                  onOpenSavedRecipes();
                },
              ),
              if (!PurchaseService.instance.isPurchased)
                ListTile(
                  leading: const Icon(Icons.mic, color: Color(0xFFF58220)),
                  title: const Text("Unlock Cook Mode + PDF export"),
                  subtitle: const Text("Hands-free cooking, one-time unlock"),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  onTap: () {
                    AnalyticsService.menuOfferTapped();
                    Navigator.pop(sheetContext);
                    Navigator.push(
                      outerContext,
                      MaterialPageRoute(
                          builder: (_) => const CookModePaywallScreen()),
                    );
                  },
                ),
              ListTile(
                leading: const Icon(Icons.privacy_tip_outlined),
                title: const Text("Privacy Policy"),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    outerContext,
                    MaterialPageRoute(builder: (_) => LegalScreen.privacy()),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text("Terms of Service"),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    outerContext,
                    MaterialPageRoute(builder: (_) => LegalScreen.terms()),
                  );
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      automaticallyImplyLeading: false,
      expandedHeight: 225,
      collapsedHeight: 75,
      pinned: true,
      floating: false,
      snap: false,
      elevation: 0,
      backgroundColor: const Color.fromARGB(255, 0, 0, 0),
      forceMaterialTransparency: true,
      // ✅ No actions: here — settings is handled inside LayoutBuilder
      flexibleSpace: LayoutBuilder(
        builder: (context, constraints) {
          const double minHeight = 75;
          const double maxHeight = 225;
          final double t = ((maxHeight - constraints.maxHeight) /
                  (maxHeight - minHeight))
              .clamp(0.0, 1.0);

          // Logo shrinks from 225 down to 135 as you scroll
          final double logoSize = 225 - (90 * t);

          // Settings icon shrinks from 28 to 22 and fades slightly
          final double iconSize = 28 - (6 * t);

          // Icon moves from top-right corner inward as bar collapses
          final double iconTop = 16 - (4 * t);
          final double iconRight = 8.0;

          return FlexibleSpaceBar(
            collapseMode: CollapseMode.pin,
            background: Stack(
              children: [
                // ✅ Logo — centered, shrinks as you scroll
                Center(
                  child: Image.asset(
                    'assets/Photos/YesChefLogo_transparent.png',
                    height: logoSize,
                    cacheHeight: 700,
                    fit: BoxFit.fitHeight,
                  ),
                ),

                // ✅ Settings icon — always visible, scales with collapse
                Positioned(
                  top: iconTop,
                  right: iconRight,
                  child: SafeArea(
                    child: IconButton(
                      iconSize: iconSize,
                      icon: const Icon(Icons.settings,
                          color: Color(0xFFF58220)),
                      onPressed: () => _openSettings(context),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}