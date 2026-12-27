import 'dart:math' as math;
import '../models/recipe_model.dart';
import 'substitution_service.dart';

/// Turns recipe text into the pieces the screens draw: parts, even name lines,
/// timers, and which ingredients a step uses. The website's copy of these rules
/// is web/recipes/pass_page.py.

/// One part of a dish: a sauce, a dough, or the dish itself.
class RecipePart {
  final String title;
  final List<Ingredient> ingredients;
  final List<StepItem> steps;

  const RecipePart(this.title, this.ingredients, this.steps);
}

/// Parts in cooking order. Sub-recipes come first, because the main recipe's
/// steps use them as finished ingredients.
List<RecipePart> partsOf(Recipe r) => [
      for (final s in r.subRecipes) RecipePart(s.name, s.ingredients, s.steps),
      RecipePart(r.subRecipes.isEmpty ? 'Method' : 'Put it together',
          r.ingredients, r.steps),
    ].where((p) => p.ingredients.isNotEmpty || p.steps.isNotEmpty).toList();

/// "3 parts" or "13 steps".
String amountOf(Recipe r) {
  final parts = partsOf(r);
  if (parts.length > 1) return '${parts.length} parts';
  final steps = parts.isEmpty ? 0 : parts.first.steps.length;
  return '$steps ${steps == 1 ? 'step' : 'steps'}';
}

/// "One ticket to dinner", "Three tickets to dessert".
String ticketsTitle(Recipe r) {
  const numbers = [
    '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten',
  ];
  const goals = {
    'Cocktail': 'to your drink',
    'Dessert': 'to dessert',
    'Brunch': 'to brunch',
    'Bread': 'to the table',
  };
  final n = partsOf(r).length;
  final count = n < numbers.length ? numbers[n] : '$n';
  return '$count ${n == 1 ? 'ticket' : 'tickets'} ${goals[r.category] ?? 'to dinner'}';
}

String _plain(double n) =>
    n == n.roundToDouble() ? n.toInt().toString() : n.toString();

String prettyTime(int minutes) {
  if (minutes >= 1440) {
    final days = (minutes / 1440 * 2).round() / 2;
    return days == 1 ? '1 day' : '${_plain(days)} days';
  }
  if (minutes < 60) return '${math.max(5, (minutes / 5).round() * 5)} min';
  return '${_plain((minutes / 30).round() / 2)} hr';
}

/// Small typos in the recipe files: "steak!." and "1 1/2cup".
String tidy(String text) => text
    .trim()
    .replaceAll(RegExp(r'!\.(?=\s|$)'), '!')
    .replaceAllMapped(RegExp(r'(\d)(cups?|tablespoons?|teaspoons?)\b'),
        (m) => '${m[1]} ${m[2]}');

/// "Lobster Tacos with Saffron Tortilla" becomes the dish and the rest.
(String, String) splitName(String name) {
  final m = RegExp(r'^(.{8,}?)( with |, | – )(.+)$').firstMatch(name);
  if (m == null || name.length <= 30) return (name, '');
  return (m[1]!, '${m[2] == ' with ' ? 'with ' : ''}${m[3]}');
}

/// Breaks a name into even lines, so it fills the bubble instead of leaving
/// one word on the last line.
List<String> evenLines(String name) {
  final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [''];
  final most = name.length <= 9 ? 1 : (name.length <= 26 ? 2 : 3);
  List<String>? best;
  int longest(List<String> lines) =>
      lines.fold(0, (a, l) => math.max(a, l.length));

  void place(int i, List<String> lines) {
    if (i == words.length) {
      final b = best;
      if (b == null ||
          longest(lines) < longest(b) ||
          (longest(lines) == longest(b) && lines.length < b.length)) {
        best = lines;
      }
      return;
    }
    place(i + 1, [...lines.take(lines.length - 1), '${lines.last} ${words[i]}']);
    if (lines.length < most) place(i + 1, [...lines, words[i]]);
  }

  place(1, [words.first]);
  return best!;
}

/// Font size for those lines, in hundredths of the width, so the longest one
/// always fits.
double nameFactor(List<String> lines) => math.min(
    14.6, 112 / math.max(1, lines.fold<int>(0, (a, l) => math.max(a, l.length))));

// ── Times ────────────────────────────────────────────────────────────────────

final RegExp _duration = RegExp(
    r'(about |another )?(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*(\d+(?:\.\d+)?))?[\s-]*'
    r'(seconds?|secs?|minutes?|mins?|hours?|hrs?)\b',
    caseSensitive: false);
final RegExp _temperature =
    RegExp(r'\d{2,3}(?:\s*[-–]\s*\d{2,3})?\s?°\s?[FC]');

class StepTimer {
  final Duration duration;
  final String label;

  const StepTimer(this.duration, this.label);
}

/// A timer for each time a step names. For "25-30 minutes" it is 25, which is
/// when to start checking.
List<StepTimer> timersIn(String text) {
  final found = <int, StepTimer>{};
  for (final m in _duration.allMatches(text)) {
    final unit = m[4]![0].toLowerCase();
    final perUnit = unit == 's' ? 1 : (unit == 'm' ? 60 : 3600);
    final seconds = (double.parse(m[2]!) * perUnit).round();
    if (seconds < 20) continue;
    final short = unit == 's' ? 'sec' : (unit == 'm' ? 'min' : 'hr');
    found.putIfAbsent(
        seconds, () => StepTimer(Duration(seconds: seconds), '${m[2]} $short'));
  }
  return found.values.toList();
}

/// Start and end of every time and temperature, to print in bold.
List<(int, int)> boldRanges(String text) {
  final ranges = [
    for (final m in _duration.allMatches(text))
      (m.start + (m[1]?.length ?? 0), m.end),
    for (final m in _temperature.allMatches(text)) (m.start, m.end),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final out = <(int, int)>[];
  for (final r in ranges) {
    if (out.isEmpty || r.$1 >= out.last.$2) out.add(r);
  }
  return out;
}

// ── Ingredients a step uses ──────────────────────────────────────────────────

const Set<String> _tooCommon = {
  'fresh', 'large', 'small', 'whole', 'ground', 'kosher', 'unsalted', 'salted',
  'extra', 'virgin', 'fine', 'finely', 'dried', 'heavy', 'black', 'white',
  'yellow', 'color', 'ears', 'granulated', 'divided', 'optional', 'good',
  'quality', 'powder', 'sheet', 'sheets', 'leaves', 'plus', 'more', 'with',
  'from', 'into', 'neutral', 'pure', 'high',
};

String _forMatching(String text) => SubstitutionService.plain(text)
    .replaceAll('tomato paste', 'tomatopaste')
    .replaceAll(RegExp(r'half (?:&|and) half'), 'halfandhalf')
    // "corn mixture" is something you already made, not the corn
    .replaceAll(RegExp(r'\w+ mixture'), '')
    .replaceAll(RegExp(r'\b(?:second|first|other)? ?half\b'), '');

/// The part's ingredients that a step names, so nobody has to scroll back.
List<Ingredient> usedIn(List<Ingredient> ingredients, String step) {
  if (RegExp(r'\ball (?:the )?ingredients\b', caseSensitive: false)
      .hasMatch(step)) {
    return ingredients;
  }
  final text = ' ${_forMatching(step)} ';
  return ingredients.where((ing) {
    final words = _forMatching(ing.item)
        .split(RegExp(r'[^a-z]+'))
        .where((w) => w.length > 2 && !_tooCommon.contains(w));
    return words
        .any((w) => text.contains(' ${w.replaceFirst(RegExp(r'(es|s)$'), '')}'));
  }).toList();
}

// ── Special gear ─────────────────────────────────────────────────────────────

final Map<String, RegExp> _gear = {
  'sous vide': RegExp(r'sous[- ]vide|immersion circulator', caseSensitive: false),
  'vacuum sealer': RegExp(r'vacuum', caseSensitive: false),
  'whipping siphon': RegExp(r'siphon|espuma|n.?o charg', caseSensitive: false),
  'smoking gun': RegExp(r'smoking gun|smoke gun', caseSensitive: false),
  'spherification kit': RegExp(r'alginate|spherif', caseSensitive: false),
  'centrifuge': RegExp(r'centrifuge', caseSensitive: false),
  'dehydrator': RegExp(r'dehydrator', caseSensitive: false),
  'smoker': RegExp(r'\bsmoker\b', caseSensitive: false),
  'pasta roller': RegExp(
      r'(?:pasta|lasagna)(?: sheet)? (?:roller|machine|maker)',
      caseSensitive: false),
};

/// Equipment most home kitchens don't have.
List<String> gearOf(Recipe r) {
  final text = [
    for (final t in r.specialtools) t.item,
    for (final p in partsOf(r))
      for (final s in p.steps) s.instruction,
  ].join(' ');
  return [
    for (final g in _gear.entries)
      if (g.value.hasMatch(text)) g.key,
  ];
}
