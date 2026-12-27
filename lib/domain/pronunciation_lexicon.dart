import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A single user-defined pronunciation override for speech preparation.
/// Never alters the displayed book text.
class PronunciationRule {
  PronunciationRule({
    required this.id,
    required this.source,
    required this.replacement,
    this.bookId,
    this.enabled = true,
    this.caseSensitive = false,
  }) {
    validate(source: source, replacement: replacement, id: id);
  }

  static const int maxSourceLength = 64;
  static const int maxReplacementLength = 128;
  static const int maxRules = 200;

  final String id;
  final String source;
  final String replacement;
  final String? bookId;
  final bool enabled;
  final bool caseSensitive;

  bool get isGlobal => bookId == null;

  static final _controlChars = RegExp(r'[\x00-\x1f\x7f]');

  static void validate({
    required String id,
    required String source,
    required String replacement,
  }) {
    if (id.trim().isEmpty || id.length > 64) {
      throw ArgumentError('Invalid pronunciation rule id');
    }
    if (source.trim().isEmpty ||
        source.length > maxSourceLength ||
        _controlChars.hasMatch(source)) {
      throw ArgumentError('Invalid pronunciation rule source');
    }
    if (replacement.trim().isEmpty ||
        replacement.length > maxReplacementLength ||
        _controlChars.hasMatch(replacement)) {
      throw ArgumentError('Invalid pronunciation rule replacement');
    }
  }

  PronunciationRule copyWith({
    String? source,
    String? replacement,
    String? bookId,
    bool clearBookId = false,
    bool? enabled,
    bool? caseSensitive,
  }) => PronunciationRule(
    id: id,
    source: source ?? this.source,
    replacement: replacement ?? this.replacement,
    bookId: clearBookId ? null : (bookId ?? this.bookId),
    enabled: enabled ?? this.enabled,
    caseSensitive: caseSensitive ?? this.caseSensitive,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'source': source,
    'replacement': replacement,
    if (bookId != null) 'bookId': bookId,
    'enabled': enabled,
    'caseSensitive': caseSensitive,
  };

  factory PronunciationRule.fromJson(Map<String, Object?> json) =>
      PronunciationRule(
        id: json['id'] as String,
        source: json['source'] as String,
        replacement: json['replacement'] as String,
        bookId: json['bookId'] as String?,
        enabled: json['enabled'] as bool? ?? true,
        caseSensitive: json['caseSensitive'] as bool? ?? false,
      );
}

class LexiconMatch {
  const LexiconMatch(this.start, this.end, this.replacement);
  final int start;
  final int end;
  final String replacement;
}

/// Deterministic, regex-safe pronunciation lexicon for speech preparation.
class PronunciationLexicon {
  PronunciationLexicon(
    Iterable<PronunciationRule> rules, {
    this.includeBuiltIns = false,
  }) : rules = List.unmodifiable(rules) {
    if (this.rules.length > PronunciationRule.maxRules) {
      throw ArgumentError('Pronunciation lexicon exceeds maximum rule count');
    }
  }

  static const empty = _EmptyPronunciationLexicon();

  /// Conservative built-in French pronunciation fixes for common eSpeak NG quirks.
  /// Always lower priority than any user-defined rule (global or per-book).
  static final List<PronunciationRule> builtInFrenchRules = List.unmodifiable([
    PronunciationRule(
      id: 'builtin-weekend',
      source: 'week-end',
      replacement: 'ouik-ènde',
    ),
    PronunciationRule(
      id: 'builtin-shampooing',
      source: 'shampooing',
      replacement: 'champouin',
    ),
    PronunciationRule(
      id: 'builtin-oignon',
      source: 'oignon',
      replacement: 'ognon',
    ),
    PronunciationRule(
      id: 'builtin-oignons',
      source: 'oignons',
      replacement: 'ognons',
    ),
  ]);

  final List<PronunciationRule> rules;
  final bool includeBuiltIns;

  bool get isEmpty => rules.isEmpty && !includeBuiltIns;

  /// Active rules applicable to [bookId], ordered by deterministic priority:
  /// 1. Book-specific user rules before global user rules before built-in rules
  /// 2. Longer source text before shorter source text
  /// 3. Case-sensitive before case-insensitive
  /// 4. Lexicographical source then id tie-breaker
  List<PronunciationRule> effectiveRules({String? bookId}) {
    final userActive = rules
        .where(
          (r) =>
              r.enabled &&
              (r.bookId == null || (bookId != null && r.bookId == bookId)),
        )
        .toList();
    final combined = [
      ...userActive,
      if (includeBuiltIns) ...builtInFrenchRules,
    ];
    int tier(PronunciationRule r) {
      if (r.id.startsWith('builtin-')) return 2;
      return r.bookId != null ? 0 : 1;
    }

    combined.sort((a, b) {
      final scopeDiff = tier(a).compareTo(tier(b));
      if (scopeDiff != 0) return scopeDiff;
      final lenDiff = b.source.length.compareTo(a.source.length);
      if (lenDiff != 0) return lenDiff;
      if (a.caseSensitive != b.caseSensitive) {
        return a.caseSensitive ? -1 : 1;
      }
      final srcDiff = a.source.compareTo(b.source);
      if (srcDiff != 0) return srcDiff;
      return a.id.compareTo(b.id);
    });
    return List.unmodifiable(combined);
  }

  /// Deterministic cache identity for the effective active rules of [bookId].
  /// Returns null when no active rules apply so cache keys remain unchanged.
  String? versionDigest({String? bookId}) {
    final active = effectiveRules(bookId: bookId);
    if (active.isEmpty) return null;
    final payload = [
      'lexicon-v1',
      for (final r in active)
        [r.bookId ?? '', r.source, r.replacement, r.caseSensitive],
    ];
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  }

  static final _wordChar = RegExp(r'[\p{L}\p{N}_]', unicode: true);

  /// Finds non-overlapping, word-boundary-safe matches in [text].
  /// Uses literal substring comparison (no user-supplied RegExp) to avoid ReDoS.
  List<LexiconMatch> findMatches(String text, {String? bookId}) {
    final active = effectiveRules(bookId: bookId);
    if (active.isEmpty || text.isEmpty) return const [];

    final lowerText = text.toLowerCase();
    final matches = <LexiconMatch>[];
    var cursor = 0;

    while (cursor < text.length) {
      LexiconMatch? best;
      for (final rule in active) {
        final needle = rule.caseSensitive
            ? rule.source
            : rule.source.toLowerCase();
        final haystack = rule.caseSensitive ? text : lowerText;
        if (cursor + needle.length > haystack.length) continue;
        if (!haystack.startsWith(needle, cursor)) continue;
        if (!_hasSafeBoundaries(text, cursor, cursor + needle.length)) continue;
        best = LexiconMatch(cursor, cursor + needle.length, rule.replacement);
        break;
      }
      if (best != null) {
        matches.add(best);
        cursor = best.end;
      } else {
        cursor++;
      }
    }
    return List.unmodifiable(matches);
  }

  static bool _hasSafeBoundaries(String text, int start, int end) {
    final startsWithWord = _wordChar.hasMatch(text.substring(start, start + 1));
    final endsWithWord = _wordChar.hasMatch(text.substring(end - 1, end));
    if (startsWithWord && start > 0) {
      if (_wordChar.hasMatch(text.substring(start - 1, start))) return false;
    }
    if (endsWithWord && end < text.length) {
      if (_wordChar.hasMatch(text.substring(end, end + 1))) return false;
    }
    return true;
  }
}

class _EmptyPronunciationLexicon implements PronunciationLexicon {
  const _EmptyPronunciationLexicon();

  @override
  List<PronunciationRule> get rules => const [];

  @override
  bool get includeBuiltIns => false;

  @override
  bool get isEmpty => true;

  @override
  List<PronunciationRule> effectiveRules({String? bookId}) => const [];

  @override
  String? versionDigest({String? bookId}) => null;

  @override
  List<LexiconMatch> findMatches(String text, {String? bookId}) => const [];
}
