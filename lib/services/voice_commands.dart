/// What someone can ask for in Cook Mode without touching the phone.
enum VoiceAction { next, back, repeat, startTimer, stopTimer }

class VoiceCommand {
  final VoiceAction action;

  /// How long the timer should run. Null means the time the step names.
  final Duration? length;

  /// How long to wait for more words before acting on it.
  final Duration wait;

  const VoiceCommand(this.action, {this.length, this.wait = Duration.zero});
}

/// Finds a command in the words heard so far, or null when there is none.
///
/// [all] is everything heard since the phone started listening. [recent]
/// leaves out what was said before the last long pause, so that a "5 minutes"
/// from an earlier chat doesn't end up in a timer. The microphone is always
/// on, so most of what it hears is kitchen talk that means nothing here.
VoiceCommand? readCommand(String all,
    {String? recent, required bool stepHasTimer}) {
  final lately = (recent ?? all).toLowerCase();
  if (_says(lately, 'timers?')) {
    if (_says(lately, 'cancel|stop|clear')) {
      return const VoiceCommand(VoiceAction.stopTimer);
    }
    // Timers wait a moment, because more words can change them: "1" becomes
    // "1 hour 30 minutes", and "start the timer" becomes "...for 5 minutes".
    final length = timerLength(lately);
    if (length != null && length > Duration.zero) {
      return VoiceCommand(VoiceAction.startTimer,
          length: length, wait: const Duration(milliseconds: 700));
    }
    // "Where's that timer... next" has moved on from the timer
    final afterTimer = lately.substring(lately.lastIndexOf('timer') + 5);
    final movedOn = _says(afterTimer, 'next|back|previous|repeat');
    if (length == null && stepHasTimer && !movedOn) {
      return const VoiceCommand(VoiceAction.startTimer,
          wait: Duration(milliseconds: 1200));
    }
  }
  final words = all.toLowerCase();
  if (_says(words, 'next')) return const VoiceCommand(VoiceAction.next);
  if (_says(words, 'back|previous')) {
    return const VoiceCommand(VoiceAction.back);
  }
  if (_says(words, 'repeat|again')) {
    return const VoiceCommand(VoiceAction.repeat);
  }
  return null;
}

/// Whole words only: "against" isn't "again".
bool _says(String text, String words) => RegExp('\\b(?:$words)\\b').hasMatch(text);

const Map<String, int> _spokenNumbers = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5,
  'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10,
  'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14,
  'fifteen': 15, 'twenty': 20, 'thirty': 30, 'forty': 40,
  'fifty': 50, 'sixty': 60,
};

/// The time in a spoken phrase. It adds hours, minutes and seconds together
/// ("1 hour 30 minutes", "1 1/2 hours") and takes a bare number as minutes.
Duration? timerLength(String text) {
  var t = ' ${text.toLowerCase()} ';
  t = t.replaceAllMapped(
      RegExp(r'(\d+)\s+1\s*/\s*2\b'), (m) => '${m.group(1)}.5');
  t = t.replaceAll(RegExp(r'\bone and a half\b'), '1.5');
  t = t.replaceAllMapped(
      RegExp(r'\b(\d+) and a half\b'), (m) => '${m.group(1)}.5');
  t = t.replaceAll(RegExp(r'\bhalf an? hour\b'), '0.5 hour');
  t = t.replaceAll(RegExp(r'\ban hour\b'), '1 hour');
  t = t.replaceAll(RegExp(r'\ba minute\b'), '1 minute');
  // Phones usually write numbers as digits, but not always
  t = t.replaceAllMapped(
      RegExp(r'\b(twenty|thirty|forty|fifty)[\s-]'
          r'(one|two|three|four|five|six|seven|eight|nine)\b'),
      (m) => '${_spokenNumbers[m.group(1)]! + _spokenNumbers[m.group(2)]!}');
  _spokenNumbers.forEach((word, number) {
    t = t.replaceAll(RegExp('\\b$word\\b'), '$number');
  });

  double? before(String unit) {
    final m = RegExp('(\\d+(?:\\.\\d+)?)\\s*(?:$unit)\\b').firstMatch(t);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  final hours = before('hours?|hrs?');
  final minutes = before('minutes?|mins?');
  final seconds = before('seconds?|secs?');
  if (hours != null || minutes != null || seconds != null) {
    return Duration(
        seconds: ((hours ?? 0) * 3600 + (minutes ?? 0) * 60 + (seconds ?? 0))
            .round());
  }
  // A number with no unit only counts after "timer": "add 2 eggs then start
  // the timer" means the step's own time, not two minutes
  final bare =
      RegExp(r'\d+').firstMatch(t.substring(t.lastIndexOf('timer') + 1));
  return bare == null ? null : Duration(minutes: int.parse(bare.group(0)!));
}
