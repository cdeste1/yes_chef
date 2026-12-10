import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// In-app Privacy Policy / Terms of Use, so users never get bounced out to
/// the website (and away from the app and its unlock offer). Text mirrors
/// tryyeschef.app/legal/*.html — keep the two in sync when either changes.
class LegalScreen extends StatelessWidget {
  final String title;
  final String effective;
  final String? intro;
  final List<LegalSection> sections;

  const LegalScreen._({
    required this.title,
    required this.effective,
    required this.sections,
    this.intro,
  });

  factory LegalScreen.privacy() => const LegalScreen._(
        title: 'Privacy Policy',
        effective: 'Effective Date: December 2026',
        intro:
            'Yes Chef ("we", "our", or "us") is published by Safe House Studio '
            'LLC (safehouse.studio). We respect your privacy. This Privacy '
            'Policy explains how information is handled when you use the Yes '
            'Chef mobile application.',
        sections: _privacySections,
      );

  factory LegalScreen.terms() => const LegalScreen._(
        title: 'Terms of Use',
        effective: 'Effective Date: December 2026',
        intro:
            'Yes Chef is published by Safe House Studio LLC (safehouse.studio) '
            '("we", "our", or "us"). By using the Yes Chef app or website, you '
            'agree to these Terms.',
        sections: _termsSections,
      );

  static const Color _flame = Color(0xFFF58220);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(title),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(effective,
                      style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 13,
                          fontStyle: FontStyle.italic)),
                  const SizedBox(height: 20),
                  if (intro != null) ...[
                    _body(intro!),
                    const SizedBox(height: 8),
                  ],
                  for (final s in sections) ..._buildSection(s),
                  _contact(),
                  const SizedBox(height: 20),
                  const Text('© 2026 Safe House Studio LLC',
                      style: TextStyle(color: Colors.white38, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(
                color: Colors.white70, fontSize: 15, height: 1.6)),
      );

  List<Widget> _buildSection(LegalSection s) => [
        Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 8),
          child: Text(s.heading,
              style: const TextStyle(
                  color: _flame, fontSize: 19, fontWeight: FontWeight.bold)),
        ),
        for (final p in s.paragraphs) _body(p),
        for (final b in s.bullets)
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('•  ',
                    style: TextStyle(color: _flame, fontSize: 15, height: 1.5)),
                Expanded(
                  child: Text(b,
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 15, height: 1.5)),
                ),
              ],
            ),
          ),
        if (s.trailing != null) ...[
          const SizedBox(height: 4),
          _body(s.trailing!),
        ],
      ];

  Widget _contact() => Container(
        margin: const EdgeInsets.only(top: 28),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF111111),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          children: [
            const Text('Safe House Studio LLC · ',
                style: TextStyle(color: Colors.white70, fontSize: 15)),
            GestureDetector(
              onTap: () => launchUrl(Uri.parse('mailto:yeschefdev@gmail.com')),
              child: const Text('yeschefdev@gmail.com',
                  style: TextStyle(
                      color: _flame,
                      fontSize: 15,
                      decoration: TextDecoration.underline)),
            ),
          ],
        ),
      );
}

class LegalSection {
  final String heading;
  final List<String> paragraphs;
  final List<String> bullets;
  final String? trailing;

  const LegalSection(this.heading,
      {this.paragraphs = const [], this.bullets = const [], this.trailing});
}

const List<LegalSection> _privacySections = [
  LegalSection(
    'Information We Collect',
    paragraphs: [
      'Yes Chef does not require user accounts and does not directly collect '
          'personal information such as names, emails, or passwords. However, '
          'the app uses third-party services that may automatically collect '
          'certain information, including:',
    ],
    bullets: [
      'Device information',
      'Advertising identifiers',
      'Usage data',
      'IP address',
      'General location (non-precise)',
    ],
    trailing:
        'This data is collected by the third-party services described below.',
  ),
  LegalSection(
    'Advertising',
    paragraphs: [
      'The Yes Chef app displays advertisements provided by Google AdMob, and '
          'the Yes Chef website (tryyeschef.app) displays advertisements '
          'provided by Google AdSense. Google and its partners may use cookies '
          'and similar technologies, including advertising identifiers, to '
          'serve ads based on your prior visits to this or other websites and '
          'to measure ad performance. Google may collect and use data in '
          'accordance with its own Privacy Policy to provide personalized or '
          'non-personalized ads. Learn more at policies.google.com/privacy. '
          'You can manage or opt out of personalized advertising at '
          'adssettings.google.com.',
    ],
  ),
  LegalSection(
    'Analytics',
    paragraphs: [
      'Yes Chef uses PostHog to understand how the app and website '
          '(tryyeschef.app) are used — for example, which screens or pages '
          'are visited and which features are used — so we can fix problems '
          'and improve the product. This may include device information, '
          'general usage data, and approximate (non-precise) location derived '
          'from IP address. Yes Chef does not require an account, so this data '
          'is not tied to your name, email, or any other directly identifying '
          'information. Learn more at posthog.com/privacy.',
    ],
  ),
  LegalSection(
    'Affiliate Links',
    paragraphs: [
      'Yes Chef participates in affiliate advertising programs, including the '
          'Amazon Associates Program. When you tap an affiliate link:',
    ],
    bullets: [
      "You are redirected to the retailer's site.",
      'The retailer may collect information according to its own Privacy Policy.',
      'Yes Chef may earn a commission from qualifying purchases.',
    ],
    trailing: 'Amazon Privacy Policy: amazon.com/privacy',
  ),
  LegalSection(
    'Data Storage',
    paragraphs: [
      'Yes Chef does not store personal user data on its own servers.',
    ],
  ),
];

const List<LegalSection> _termsSections = [
  LegalSection(
    'Recipe Use',
    paragraphs: [
      'Yes Chef provides recipes and cooking-related information for general '
          'informational purposes only. You agree to use the app at your own '
          'risk. We make no guarantees regarding:',
    ],
    bullets: [
      'Recipe accuracy',
      'Cooking results',
      'Ingredient safety',
      'Allergen information',
    ],
    trailing:
        'Users are responsible for verifying ingredient safety, allergies, and '
        'proper food handling.',
  ),
  LegalSection(
    'Affiliate Disclosure',
    paragraphs: [
      'Yes Chef participates in affiliate advertising programs, including the '
          'Amazon Services LLC Associates Program. We may earn commissions '
          'from qualifying purchases made through affiliate links. Prices and '
          'availability are subject to change and are controlled by the '
          'retailer.',
    ],
  ),
  LegalSection(
    'Advertising',
    paragraphs: [
      'The app displays third-party advertisements via Google AdMob. We are '
          'not responsible for the content of advertisements displayed within '
          'the app.',
    ],
  ),
  LegalSection(
    'Limitation of Liability',
    paragraphs: [
      'By using this app, you acknowledge that Yes Chef and its contributors '
          'are not liable for any adverse reactions, injuries, or results that '
          'may occur.',
    ],
  ),
];
