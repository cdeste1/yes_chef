import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

class SubstitutionOption {
  final String name;
  final String amount;
  final String note;
  final String fit; // close | okay | different

  const SubstitutionOption({
    required this.name,
    required this.amount,
    required this.note,
    required this.fit,
  });

  factory SubstitutionOption.fromJson(Map<String, dynamic> j) =>
      SubstitutionOption(
        name: j['name'] ?? '',
        amount: j['amount'] ?? '',
        note: j['note'] ?? '',
        fit: j['fit'] ?? 'okay',
      );
}

class SubstitutionEntry {
  final String id;
  final List<RegExp> _match;
  final List<String> _exclude;
  final List<SubstitutionOption> options;

  SubstitutionEntry._(this.id, this._match, this._exclude, this.options);

  factory SubstitutionEntry.fromJson(Map<String, dynamic> j) {
    // Keywords match whole words (with an optional plural), so "ancho" does
    // not fire on "anchovy". A trailing * means prefix match ("micro*").
    RegExp toRegex(String k) {
      final prefix = k.endsWith('*');
      final word = RegExp.escape(prefix ? k.substring(0, k.length - 1) : k);
      return RegExp(prefix ? '\\b$word' : '\\b$word(?:s|es)?\\b');
    }

    return SubstitutionEntry._(
      j['id'] ?? '',
      (j['match'] as List).map((e) => toRegex(e as String)).toList(),
      ((j['exclude'] as List?) ?? const []).cast<String>(),
      (j['options'] as List)
          .map((o) => SubstitutionOption.fromJson(o as Map<String, dynamic>))
          .toList(),
    );
  }

  bool matches(String normalized) {
    if (_exclude.any(normalized.contains)) return false;
    return _match.any((r) => r.hasMatch(normalized));
  }
}

/// Curated ingredient swaps loaded from assets/substitutions.json. Matching is
/// deterministic keyword lookup — no network, no AI at runtime — so it's fast,
/// works offline, and every suggestion has been reviewed by a person.
class SubstitutionService {
  SubstitutionService._();

  static List<SubstitutionEntry> _entries = const [];
  static bool _loaded = false;

  /// Safe to call without awaiting; [lookup] returns null until loaded.
  static Future<void> init() async {
    if (_loaded) return;
    try {
      final raw = await rootBundle.loadString('assets/substitutions.json');
      final data = json.decode(raw) as Map<String, dynamic>;
      _entries = (data['substitutions'] as List)
          .map((e) => SubstitutionEntry.fromJson(e as Map<String, dynamic>))
          .toList();
      _loaded = true;
    } catch (_) {
      // Missing/bad file just means no swap hints; never block the app.
    }
  }

  static const _accents = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
    'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i',
    'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o',
    'ô': 'o', 'ö': 'o', 'õ': 'o', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
  };

  /// Lower case, with accented letters turned into plain ones.
  static String plain(String s) => _normalize(s);

  static String _normalize(String s) {
    final lower = s.toLowerCase().replaceAll('(', ' ').replaceAll(')', ' ');
    final b = StringBuffer();
    for (final ch in lower.split('')) {
      b.write(_accents[ch] ?? ch);
    }
    return b.toString();
  }

  /// First entry whose keywords match, or null.
  static SubstitutionEntry? lookup(String ingredientName) {
    if (_entries.isEmpty) return null;
    final n = _normalize(ingredientName);
    for (final e in _entries) {
      if (e.matches(n)) return e;
    }
    return null;
  }
}
