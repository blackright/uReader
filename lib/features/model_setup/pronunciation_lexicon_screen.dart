import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/books.dart';
import '../../domain/pronunciation_lexicon.dart';
import '../../infrastructure/files/pronunciation_lexicon_store.dart';

/// Reusable dialog to create or edit a pronunciation rule (also usable from the reader).
Future<PronunciationRule?> showPronunciationRuleDialog(
  BuildContext context, {
  PronunciationRule? existing,
  String? initialSource,
  String? initialBookId,
  List<Book> books = const [],
  Future<void> Function(String text)? onPreviewText,
}) => showDialog<PronunciationRule>(
  context: context,
  builder: (_) => _PronunciationRuleDialog(
    existing: existing,
    initialSource: initialSource,
    initialBookId: initialBookId,
    books: books,
    onPreviewText: onPreviewText,
  ),
);

class _PronunciationRuleDialog extends StatefulWidget {
  const _PronunciationRuleDialog({
    this.existing,
    this.initialSource,
    this.initialBookId,
    required this.books,
    this.onPreviewText,
  });

  final PronunciationRule? existing;
  final String? initialSource;
  final String? initialBookId;
  final List<Book> books;
  final Future<void> Function(String text)? onPreviewText;

  @override
  State<_PronunciationRuleDialog> createState() =>
      _PronunciationRuleDialogState();
}

class _PronunciationRuleDialogState extends State<_PronunciationRuleDialog> {
  late final TextEditingController _sourceCtrl;
  late final TextEditingController _replacementCtrl;
  late bool _caseSensitive;
  String? _selectedBookId;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _sourceCtrl = TextEditingController(
      text: widget.existing?.source ?? widget.initialSource ?? '',
    );
    _replacementCtrl = TextEditingController(
      text: widget.existing?.replacement ?? '',
    );
    _caseSensitive = widget.existing?.caseSensitive ?? false;
    _selectedBookId = widget.existing?.bookId ?? widget.initialBookId;
  }

  @override
  void dispose() {
    _sourceCtrl.dispose();
    _replacementCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.existing == null
          ? 'Nouvelle règle de prononciation'
          : 'Modifier la règle',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _sourceCtrl,
            maxLength: PronunciationRule.maxSourceLength,
            decoration: const InputDecoration(
              labelText: 'Mot ou expression dans le livre',
              hintText: 'Ex. M., Arsène, SNCF',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _replacementCtrl,
            maxLength: PronunciationRule.maxReplacementLength,
            decoration: const InputDecoration(
              labelText: 'Prononciation souhaitée',
              hintText: 'Ex. monsieur, ar-sène, ès èn cé èf',
            ),
          ),
          if (widget.books.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue: _selectedBookId,
              decoration: const InputDecoration(labelText: 'Portée'),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Tous les livres (global)'),
                ),
                for (final book in widget.books)
                  DropdownMenuItem<String?>(
                    value: book.key.id,
                    child: Text(
                      book.title,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _selectedBookId = value),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Sensible à la casse'),
            value: _caseSensitive,
            onChanged: (v) => setState(() => _caseSensitive = v),
          ),
          if (widget.onPreviewText != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  final text = _replacementCtrl.text.trim();
                  if (text.isNotEmpty) {
                    unawaited(widget.onPreviewText!(text));
                  }
                },
                icon: const Icon(Icons.volume_up),
                label: const Text('Aperçu audio'),
              ),
            ),
          if (_errorText != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () {
          try {
            final rule = PronunciationRule(
              id:
                  widget.existing?.id ??
                  'rule-${DateTime.now().microsecondsSinceEpoch}',
              source: _sourceCtrl.text.trim(),
              replacement: _replacementCtrl.text.trim(),
              bookId: _selectedBookId,
              enabled: widget.existing?.enabled ?? true,
              caseSensitive: _caseSensitive,
            );
            Navigator.pop(context, rule);
          } on ArgumentError {
            setState(
              () => _errorText =
                  'Renseignez un mot et une prononciation valides.',
            );
          }
        },
        child: const Text('Enregistrer'),
      ),
    ],
  );
}

class PronunciationLexiconScreen extends StatefulWidget {
  const PronunciationLexiconScreen({
    super.key,
    required this.store,
    this.books = const [],
    this.onPreviewText,
  });

  final PronunciationLexiconStore store;
  final List<Book> books;
  final Future<void> Function(String text)? onPreviewText;

  @override
  State<PronunciationLexiconScreen> createState() =>
      _PronunciationLexiconScreenState();
}

class _PronunciationLexiconScreenState
    extends State<PronunciationLexiconScreen> {
  Future<void> _openEditor([PronunciationRule? existing]) async {
    final saved = await showPronunciationRuleDialog(
      context,
      existing: existing,
      books: widget.books,
      onPreviewText: widget.onPreviewText,
    );
    if (saved != null) {
      await widget.store.upsert(saved);
    }
  }

  Future<void> _deleteRule(PronunciationRule rule) async {
    await widget.store.remove(rule.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Règle « ${rule.source} » supprimée.'),
        action: SnackBarAction(
          label: 'Annuler',
          onPressed: () => unawaited(widget.store.upsert(rule)),
        ),
      ),
    );
  }

  String _scopeLabel(String? bookId) {
    if (bookId == null) return 'Global';
    for (final book in widget.books) {
      if (book.key.id == bookId) return book.title;
    }
    return 'Livre ($bookId)';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Lexique de prononciation')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => unawaited(_openEditor()),
      icon: const Icon(Icons.add),
      label: const Text('Ajouter'),
    ),
    body: AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final rules = widget.store.rules;
        if (rules.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Aucune règle de prononciation.\n\nAjoutez des corrections pour les noms propres ou abréviations sans modifier le texte affiché.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 88),
          itemCount: rules.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final rule = rules[index];
            return ListTile(
              title: Text('${rule.source} → ${rule.replacement}'),
              subtitle: Text(
                '${_scopeLabel(rule.bookId)}${rule.caseSensitive ? ' • Casse exacte' : ''}',
              ),
              leading: Switch(
                value: rule.enabled,
                onChanged: (v) =>
                    unawaited(widget.store.setEnabled(rule.id, v)),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.onPreviewText != null)
                    IconButton(
                      tooltip: 'Aperçu audio',
                      icon: const Icon(Icons.volume_up),
                      onPressed: () =>
                          unawaited(widget.onPreviewText!(rule.replacement)),
                    ),
                  IconButton(
                    tooltip: 'Supprimer',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => unawaited(_deleteRule(rule)),
                  ),
                ],
              ),
              onTap: () => unawaited(_openEditor(rule)),
            );
          },
        );
      },
    ),
  );
}
