import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype/domain/books.dart';
import 'package:prototype/domain/pronunciation_lexicon.dart';
import 'package:prototype/features/model_setup/pronunciation_lexicon_screen.dart';
import 'package:prototype/infrastructure/files/pronunciation_lexicon_store.dart';

class _MemoryLexiconStore extends PronunciationLexiconStore {
  _MemoryLexiconStore() : super(File('/dev/null'));

  PronunciationLexicon _state = PronunciationLexicon.empty;

  @override
  PronunciationLexicon get lexicon => _state;

  @override
  List<PronunciationRule> get rules => _state.rules;

  @override
  Future<void> load() async {
    notifyListeners();
  }

  @override
  Future<void> upsert(PronunciationRule rule) async {
    _state = PronunciationLexicon([
      for (final existing in _state.rules)
        if (existing.id != rule.id) existing,
      rule,
    ]);
    notifyListeners();
  }

  @override
  Future<void> setEnabled(String id, bool enabled) async {
    _state = PronunciationLexicon([
      for (final existing in _state.rules)
        if (existing.id == id) existing.copyWith(enabled: enabled) else existing,
    ]);
    notifyListeners();
  }

  @override
  Future<void> remove(String id) async {
    _state = PronunciationLexicon([
      for (final existing in _state.rules)
        if (existing.id != id) existing,
    ]);
    notifyListeners();
  }
}

Book _sampleBook(String id, String title) => Book(
  key: ContentKey(ContentKind.book, id, 1),
  title: title,
  authors: const ['Auteur'],
  languages: const ['fr'],
);

void main() {
  late _MemoryLexiconStore store;

  setUp(() {
    store = _MemoryLexiconStore();
  });

  tearDown(() {
    store.dispose();
  });

  testWidgets('displays empty state and creates a global rule with preview', (
    tester,
  ) async {
    final previewed = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: PronunciationLexiconScreen(
          store: store,
          books: [_sampleBook('b1', 'Arsène Lupin')],
          onPreviewText: (text) async => previewed.add(text),
        ),
      ),
    );

    expect(find.textContaining('Aucune règle de prononciation'), findsOneWidget);

    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();

    // Validation error on empty fields
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(
      find.text('Renseignez un mot et une prononciation valides.'),
      findsOneWidget,
    );

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Arsène');
    await tester.enterText(fields.at(1), 'Ar-sène');

    await tester.tap(find.text('Aperçu audio'));
    await tester.pumpAndSettle();
    expect(previewed, ['Ar-sène']);

    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(store.rules.length, 1);
    expect(find.text('Arsène → Ar-sène'), findsOneWidget);
    expect(find.text('Global'), findsOneWidget);
  });

  testWidgets('edits, toggles, deletes, and undoes deletion of a rule', (
    tester,
  ) async {
    await store.upsert(
      PronunciationRule(
        id: 'r1',
        source: 'SNCF',
        replacement: 'ès èn cé èf',
        bookId: 'b1',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: PronunciationLexiconScreen(
          store: store,
          books: [_sampleBook('b1', 'Le Train')],
        ),
      ),
    );

    expect(find.text('SNCF → ès èn cé èf'), findsOneWidget);
    expect(find.text('Le Train'), findsOneWidget);

    // Toggle disabled
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(store.rules.single.enabled, isFalse);

    // Edit rule
    await tester.tap(find.text('SNCF → ès èn cé èf'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), 'esse enne cé effe');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(find.text('SNCF → esse enne cé effe'), findsOneWidget);

    // Delete rule and undo via SnackBar
    await tester.tap(find.byTooltip('Supprimer'));
    await tester.pumpAndSettle();
    expect(store.rules, isEmpty);
    expect(find.text('Règle « SNCF » supprimée.'), findsOneWidget);

    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(store.rules.length, 1);
    expect(find.text('SNCF → esse enne cé effe'), findsOneWidget);
  });
}
