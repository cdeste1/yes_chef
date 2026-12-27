import 'dart:async';
import 'dart:math' as math;
import 'package:speech_to_text/speech_to_text.dart';

/// The part of the phone's speech recognition that [VoiceListener] uses.
/// Tests put a pretend phone here.
abstract class SpeechEngine {
  /// Asks for permission the first time. False means it wasn't given.
  Future<bool> open({
    required void Function(String status) onStatus,
    required void Function() onError,
  });

  Future<void> listen({
    required void Function(String words) onWords,
    required void Function() onSound,
  });

  Future<void> cancel();

  /// Whether the phone says that it is listening.
  bool get isListening;
}

class PhoneSpeechEngine implements SpeechEngine {
  final SpeechToText _speech = SpeechToText();

  @override
  bool get isListening => _speech.isListening;

  @override
  Future<bool> open({
    required void Function(String status) onStatus,
    required void Function() onError,
  }) async {
    final allowed = await _speech.initialize(
        onStatus: onStatus, onError: (_) => onError());
    // There is one SpeechToText for the whole app, and initialize() keeps the
    // handlers it got the first time. Without these two lines, the second time
    // someone opens Cook Mode it never hears that a session has ended.
    _speech.statusListener = onStatus;
    _speech.errorListener = (_) => onError();
    return allowed;
  }

  @override
  Future<void> listen({
    required void Function(String words) onWords,
    required void Function() onSound,
  }) async {
    await _speech.listen(
      onResult: (result) => onWords(result.recognizedWords),
      onSoundLevelChange: (_) => onSound(),
      // No pauseFor: it ends the session after that much silence, and a cook
      // is silent most of the time. VoiceListener decides when to start over.
      listenOptions: SpeechListenOptions(
        // A late error from the last session would cancel the new one
        cancelOnError: false,
        partialResults: true,
        listenMode: ListenMode.confirmation,
      ),
    );
  }

  @override
  Future<void> cancel() => _speech.cancel();
}

/// Keeps the phone listening for as long as Cook Mode wants it to.
///
/// Phones end a listening session after about a minute, and sometimes without
/// saying so. This starts a new one before that, notices when a session has
/// died, and tries again. [isListening] is true only while the phone really
/// listens, never while it is still starting. Nothing happens until the first
/// [turnOn] or [release].
class VoiceListener {
  /// [all] is everything heard in this session, [recent] only what came after
  /// the last long pause.
  final void Function(String all, String recent) onHeard;

  /// [isOn], [isListening] or [isStruggling] changed.
  final void Function() onChanged;

  /// The phone doesn't let the app listen.
  final void Function() onRefused;

  final SpeechEngine _engine;

  VoiceListener({
    required this.onHeard,
    required this.onChanged,
    required this.onRefused,
    SpeechEngine? engine,
  }) : _engine = engine ?? PhoneSpeechEngine();

  /// Between two sessions. The phone needs a moment to put the last one away.
  static const Duration _breath = Duration(milliseconds: 250);

  /// Phones stop at about a minute, so start over a little earlier.
  static const Duration _renewAfter = Duration(seconds: 50);

  static const Duration _longPause = Duration(seconds: 3);

  bool _on = true;
  bool _held = false;
  bool _closed = false;
  bool _opened = false;

  /// Goes up with every start and stop, so that whatever a session still says
  /// after its end can be told apart and left alone.
  int _session = 0;
  bool _active = false;
  bool _listening = false;
  int _failures = 0;

  bool _hearsSound = false;
  int _secondsWithoutSound = 0;
  int _secondsStarting = 0;
  int _renewDelays = 0;

  String _words = '';
  int _wordsBeforePause = 0;

  Timer? _start;
  Timer? _pulse;
  Timer? _renew;
  Timer? _steady;
  Timer? _pause;

  bool get isOn => _on;
  bool get isListening => _listening;

  /// It keeps failing to start. It goes on trying.
  bool get isStruggling => _failures > 2;

  bool get _wanted => _on && !_held && !_closed;

  void turnOn() {
    _on = true;
    _failures = 0;
    if (!_active) _startIn(Duration.zero);
    onChanged();
  }

  void turnOff() {
    _on = false;
    _stop();
    onChanged();
  }

  /// Stops listening while the app itself talks.
  void hold() {
    _held = true;
    _stop();
  }

  void release() {
    _held = false;
    if (!_active) _startIn(_breath);
  }

  /// Starts over with nothing heard, after acting on a command.
  void restart() {
    _stop();
    _startIn(_breath);
  }

  void dispose() {
    _closed = true;
    _stop();
  }

  void _startIn(Duration wait) {
    _start?.cancel();
    if (_wanted) _start = Timer(wait, _listen);
  }

  void _stop() {
    _session++;
    for (final timer in [_start, _pulse, _renew, _steady, _pause]) {
      timer?.cancel();
    }
    final wasActive = _active;
    _active = false;
    _setListening(false);
    if (wasActive && _opened) _cancel();
  }

  Future<void> _cancel() async {
    try {
      await _engine.cancel();
    } catch (_) {
      // Nothing was open.
    }
  }

  Future<void> _listen() async {
    if (!_wanted || _active) return;
    final session = ++_session;
    bool current() => session == _session && _wanted;
    _active = true;
    _words = '';
    _wordsBeforePause = 0;
    _secondsWithoutSound = 0;
    _secondsStarting = 0;
    _renewDelays = 0;
    try {
      if (_opened) {
        // A session that is still open makes the phone turn down the next one,
        // without an error or any other sign
        await _engine.cancel();
      } else {
        final allowed =
            await _engine.open(onStatus: _onStatus, onError: _onError);
        if (_closed) return;
        if (!allowed) {
          _active = false;
          _on = false;
          onChanged();
          onRefused();
          return;
        }
        _opened = true;
      }
      if (!current()) return;
      await _engine.listen(
        onWords: (words) {
          if (current()) _onWords(words);
        },
        onSound: () {
          _hearsSound = true;
          if (current()) _secondsWithoutSound = 0;
        },
      );
    } catch (_) {
      if (session == _session) _ended();
      return;
    }
    if (!current()) {
      // Stopped while it was starting
      if (!_active) await _cancel();
      return;
    }
    _pulse = Timer.periodic(const Duration(seconds: 1), (_) => _check());
    if (_engine.isListening) _confirm();
  }

  void _onStatus(String status) {
    if (_closed || !_active) return;
    if (status == SpeechToText.listeningStatus) {
      _confirm();
    } else if (_listening &&
        (status == SpeechToText.notListeningStatus ||
            status == SpeechToText.doneStatus)) {
      _ended();
    }
  }

  void _onError() {
    if (!_closed && _listening) _ended();
  }

  void _confirm() {
    if (_listening) return;
    _renew = Timer(_renewAfter, _renewWhenQuiet);
    _steady = Timer(const Duration(seconds: 3), () {
      if (_failures == 0) return;
      _failures = 0;
      onChanged();
    });
    _setListening(true);
  }

  /// Once a second: is the phone still listening?
  void _check() {
    if (!_listening) {
      if (++_secondsStarting >= 2) _ended();
      return;
    }
    // Sound levels keep coming even in a quiet room. When they stop, so has
    // the microphone, for example after a call or Siri.
    if (_hearsSound && ++_secondsWithoutSound >= 3) return _ended();
    if (!_engine.isListening) _ended();
  }

  void _ended() {
    _stop();
    final wait = _breath * (1 << math.min(_failures, 4));
    _failures++;
    _startIn(wait);
    onChanged();
  }

  /// Doesn't cut anyone off in the middle of a sentence.
  void _renewWhenQuiet() {
    if ((_pause?.isActive ?? false) && _renewDelays++ < 3) {
      _renew = Timer(const Duration(seconds: 2), _renewWhenQuiet);
      return;
    }
    restart();
  }

  void _onWords(String words) {
    _pause?.cancel();
    _pause = Timer(_longPause, () => _wordsBeforePause = _split(_words).length);
    _words = words;
    final list = _split(words);
    // The phone started its text over
    if (list.length < _wordsBeforePause) _wordsBeforePause = 0;
    // It can still join or split a word it heard before the pause, so look a
    // little further back
    final from = math.max(0, _wordsBeforePause - 2);
    onHeard(words, list.skip(from).join(' '));
  }

  static List<String> _split(String text) =>
      text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  void _setListening(bool value) {
    if (_listening == value) return;
    _listening = value;
    if (!_closed) onChanged();
  }
}
