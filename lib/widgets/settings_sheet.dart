import 'package:flutter/material.dart';
import '../screens/cook_mode_paywall_screen.dart';
import '../screens/legal_screen.dart';
import '../services/analytics_service.dart';
import '../services/purchase_service.dart';

/// Saved recipes, the Cook Mode unlock, privacy and terms.
void showSettingsSheet(BuildContext outerContext,
    {required VoidCallback onOpenSavedRecipes}) {
  showModalBottomSheet(
    context: outerContext,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      final context = sheetContext;
      return SingleChildScrollView(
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
