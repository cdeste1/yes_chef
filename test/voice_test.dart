import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:yes_chef/services/voice_commands.dart';
import 'package:yes_chef/services/voice_listener.dart';

/// A pretend phone. It hums while it listens, as real ones do.
class _Phone implements SpeechEngine {
  int listens = 0;
  bool allowed = true;

  /// Turns sessions down without a word, as an iPhone does when the last one
  /// is still open.
  bool refuses = false;

  late void Function(String) _status;
  void Function(String)? _words;
  Timer? _hum;

  @override
  bool isListening = false;

  @override
  Future<bool> open({
    required void Function(String status) onStatus,
    required void Function() onError,
  }) async {
    _status = onStatus;
    return allowed;
  }

  @override
  Future<void> listen({
    required void Function(String words) onWords,
    required void Function() onSound,
  }) async {
    listens++;
    if (refuses || isListening) return;
    isListening = true;
    _words = onWords;
    _hum = Timer.periodic(const Duration(milliseconds: 200), (_) => onSound());
    _status('listening');
  }

  @override
  Future<void> cancel() async {
    if (isListening) end();
  }

  void end() {
    isListening = false;
    _hum?.cancel();
    _status('done');
  }

  /// The microphone dies and nobody is told.
  void goDeaf() => _hum?.cancel();

  void hear(String words) => _words?.call(words);
}

void main() {
  VoiceAction? action(String words, {bool stepHasTimer = false}) =>
      readCommand(words, stepHasTimer: stepHasTimer)?.action;

  group('commands', () {
    test('the ones on the screen', () {
      expect(action('next'), VoiceAction.next);
      expect(action('OK, Next.'), VoiceAction.next);
      expect(action('go back'), VoiceAction.back);
      expect(action('previous step'), VoiceAction.back);
      expect(action('repeat'), VoiceAction.repeat);
      expect(action('say that again'), VoiceAction.repeat);
      expect(action('start the timer', stepHasTimer: true),
          VoiceAction.startTimer);
      expect(action('stop the timer'), VoiceAction.stopTimer);
    });

    test('kitchen talk does nothing', () {
      expect(action('lean it against the wall'), isNull);
      expect(action('put the background music on'), isNull);
      expect(action('5 minutes until dinner'), isNull);
    });

    test('a timer nobody can set does not swallow the next word', () {
      expect(action('start the timer'), isNull);
      expect(action('start the timer next'), VoiceAction.next);
    });

    test('timer lengths', () {
      Duration? length(String words) =>
          readCommand(words, stepHasTimer: true)?.length;
      expect(length('timer for 5 minutes'), const Duration(minutes: 5));
      expect(length('timer for five minutes'), const Duration(minutes: 5));
      expect(length('timer twenty five minutes'), const Duration(minutes: 25));
      expect(length('timer for 1 hour 30 minutes'),
          const Duration(minutes: 90));
      expect(length('timer for 1 1/2 hours'), const Duration(minutes: 90));
      expect(length('timer for half an hour'), const Duration(minutes: 30));
      expect(length('set a timer for 10'), const Duration(minutes: 10));
      expect(length('start the timer'), isNull);
    });

    test('a number said before "timer" is not its length', () {
      final command =
          readCommand('add 2 eggs then start the timer', stepHasTimer: true);
      expect(command!.action, VoiceAction.startTimer);
      expect(command.length, isNull);
    });

    test('next said after a mention of the timer moves on', () {
      expect(action('where is that timer oh well next', stepHasTimer: true),
          VoiceAction.next);
      expect(action('start the timer again', stepHasTimer: true),
          VoiceAction.startTimer);
    });

    test('a time from an earlier chat stays out of the timer', () {
      final command = readCommand(
          'dinner is in 5 minutes I think start the timer',
          recent: 'I think start the timer',
          stepHasTimer: true);
      expect(command!.action, VoiceAction.startTimer);
      expect(command.length, isNull);
    });
  });

  group('listening', () {
    late _Phone phone;
    late VoiceListener voice;
    late List<String> heard, recently;
    late int refused;

    setUp(() {
      phone = _Phone();
      heard = [];
      recently = [];
      refused = 0;
      voice = VoiceListener(
        engine: phone,
        onHeard: (all, recent) {
          heard.add(all);
          recently.add(recent);
        },
        onChanged: () {},
        onRefused: () => refused++,
      );
    });

    Future<void> seconds(WidgetTester tester, double n) =>
        tester.pump(Duration(milliseconds: (n * 1000).round()));

    testWidgets('still hears after a long silence', (tester) async {
      voice.turnOn();
      await seconds(tester, 40);
      expect(phone.listens, 1);
      expect(voice.isListening, isTrue);
      phone.hear('next');
      expect(heard, ['next']);
      voice.dispose();
    });

    testWidgets('starts over before the phone gives up', (tester) async {
      voice.turnOn();
      await seconds(tester, 52);
      expect(phone.listens, 2);
      expect(voice.isListening, isTrue);
      voice.dispose();
    });

    testWidgets('does not start over in the middle of a sentence',
        (tester) async {
      voice.turnOn();
      await seconds(tester, 49);
      phone.hear('set a timer');
      await seconds(tester, 2);
      expect(phone.listens, 1);
      phone.hear('set a timer for 5 minutes');
      expect(heard.last, 'set a timer for 5 minutes');
      await seconds(tester, 10);
      expect(phone.listens, 2);
      voice.dispose();
    });

    testWidgets('carries on when the phone ends a session', (tester) async {
      voice.turnOn();
      await seconds(tester, 10);
      phone.end();
      expect(voice.isListening, isFalse);
      await seconds(tester, 1);
      expect(voice.isListening, isTrue);
      voice.dispose();
    });

    testWidgets('says so when the phone does not listen, and tries again',
        (tester) async {
      phone.refuses = true;
      voice.turnOn();
      await seconds(tester, 1);
      expect(voice.isListening, isFalse);
      await seconds(tester, 15);
      expect(voice.isListening, isFalse);
      expect(voice.isStruggling, isTrue);
      phone.refuses = false;
      await seconds(tester, 5);
      expect(voice.isListening, isTrue);
      await seconds(tester, 4);
      expect(voice.isStruggling, isFalse);
      voice.dispose();
    });

    testWidgets('notices a microphone that died', (tester) async {
      voice.turnOn();
      await seconds(tester, 5);
      phone.goDeaf();
      await seconds(tester, 5);
      expect(phone.listens, 2);
      expect(voice.isListening, isTrue);
      voice.dispose();
    });

    testWidgets('hears nothing while the app talks', (tester) async {
      voice.turnOn();
      await seconds(tester, 1);
      voice.hold();
      expect(phone.isListening, isFalse);
      phone.hear('next');
      await seconds(tester, 5);
      expect(heard, isEmpty);
      expect(phone.isListening, isFalse);
      voice.release();
      await seconds(tester, 1);
      expect(voice.isListening, isTrue);
      voice.dispose();
    });

    testWidgets('forgets a command once it is done', (tester) async {
      voice.turnOn();
      await seconds(tester, 1);
      phone.hear('next');
      voice.restart();
      phone.hear('next next'); // the old session, a moment late
      await seconds(tester, 1);
      expect(heard, ['next']);
      expect(voice.isListening, isTrue);
      voice.dispose();
    });

    testWidgets('leaves out what came before a long pause', (tester) async {
      voice.turnOn();
      await seconds(tester, 1);
      phone.hear('dinner is in 5 minutes I think');
      await seconds(tester, 4);
      phone.hear('dinner is in 5 minutes I think start the timer');
      expect(recently.last, 'I think start the timer');
      voice.dispose();
    });

    testWidgets('stays off when the phone does not allow it', (tester) async {
      phone.allowed = false;
      voice.turnOn();
      await seconds(tester, 5);
      expect(refused, 1);
      expect(voice.isOn, isFalse);
      expect(phone.listens, 0);
      voice.dispose();
    });
  });
}
