import 'package:flutter_test/flutter_test.dart';
import 'package:prototype/infrastructure/audio/punctuation_audio.dart';

void main() {
  group('PunctuationAudio.pauseMs', () {
    test('returns expected pause durations for French punctuation', () {
      expect(PunctuationAudio.pauseMs('Bonjour.'), 350);
      expect(PunctuationAudio.pauseMs('Vraiment ?'), 350);
      expect(PunctuationAudio.pauseMs('Incroyable !'), 350);
      expect(PunctuationAudio.pauseMs('Il hésita…'), 420);
      expect(PunctuationAudio.pauseMs('Il hésita...'), 420);
      expect(PunctuationAudio.pauseMs('Voici :'), 220);
      expect(PunctuationAudio.pauseMs('Première partie ;'), 220);
      expect(PunctuationAudio.pauseMs('Dit-il —'), 220);
      expect(PunctuationAudio.pauseMs('Dit-il –'), 220);
      expect(PunctuationAudio.pauseMs('Ensuite,'), 120);
      expect(PunctuationAudio.pauseMs('Sans ponctuation'), 0);
    });

    test('strips trailing quotes and closing brackets before measuring', () {
      expect(PunctuationAudio.pauseMs('« Venez ! »'), 350);
      expect(PunctuationAudio.pauseMs('« Attendez… »'), 420);
      expect(PunctuationAudio.pauseMs('(note importante ;)'), 220);
    });

    test('extends breath pauses at passage end', () {
      expect(PunctuationAudio.pauseMs('Bonjour.', isPassageEnd: true), 550);
      expect(PunctuationAudio.pauseMs('Vraiment ?', isPassageEnd: true), 550);
      expect(PunctuationAudio.pauseMs('Incroyable !', isPassageEnd: true), 550);
      expect(PunctuationAudio.pauseMs('Il hésita…', isPassageEnd: true), 600);
      expect(PunctuationAudio.pauseMs('Il hésita...', isPassageEnd: true), 600);
      expect(PunctuationAudio.pauseMs('Ensuite,', isPassageEnd: true), 120);
    });
  });
}
