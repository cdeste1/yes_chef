/// A listening session stays open through silence, so what it has heard can
/// start with kitchen talk from long before the command. This keeps only the
/// part a command should be read from.
///
/// Without the word "timer" that is everything. With it, a "next", "back" or
/// "repeat" said afterwards wins; otherwise it is the word "timer", what
/// follows it, and the few words before it ("1 hour 30 minute timer").
String commandPhrase(String heard) {
  final words = heard.toLowerCase().trim().split(RegExp(r'\s+'));
  final timer = words.lastIndexWhere((w) => w.contains('timer'));
  if (timer < 0) return words.join(' ');

  final after = words.sublist(timer + 1).join(' ');
  if (RegExp(r'\b(next|back|previous|repeat)\b').hasMatch(after)) return after;

  return words.sublist(timer < 6 ? 0 : timer - 6).join(' ');
}
