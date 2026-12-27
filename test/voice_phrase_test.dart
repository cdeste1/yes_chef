import 'package:flutter_test/flutter_test.dart';
import 'package:yes_chef/services/voice_phrase.dart';

void main() {
  test('a command is read from the latest words', () {
    expect(commandPhrase('Next'), 'next');
    expect(commandPhrase('set a timer for 5 minutes'),
        'set a timer for 5 minutes');
    expect(commandPhrase('1 hour 30 minute timer'), '1 hour 30 minute timer');
  });

  test('earlier talk is left out of a timer command', () {
    expect(
        commandPhrase('we need 2 eggs and then some flour ok now '
            'can you please start the timer'),
        'now can you please start the timer');
  });

  test('next said after a mention of the timer still moves on', () {
    expect(commandPhrase('where is that timer oh well next'), 'oh well next');
  });
}
