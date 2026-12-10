import 'package:flutter/material.dart';
import '../services/purchase_service.dart';
import 'legal_screen.dart';

/// Shown instead of Cook Mode once the one free use is spent and the user
/// hasn't bought the unlock. Not a hard dead end — Back always works, this
/// is the only screen standing between "no Cook Mode" and "Cook Mode", so
/// it carries the actual sales pitch rather than a generic "upgrade" screen.
class CookModePaywallScreen extends StatefulWidget {
  const CookModePaywallScreen({super.key});

  @override
  State<CookModePaywallScreen> createState() => _CookModePaywallScreenState();
}

class _CookModePaywallScreenState extends State<CookModePaywallScreen> {
  static const Color _flame = Color(0xFFF58220);
  bool _busy = false;
  bool _popped = false;
  String? _codeError;

  @override
  void initState() {
    super.initState();
    PurchaseService.instance.addListener(_onPurchaseChanged);
  }

  @override
  void dispose() {
    PurchaseService.instance.removeListener(_onPurchaseChanged);
    super.dispose();
  }

  void _onPurchaseChanged() {
    if (!mounted || _popped) return;
    setState(() {});
    if (PurchaseService.instance.isPurchased) {
      // Purchase and restore fire several notifications in a row; pop once,
      // or the second pop would take the screen underneath with it.
      _popped = true;
      PurchaseService.instance.removeListener(_onPurchaseChanged);
      // Purchase/restore landed — hand control back to whatever opened the
      // paywall (the Cook Mode button re-checks entitlement on its own).
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _buy() async {
    setState(() => _busy = true);
    try {
      await PurchaseService.instance.buy();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    try {
      await PurchaseService.instance.restore();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _promptForCode() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('Enter code', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(hintText: 'Unlock code'),
          onSubmitted: (v) => Navigator.pop(dialogContext, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;

    final ok = await PurchaseService.instance.redeemCode(code);
    if (!mounted) return;
    setState(() => _codeError = ok ? null : "That code didn't work.");
  }

  Widget _bullet(IconData icon, String title, String body) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: _flame, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15)),
                const SizedBox(height: 2),
                Text(body,
                    style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final product = PurchaseService.instance.product;
    final error = PurchaseService.instance.pendingError;

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121212),
        title: const Text('Unlock'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Plating. Yes Chef. Send it.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                "Cook Mode runs the pass for you — one step at a time, "
                "hands-free, exactly when you need it.",
                style: TextStyle(color: Colors.white70, fontSize: 15, height: 1.4),
              ),
              const SizedBox(height: 20),
              _bullet(
                Icons.mic_none,
                'Call it, we\'ll do it.',
                '"Next." "Back." "Timer, five minutes." No wiping your hands '
                    'on your apron to tap a screen.',
              ),
              _bullet(
                Icons.record_voice_over_outlined,
                'It talks you through it.',
                'Every step read aloud, eyes on the pan, not the phone.',
              ),
              _bullet(
                Icons.timer_outlined,
                'Nothing burns on your watch.',
                'Voice-set timers that keep running even if you walk away.',
              ),
              _bullet(
                Icons.restaurant_menu,
                'Knows a sauce from the whole dish.',
                'Multi-component recipes get a clear "now plating" moment — '
                    'no getting lost between the ganache and the cake.',
              ),
              _bullet(
                Icons.favorite_border,
                'Save every recipe you love.',
                'Free accounts keep 5 favorites. Unlock for unlimited.',
              ),
              _bullet(
                Icons.picture_as_pdf_outlined,
                'Print it. Copy it.',
                'Save any recipe as a clean, kitchen-ready PDF or copy the '
                    'full text. Same one-time unlock.',
              ),
              const SizedBox(height: 24),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(error,
                      style: const TextStyle(color: Color(0xFFE54B4B), fontSize: 13)),
                ),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: (_busy || product == null) ? null : _buy,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _flame,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          product == null
                              ? 'Loading price…'
                              : 'Unlock Cook Mode + Export — ${product.price}, once, forever',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: TextButton(
                  onPressed: _busy ? null : _restore,
                  child: const Text('Restore Purchase',
                      style: TextStyle(color: Colors.white70)),
                ),
              ),
              Center(
                child: TextButton(
                  onPressed: _busy ? null : _promptForCode,
                  child: const Text('Have a code?',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => LegalScreen.terms()),
                    ),
                    child: const Text('Terms',
                        style: TextStyle(color: Colors.white38, fontSize: 12)),
                  ),
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => LegalScreen.privacy()),
                    ),
                    child: const Text('Privacy',
                        style: TextStyle(color: Colors.white38, fontSize: 12)),
                  ),
                ],
              ),
              if (_codeError != null)
                Center(
                  child: Text(_codeError!,
                      style: const TextStyle(color: Color(0xFFE54B4B), fontSize: 13)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
