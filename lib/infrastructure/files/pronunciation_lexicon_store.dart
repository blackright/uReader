import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../domain/pronunciation_lexicon.dart';

/// Persists user pronunciation rules in a private JSON file.
class PronunciationLexiconStore extends ChangeNotifier {
  PronunciationLexiconStore(this._file);

  final File _file;
  PronunciationLexicon _lexicon = PronunciationLexicon(
    const [],
    includeBuiltIns: true,
  );

  PronunciationLexicon get lexicon => _lexicon;
  List<PronunciationRule> get rules => _lexicon.rules;

  Future<void> load() async {
    if (!await _file.exists()) {
      _lexicon = PronunciationLexicon(const [], includeBuiltIns: true);
      notifyListeners();
      return;
    }
    try {
      final raw = jsonDecode(await _file.readAsString()) as List<Object?>;
      final loaded = [
        for (final item in raw)
          PronunciationRule.fromJson(
            (item as Map).cast<String, Object?>(),
          ),
      ];
      _lexicon = PronunciationLexicon(loaded, includeBuiltIns: true);
    } catch (_) {
      _lexicon = PronunciationLexicon(const [], includeBuiltIns: true);
    }
    notifyListeners();
  }

  Future<void> upsert(PronunciationRule rule) async {
    final next = [
      for (final existing in _lexicon.rules)
        if (existing.id != rule.id) existing,
      rule,
    ];
    await _save(PronunciationLexicon(next, includeBuiltIns: true));
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final next = [
      for (final existing in _lexicon.rules)
        if (existing.id == id) existing.copyWith(enabled: enabled) else existing,
    ];
    await _save(PronunciationLexicon(next, includeBuiltIns: true));
  }

  Future<void> remove(String id) async {
    final next = [
      for (final existing in _lexicon.rules)
        if (existing.id != id) existing,
    ];
    await _save(PronunciationLexicon(next, includeBuiltIns: true));
  }

  Future<void> _save(PronunciationLexicon updated) async {
    await _file.parent.create(recursive: true);
    final temp = File('${_file.path}.tmp');
    final encoded = jsonEncode([
      for (final r in updated.rules) r.toJson(),
    ]);
    await temp.writeAsString(encoded, flush: true);
    await temp.rename(_file.path);
    _lexicon = updated;
    notifyListeners();
  }
}
