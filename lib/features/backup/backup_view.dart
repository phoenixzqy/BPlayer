import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../shared/widgets/tide_surface.dart';
import 'backup_controller.dart';

class BackupView extends StatefulWidget {
  const BackupView({super.key, required this.controller});
  final BackupController controller;

  @override
  State<BackupView> createState() => _BackupViewState();
}

class _BackupViewState extends State<BackupView> {
  BackupController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.load();
  }

  @override
  void dispose() {
    c.discardPreview();
    super.dispose();
  }

  Future<void> _preview() async {
    await c.previewFile();
    if (!mounted) {
      c.discardPreview();
      return;
    }
    if (c.preview == null) return;
    final preview = c.preview!;
    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.backupRestoreTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.backupSummary(preview.albums, preview.chapters),
              ),
              const SizedBox(height: 12),
              Text(
                MaterialLocalizations.of(
                  context,
                ).formatFullDate(preview.createdAt.toLocal()),
              ),
              const SizedBox(height: 12),
              Text(context.l10n.backupRestoreWarning),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.backupScheduleRestore),
          ),
        ],
      ),
    );
    if (apply == true && mounted) {
      await c.restore();
    } else {
      c.discardPreview();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: Text(context.l10n.backupHeading)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (c.pendingRestore)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.l10n.backupStaged),
                          TextButton(
                            onPressed: c.busy ? null : c.cancelRestore,
                            child: Text(context.l10n.backupCancelRestore),
                          ),
                        ],
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: c.busy ? null : c.exportFile,
                      icon: const Icon(Icons.save_alt),
                      label: Text(context.l10n.backupExport),
                    ),
                    OutlinedButton.icon(
                      onPressed: c.busy || c.pendingRestore ? null : _preview,
                      icon: const Icon(Icons.upload_file),
                      label: Text(context.l10n.backupImport),
                    ),
                    TextButton(
                      onPressed: c.busy
                          ? null
                          : () => c.exportFile(rollback: true),
                      child: Text(context.l10n.backupRecoveryExport),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(context.l10n.backupHelp),
                const SizedBox(height: 12),
                Text(context.l10n.backupFileHelp),
                const SizedBox(height: 12),
                TideNotice(context.l10n.backupPrivacy),
                if (c.message != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        context.message(c.message!),
                        style: TextStyle(
                          color: c.failed
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                    ),
                  ),
                if (c.busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
