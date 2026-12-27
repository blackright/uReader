import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/app_error.dart';
import 'model_installer.dart';
import 'model_removal_service.dart';

class ModelSetupScreen extends StatefulWidget {
  const ModelSetupScreen({
    super.key,
    required this.installer,
    required this.removal,
    this.onPreview,
    this.onOpenLexicon,
  });
  final ModelInstaller installer;
  final ModelRemovalService removal;
  final VoidCallback? onPreview;
  final VoidCallback? onOpenLexicon;
  @override
  State<ModelSetupScreen> createState() => _ModelSetupScreenState();
}

class _ModelSetupScreenState extends State<ModelSetupScreen> {
  bool _removing = false;
  String? _message;
  final _actionFocus = FocusNode();
  @override
  void initState() {
    super.initState();
    unawaited(widget.installer.refresh());
  }

  @override
  void dispose() {
    _actionFocus.dispose();
    super.dispose();
  }

  Future<bool> _confirm(String title, String description) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(description)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continuer'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> _download() async {
    final catalog = widget.installer.catalog;
    final sizeMb = (catalog.totalBytes / 1000000).toStringAsFixed(1);
    if (!await _confirm(
      'Télécharger ${catalog.voiceDisplayName} ?',
      'La voix française ($sizeMb Mo) sera téléchargée depuis Hugging Face, vérifiée par SHA-256 et enregistrée dans le stockage privé pour une écoute 100 % hors ligne. ${catalog.licenseSummary}',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _message = null);
    await widget.installer.download();
    if (mounted) _actionFocus.requestFocus();
  }

  Future<void> _install() async {
    final catalog = widget.installer.catalog;
    if (!await _confirm(
      catalog.developmentPreview
          ? 'Installer ${catalog.voiceDisplayName} ?'
          : 'Installer la voix française ?',
      'La voix permet une écoute hors ligne. Choisissez le dossier local contenant les ${catalog.bundle.files.length} fichiers validés. ${catalog.totalBytes} octets seront copiés dans le stockage privé ; le dossier source sera conservé. Aucun téléchargement réseau. ${catalog.licenseSummary}',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _message = null);
    await widget.installer.install();
    if (mounted) _actionFocus.requestFocus();
  }

  Future<void> _remove() async {
    if (!await _confirm(
      'Supprimer la voix installée ?',
      'La lecture sera arrêtée et les fichiers privés de la voix ainsi que son cache audio seront supprimés. Le dossier source et les textes resteront disponibles.',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _removing = true;
      _message = null;
    });
    try {
      await widget.removal.remove(widget.installer.catalog.bundle);
      await widget.installer.refresh();
      if (mounted) {
        setState(
          () => _message = 'Voix supprimée. Les textes restent disponibles.',
        );
      }
    } catch (failure) {
      if (mounted) {
        setState(
          () => _message =
              (failure is AppError
                      ? failure
                      : const AppError(ErrorCode.storageUnavailable))
                  .message,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _removing = false);
        _actionFocus.requestFocus();
      }
    }
  }

  Future<void> _notices() async {
    final text = await rootBundle.loadString(
      widget.installer.catalog.developmentPreview
          ? 'assets/models/KOKORO_NOTICES.txt'
          : 'assets/models/THIRD_PARTY_NOTICES.txt',
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Licences et attribution'),
        content: SingleChildScrollView(child: SelectableText(text)),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              showLicensePage(
                context: this.context,
                applicationName: 'uReader',
              );
            },
            child: const Text('Licences des dépendances'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.installer,
    builder: (context, _) {
      final installer = widget.installer;
      final busy =
          installer.busy ||
          _removing ||
          installer.state == ModelSetupState.checking;
      final status = switch (installer.state) {
        ModelSetupState.absent => 'Voix non installée',
        ModelSetupState.checking => 'Vérification de la voix…',
        ModelSetupState.choosing => 'Choisissez un dossier local',
        ModelSetupState.copying => 'Copie des fichiers…',
        ModelSetupState.verifying => 'Vérification des fichiers…',
        ModelSetupState.publishing => 'Activation de la voix…',
        ModelSetupState.ready => 'Voix française prête',
        ModelSetupState.error =>
          installer.error?.message ?? 'Préparation interrompue.',
      };
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Semantics(
            header: true,
            child: Text(
              'Préparation de la voix',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const Text(
            'Une voix française pour écouter sans réseau. Aucune installation ni lecture automatique.',
          ),
          Text('Voix : ${installer.catalog.voiceDisplayName}'),
          Text(
            'Taille : ${(installer.catalog.totalBytes / 1000000).toStringAsFixed(1)} Mo (${installer.catalog.bundle.files.length} fichiers). Prévoir aussi de la place pour les fichiers temporaires et le cache audio.',
          ),
          Text(
            'Espace libre requis : ${(installer.catalog.requiredInstallationBytes / 1000000).toStringAsFixed(1)} Mo, voix et fichiers temporaires compris.',
          ),
          Text(
            installer.catalog.developmentPreview
                ? 'Voix de développement : qualification complémentaire en cours.'
                : installer.catalog.demonstrated
                ? 'Français vérifié sur la configuration de référence.'
                : 'Compatibilité française déclarée, écoute Android non démontrée.',
          ),
          Semantics(liveRegion: true, child: Text(_message ?? status)),
          if (installer.busy) ...[
            LinearProgressIndicator(
              value: installer.state == ModelSetupState.copying
                  ? installer.copiedBytes / installer.catalog.totalBytes
                  : null,
              semanticsLabel: 'Progression de la préparation',
            ),
            Text(
              '${installer.copiedBytes} octets copiés sur ${installer.catalog.totalBytes}',
            ),
          ],
          if (installer.state != ModelSetupState.ready) ...[
            if (installer.catalog.canDownload) ...[
              FilledButton(
                focusNode: _actionFocus,
                onPressed: busy || !installer.catalog.demonstrated
                    ? null
                    : _download,
                child: Text(
                  installer.state == ModelSetupState.error
                      ? 'Réessayer le téléchargement'
                      : 'Télécharger la voix (${(installer.catalog.totalBytes / 1000000).toStringAsFixed(1)} Mo)',
                ),
              ),
              OutlinedButton(
                onPressed: busy || !installer.catalog.demonstrated
                    ? null
                    : _install,
                child: const Text('Installer depuis un dossier'),
              ),
            ] else
              FilledButton(
                focusNode: _actionFocus,
                onPressed: busy || !installer.catalog.demonstrated
                    ? null
                    : _install,
                child: Text(
                  installer.state == ModelSetupState.error
                      ? 'Réessayer'
                      : 'Installer depuis un dossier',
                ),
              ),
          ],
          if (installer.busy && installer.state != ModelSetupState.publishing)
            OutlinedButton(
              onPressed: () => unawaited(installer.cancel()),
              child: const Text('Annuler la préparation'),
            ),
          if (installer.state == ModelSetupState.ready &&
              widget.onPreview != null) ...[
            FilledButton(
              focusNode: _actionFocus,
              onPressed: busy ? null : widget.onPreview,
              child: const Text('Ouvrir la préécoute'),
            ),
            const Text(
              'Choisissez un texte d’essai, puis lancez l’écoute avec les commandes du lecteur.',
            ),
          ],
          if (widget.onOpenLexicon != null)
            OutlinedButton(
              onPressed: busy ? null : widget.onOpenLexicon,
              child: const Text('Lexique de prononciation'),
            ),
          OutlinedButton(
            onPressed: busy || !installer.resourcesPresent ? null : _remove,
            child: const Text('Supprimer la voix'),
          ),
          TextButton(
            onPressed: _notices,
            child: const Text('Licences et attribution'),
          ),
          const Text(
            'Conservez les noms des fichiers du bundle. Un fichier manquant, altéré ou incomplet empêche l’activation. En cas d’échec, les textes restent consultables ; vérifiez le dossier et l’espace libre.',
          ),
        ],
      );
    },
  );
}
