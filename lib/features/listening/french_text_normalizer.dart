import '../../domain/pronunciation_lexicon.dart';

/// Local, conservative speech preparation. Never rewrites the displayed source.
class FrenchTextNormalizer {
  const FrenchTextNormalizer();

  static const version = 'fr-numbers-v4';
  static const _months = [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];
  static final _date = RegExp(
    r'(\d{1,2}) (janvier|février|mars|avril|mai|juin|juillet|août|septembre|octobre|novembre|décembre) (\d{4})',
    caseSensitive: false,
  );
  static final _time = RegExp(
    r'([+-]?\d{1,2})(?:[ \u00a0\u202f]*h(?:[ \u00a0\u202f]*(\d+))?|:(\d+))',
    caseSensitive: false,
  );
  static final _euros = RegExp(
    r'([+-]?\d{1,9}),(\d+)[ \u00a0\u202f]+euros?',
    caseSensitive: false,
  );
  static final _romanContext = RegExp(
    r'\b(chapitre|tome|livre|acte|scène|partie|louis|henri|napoléon|charles|françois|philippe|pie|jean|paul|benoît)[ \u00a0\u202f]+([IVX]{1,6})\b',
    caseSensitive: false,
  );
  static final _romanCentury = RegExp(
    r'\b([IVX]{1,6})(?:e|ème)[ \u00a0\u202f]+(siècle)\b',
    caseSensitive: false,
  );
  static final _ordinal = RegExp(
    r'\b(\d{1,3})(er|re|ère|e|ème)\b',
    caseSensitive: false,
  );
  static final _unit = RegExp(
    r'\b(\d{1,9})[ \u00a0\u202f]+(%|(?:km|°C)\b)',
    caseSensitive: false,
  );
  static final _candidate = RegExp(
    '${_date.pattern}|${_time.pattern}|${_euros.pattern}|'
    '${_romanContext.pattern}|${_romanCentury.pattern}|${_ordinal.pattern}|${_unit.pattern}|'
    r'Mlle|Mme|M\.|Dr\.?|Ste?\.?|n°|etc\.|[-+]?\d+(?:[.,:/-]\d+|[ \u00a0\u202f]\d{3})*%?',
    caseSensitive: false,
  );
  static final _identifier = RegExp(r'[\p{L}\p{N}_]', unicode: true);

  NormalizedFrenchText normalize(
    String source, {
    int maxSourceUnits = 4096,
    PronunciationLexicon? lexicon,
    String? bookId,
  }) {
    if (maxSourceUnits < 1 ||
        maxSourceUnits > 8192 ||
        source.length > maxSourceUnits) {
      throw ArgumentError('Text exceeds preparation limit');
    }
    for (var i = 0; i < source.length; i++) {
      final unit = source.codeUnitAt(i);
      if (unit >= 0xd800 && unit <= 0xdbff) {
        if (++i >= source.length ||
            source.codeUnitAt(i) < 0xdc00 ||
            source.codeUnitAt(i) > 0xdfff) {
          throw ArgumentError('Invalid UTF-16 source');
        }
      } else if (unit >= 0xdc00 && unit <= 0xdfff) {
        throw ArgumentError('Invalid UTF-16 source');
      }
    }
    final output = StringBuffer();
    final spans = <SpeechTextSpan>[];
    void append(int start, int end, String text, {bool forceReplaced = false}) {
      if (start == end) return;
      final speechStart = output.length;
      output.write(text);
      final replaced = forceReplaced || text != source.substring(start, end);
      if (!replaced && spans.isNotEmpty && !spans.last.replaced) {
        final previous = spans.removeLast();
        spans.add(
          SpeechTextSpan(
            previous.sourceStart,
            end,
            previous.speechStart,
            output.length,
            false,
          ),
        );
        return;
      }
      spans.add(
        SpeechTextSpan(start, end, speechStart, output.length, replaced),
      );
    }

    void normalizeSegment(int segStart, int segEnd) {
      if (segStart >= segEnd) return;
      final segment = source.substring(segStart, segEnd);
      var cursor = 0;
      for (final match in _candidate.allMatches(segment)) {
        append(
          segStart + cursor,
          segStart + match.start,
          segment.substring(cursor, match.start),
        );
        final raw = match.group(0)!;
        final absStart = segStart + match.start;
        final absEnd = segStart + match.end;
        final attached =
            (absStart > 0 &&
                _identifier.hasMatch(source.substring(absStart - 1, absStart))) ||
            (absEnd < source.length &&
                _identifier.hasMatch(source.substring(absEnd, absEnd + 1)));
        append(
          absStart,
          absEnd,
          attached ? raw : _replace(raw, source.substring(absEnd)),
        );
        cursor = match.end;
      }
      append(segStart + cursor, segEnd, segment.substring(cursor));
    }

    final lexMatches = lexicon == null || lexicon.isEmpty
        ? const <LexiconMatch>[]
        : lexicon.findMatches(source, bookId: bookId);
    if (lexMatches.isEmpty) {
      normalizeSegment(0, source.length);
    } else {
      var cursor = 0;
      for (final match in lexMatches) {
        normalizeSegment(cursor, match.start);
        append(
          match.start,
          match.end,
          match.replacement,
          forceReplaced: true,
        );
        cursor = match.end;
      }
      normalizeSegment(cursor, source.length);
    }
    return NormalizedFrenchText._(source, output.toString(), spans);
  }

  String _replace(String raw, String following) {
    final title = {
      'Mme': 'madame',
      'Mlle': 'mademoiselle',
      'M.': 'monsieur',
      'Dr': 'docteur',
      'Dr.': 'docteur',
      'St': 'saint',
      'St.': 'saint',
      'Ste': 'sainte',
      'Ste.': 'sainte',
    }[raw];
    if (title != null) {
      return RegExp(r'^[ \u00a0\u202f]+[A-ZÀ-ÖØ-Þ]').hasMatch(following)
          ? title
          : raw;
    }
    if (raw.toLowerCase() == 'etc.') return 'et cetera';
    if (raw.toLowerCase() == 'n°') return 'numéro';
    final romanCtx = _romanContext.firstMatch(raw);
    if (romanCtx != null && romanCtx.group(0) == raw) {
      final value = _parseRoman(romanCtx.group(2)!);
      if (value != null) {
        final label = romanCtx.group(1)!;
        final spoken = value == 1 &&
                RegExp(
                  r'^(louis|henri|napoléon|charles|françois|philippe|pie|jean|paul|benoît)$',
                  caseSensitive: false,
                ).hasMatch(label)
            ? 'premier'
            : _number(value);
        return '$label $spoken';
      }
      return raw;
    }
    final romanCent = _romanCentury.firstMatch(raw);
    if (romanCent != null && romanCent.group(0) == raw) {
      final value = _parseRoman(romanCent.group(1)!);
      if (value != null) {
        return '${_ordinalWord(value, feminine: false)} ${romanCent.group(2)!}';
      }
      return raw;
    }
    final ord = _ordinal.firstMatch(raw);
    if (ord != null && ord.group(0) == raw) {
      final n = int.tryParse(ord.group(1)!);
      if (n != null && n >= 1 && n <= 999) {
        final suffix = ord.group(2)!.toLowerCase();
        return _ordinalWord(n, feminine: suffix == 're' || suffix == 'ère');
      }
      return raw;
    }
    final unitMatch = _unit.firstMatch(raw);
    if (unitMatch != null && unitMatch.group(0) == raw) {
      final n = int.tryParse(unitMatch.group(1)!);
      if (n != null && n >= 0 && n <= 999999999) {
        final u = unitMatch.group(2)!;
        final spokenUnit = switch (u.toLowerCase()) {
          '%' => 'pour cent',
          'km' => n > 1 ? 'kilomètres' : 'kilomètre',
          '°c' => n > 1 ? 'degrés Celsius' : 'degré Celsius',
          _ => u,
        };
        return '${_number(n)} $spokenUnit';
      }
      return raw;
    }
    final euros = _euros.firstMatch(raw);
    if (euros != null && euros.group(0) == raw) {
      if (!RegExp(r'^(0|[1-9]\d{0,8})$').hasMatch(euros.group(1)!) ||
          euros.group(2)!.length != 2) {
        return raw;
      }
      final whole = int.parse(euros.group(1)!);
      final cents = int.parse(euros.group(2)!);
      return '${_number(whole)} euro${whole > 1 ? 's' : ''}'
          '${cents == 0 ? '' : ' ${_number(cents)} centime${cents > 1 ? 's' : ''}'}';
    }
    final date = _date.firstMatch(raw);
    if (date != null && date.group(0) == raw) {
      final day = int.parse(date.group(1)!);
      final month = _months.indexOf(date.group(2)!.toLowerCase()) + 1;
      final year = int.parse(date.group(3)!);
      final actual = DateTime.utc(year, month, day);
      if (year < 1000 ||
          actual.year != year ||
          actual.month != month ||
          actual.day != day ||
          date.group(1)!.startsWith('0')) {
        return raw;
      }
      return '${day == 1 ? 'premier' : _number(day)} '
          '${date.group(2)} ${_number(year)}';
    }
    final time = _time.firstMatch(raw);
    if (time != null && time.group(0) == raw) {
      if (!RegExp(r'^\d{1,2}$').hasMatch(time.group(1)!)) return raw;
      final hour = int.parse(time.group(1)!);
      final minuteText = time.group(2) ?? time.group(3);
      if (minuteText != null && minuteText.length != 2) return raw;
      final minute = int.parse(minuteText ?? '0');
      if (hour > 23 || minute > 59) return raw;
      final hours = hour == 1
          ? 'une heure'
          : '${_number(hour)} heure${hour > 1 ? 's' : ''}';
      return '$hours${minute == 0 ? '' : ' ${_number(minute)}'}';
    }
    if (!RegExp(r'^(0|[1-9]\d{0,8})$').hasMatch(raw)) return raw;
    return _number(int.parse(raw));
  }

  static const _small = [
    'zéro',
    'un',
    'deux',
    'trois',
    'quatre',
    'cinq',
    'six',
    'sept',
    'huit',
    'neuf',
    'dix',
    'onze',
    'douze',
    'treize',
    'quatorze',
    'quinze',
    'seize',
  ];
  static String _number(int n, {bool beforeThousand = false}) {
    if (n < 17) return _small[n];
    if (n < 20) return 'dix-${_small[n - 10]}';
    if (n < 70) {
      final tens = [
        '',
        '',
        'vingt',
        'trente',
        'quarante',
        'cinquante',
        'soixante',
      ][n ~/ 10];
      final unit = n % 10;
      return '$tens${unit == 0
          ? ''
          : unit == 1
          ? '-et-un'
          : '-${_small[unit]}'}';
    }
    if (n < 80) return 'soixante${n == 71 ? '-et-' : '-'}${_number(n - 60)}';
    if (n < 100) {
      return 'quatre-vingt${n == 80
          ? beforeThousand
                ? ''
                : 's'
          : '-${_number(n - 80)}'}';
    }
    if (n < 1000) {
      final hundreds = n ~/ 100;
      final rest = n % 100;
      return '${hundreds == 1 ? '' : '${_small[hundreds]} '}cent'
          '${hundreds > 1 && rest == 0 && !beforeThousand ? 's' : ''}'
          '${rest == 0 ? '' : ' ${_number(rest, beforeThousand: beforeThousand)}'}';
    }
    if (n < 1000000) {
      final thousands = n ~/ 1000;
      return '${thousands == 1 ? '' : '${_number(thousands, beforeThousand: true)} '}mille'
          '${n % 1000 == 0 ? '' : ' ${_number(n % 1000)}'}';
    }
    final millions = n ~/ 1000000;
    return '${_number(millions)} million${millions == 1 ? '' : 's'}'
        '${n % 1000000 == 0 ? '' : ' ${_number(n % 1000000)}'}';
  }

  static int? _parseRoman(String roman) {
    const map = {'I': 1, 'V': 5, 'X': 10};
    final upper = roman.toUpperCase();
    var total = 0;
    for (var i = 0; i < upper.length; i++) {
      final curr = map[upper[i]];
      if (curr == null) return null;
      final next = i + 1 < upper.length ? (map[upper[i + 1]] ?? 0) : 0;
      total += curr < next ? -curr : curr;
    }
    return total >= 1 && total <= 30 ? total : null;
  }

  static String _ordinalWord(int n, {required bool feminine}) {
    if (n == 1) return feminine ? 'première' : 'premier';
    var base = _number(n);
    if (base.endsWith('cinq')) {
      base = '${base}u';
    } else if (base.endsWith('neuf')) {
      base = '${base.substring(0, base.length - 1)}v';
    } else if (base.endsWith('e')) {
      base = base.substring(0, base.length - 1);
    }
    return '${base}ième';
  }
}

class SpeechTextSpan {
  const SpeechTextSpan(
    this.sourceStart,
    this.sourceEnd,
    this.speechStart,
    this.speechEnd,
    this.replaced,
  );
  final int sourceStart, sourceEnd, speechStart, speechEnd;
  final bool replaced;
}

class SourceTextRange {
  const SourceTextRange(this.start, this.end);
  final int start, end;
}

class NormalizedFrenchText {
  NormalizedFrenchText._(this.source, this.speech, List<SpeechTextSpan> spans)
    : spans = List.unmodifiable(spans);
  final String source, speech;
  final List<SpeechTextSpan> spans;

  /// A partial spoken replacement maps to its entire source expression.
  /// These are text coordinates, not word timestamps or playback progress.
  SourceTextRange sourceRange(int start, int end) {
    bool boundary(int offset) =>
        offset >= 0 &&
        offset <= speech.length &&
        !(offset > 0 &&
            offset < speech.length &&
            speech.codeUnitAt(offset - 1) >= 0xd800 &&
            speech.codeUnitAt(offset - 1) <= 0xdbff &&
            speech.codeUnitAt(offset) >= 0xdc00 &&
            speech.codeUnitAt(offset) <= 0xdfff);
    if (start >= end || !boundary(start) || !boundary(end)) {
      throw ArgumentError('Invalid UTF-16 speech range');
    }
    final first = spans.firstWhere((s) => s.speechEnd > start);
    final last = spans.lastWhere((s) => s.speechStart < end);
    return SourceTextRange(
      first.replaced
          ? first.sourceStart
          : first.sourceStart + start - first.speechStart,
      last.replaced
          ? last.sourceEnd
          : last.sourceStart + end - last.speechStart,
    );
  }
}
