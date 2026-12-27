import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:prototype/domain/pronunciation_lexicon.dart';
import 'package:prototype/features/listening/french_text_normalizer.dart';
import 'package:prototype/features/listening/prepared_text_map.dart';
import 'package:prototype/infrastructure/files/audio_cache.dart';
import 'package:prototype/infrastructure/files/pronunciation_lexicon_store.dart';

void main() {
  group('PronunciationLexicon', () {
    test('handles French accents and word boundaries safely', () {
      final lexicon = PronunciationLexicon([
        PronunciationRule(
          id: 'r1',
          source: 'Paris',
          replacement: 'Pa-ri',
        ),
        PronunciationRule(
          id: 'r2',
          source: 'Édouard',
          replacement: 'É-dou-ar',
        ),
      ]);

      final normalized = const FrenchTextNormalizer().normalize(
        'Le Parisien Édouard visite Paris demain.',
        lexicon: lexicon,
      );

      expect(
        normalized.speech,
        'Le Parisien É-dou-ar visite Pa-ri demain.',
      );
      expect(
        normalized.source,
        'Le Parisien Édouard visite Paris demain.',
      );
    });

    test('applies deterministic priority: book beats global, longer beats shorter', () {
      final lexicon = PronunciationLexicon([
        PronunciationRule(
          id: 'g1',
          source: 'Jean',
          replacement: 'Jan-global',
        ),
        PronunciationRule(
          id: 'g2',
          source: 'Jean-Luc',
          replacement: 'Jan-Luk',
        ),
        PronunciationRule(
          id: 'b1',
          source: 'Jean',
          replacement: 'Jan-livre',
          bookId: 'book-1',
        ),
      ]);

      final forBook1 = const FrenchTextNormalizer().normalize(
        'Jean-Luc parle à Jean.',
        lexicon: lexicon,
        bookId: 'book-1',
      );
      expect(forBook1.speech, 'Jan-livre-Luc parle à Jan-livre.');

      final forOtherBook = const FrenchTextNormalizer().normalize(
        'Jean-Luc parle à Jean.',
        lexicon: lexicon,
        bookId: 'book-2',
      );
      expect(forOtherBook.speech, 'Jan-Luk parle à Jan-global.');
    });

    test('preserves source span mapping for expansions in PreparedTextMap', () {
      final lexicon = PronunciationLexicon([
        PronunciationRule(
          id: 'r1',
          source: 'SNCF',
          replacement: 'ès èn cé èf',
        ),
      ]);

      final source = 'Le train SNCF part à 14h.';
      final map = PreparedTextMap.fromSource(source, lexicon: lexicon);

      expect(map.prepared, 'Le train ès èn cé èf part à quatorze heures.');
      final sncfStart = source.indexOf('SNCF');
      final sncfEnd = sncfStart + 'SNCF'.length;

      final expandedStart = map.prepared.indexOf('ès');
      final expandedEnd = map.prepared.indexOf('èf') + 'èf'.length;
      final mapped = map.sourceRange(expandedStart, expandedEnd);
      expect(mapped, isNotNull);
      expect(mapped!.start, sncfStart);
      expect(mapped.end, sncfEnd);
    });

    test('disabling or removing a rule changes cache identity cleanly', () {
      final rule = PronunciationRule(
        id: 'r1',
        source: 'Arsène',
        replacement: 'Ar-sène',
      );
      final activeLex = PronunciationLexicon([rule]);
      final disabledLex = PronunciationLexicon([rule.copyWith(enabled: false)]);

      final keyBase = AudioCache.key(
        bundleDigest: 'digest',
        voice: 'ff_siwis',
        text: 'Bonjour',
        normalizerVersion: FrenchTextNormalizer.version,
        lexiconVersion: PronunciationLexicon.empty.versionDigest(),
      );
      final keyActive = AudioCache.key(
        bundleDigest: 'digest',
        voice: 'ff_siwis',
        text: 'Bonjour',
        normalizerVersion: FrenchTextNormalizer.version,
        lexiconVersion: activeLex.versionDigest(),
      );
      final keyDisabled = AudioCache.key(
        bundleDigest: 'digest',
        voice: 'ff_siwis',
        text: 'Bonjour',
        normalizerVersion: FrenchTextNormalizer.version,
        lexiconVersion: disabledLex.versionDigest(),
      );

      expect(keyActive, isNot(equals(keyBase)));
      expect(keyDisabled, equals(keyBase));
    });

    test('rejects invalid bounds and treats regex metacharacters as literals', () {
      expect(
        () => PronunciationRule(id: 'r', source: '', replacement: 'a'),
        throwsArgumentError,
      );
      expect(
        () => PronunciationRule(
          id: 'r',
          source: 'a' * (PronunciationRule.maxSourceLength + 1),
          replacement: 'b',
        ),
        throwsArgumentError,
      );
      expect(
        () => PronunciationRule(id: 'r', source: 'a\nb', replacement: 'c'),
        throwsArgumentError,
      );

      // Unsafe regex pattern is matched literally without catastrophic backtracking.
      final regexLike = PronunciationLexicon([
        PronunciationRule(
          id: 'r-regex',
          source: '(a+)+',
          replacement: 'alpha',
        ),
      ]);
      final result = const FrenchTextNormalizer().normalize(
        'Test (a+)+ et aaaaaaaaaaaaaaaaaaaaaaaa!',
        lexicon: regexLike,
      );
      expect(result.speech, 'Test alpha et aaaaaaaaaaaaaaaaaaaaaaaa!');
    });

    test('PronunciationLexiconStore persists upsert, toggle, and removal', () async {
      final dir = await Directory.systemTemp.createTemp('ureader-lexicon-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/rules.json');

      final store = PronunciationLexiconStore(file);
      await store.load();
      expect(store.rules, isEmpty);

      final rule = PronunciationRule(
        id: 'r1',
        source: 'M.',
        replacement: 'monsieur',
      );
      await store.upsert(rule);
      await store.setEnabled('r1', false);

      final reloaded = PronunciationLexiconStore(file);
      await reloaded.load();
      expect(reloaded.rules.length, 1);
      expect(reloaded.rules.single.enabled, isFalse);

      await reloaded.remove('r1');
      expect(reloaded.rules, isEmpty);
    });

    test('built-in French rules apply by default and are overridden by user rules', () {
      final builtInOnly = PronunciationLexicon(const [], includeBuiltIns: true);
      final resBuiltIn = const FrenchTextNormalizer().normalize(
        'Un bon week-end avec un oignon.',
        lexicon: builtInOnly,
      );
      expect(resBuiltIn.speech, 'Un bon ouik-ènde avec un ognon.');

      final withUserOverride = PronunciationLexicon(
        [
          PronunciationRule(
            id: 'u1',
            source: 'week-end',
            replacement: 'wik-end',
          ),
        ],
        includeBuiltIns: true,
      );
      final resOverride = const FrenchTextNormalizer().normalize(
        'Un bon week-end avec un oignon.',
        lexicon: withUserOverride,
      );
      expect(resOverride.speech, 'Un bon wik-end avec un ognon.');
    });
  });
}
