import 'package:flutter/material.dart';

import '../../core/backup.dart';
import '../../l10n/l10n.dart';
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
    c.cancel();
    c.discardPreview();
    super.dispose();
  }

  String _provider(CloudDrive drive) => switch (drive) {
    CloudDrive.google => context.l10n.cloudGoogle,
    CloudDrive.oneDrive => context.l10n.cloudOneDrive,
    CloudDrive.baidu => context.l10n.cloudBaidu,
  };

  Future<void> _preview([CloudBackupFile? file]) async {
    await c.previewFile(file);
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

  Future<void> _createFolder() async {
    var input = '';
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.cloudNewFolder),
        content: TextField(
          onChanged: (value) => input = value,
          autofocus: true,
          maxLength: 100,
          decoration: InputDecoration(labelText: context.l10n.cloudFolderName),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input),
            child: Text(context.l10n.cloudCreate),
          ),
        ],
      ),
    );
    if (name != null && mounted) await c.createFolder(name);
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
                Text(context.l10n.backupHelp),
                const SizedBox(height: 12),
                Text(context.l10n.backupPrivacy),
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
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed: c.busy ? null : c.exportFile,
                      icon: const Icon(Icons.save_alt),
                      label: Text(context.l10n.backupExport),
                    ),
                    OutlinedButton.icon(
                      onPressed: c.busy || c.pendingRestore
                          ? null
                          : () => _preview(),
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
                const Divider(height: 36),
                Text(
                  context.l10n.cloudChooseProvider,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    for (final provider in c.providers)
                      ChoiceChip(
                        label: Text(_provider(provider.drive)),
                        selected: c.provider == provider,
                        onSelected: c.busy ? null : (_) => c.select(provider),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(context.l10n.cloudQuarkHelp),
                if (c.provider != null) ...[
                  const SizedBox(height: 12),
                  Text(switch (c.provider!.drive) {
                    CloudDrive.google => context.l10n.cloudGoogleHelp,
                    CloudDrive.oneDrive => context.l10n.cloudOneDriveHelp,
                    CloudDrive.baidu => context.l10n.cloudBaiduHelp,
                  }),
                  if (!c.provider!.configured)
                    Text(context.l10n.cloudNotConfigured),
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton(
                        onPressed: c.busy || !c.provider!.configured
                            ? null
                            : c.connect,
                        child: Text(
                          c.connected
                              ? context.l10n.cloudReconnect
                              : context.l10n.cloudConnect,
                        ),
                      ),
                      if (c.connected)
                        TextButton(
                          onPressed: c.busy ? null : c.disconnect,
                          child: Text(context.l10n.cloudDisconnect),
                        ),
                    ],
                  ),
                ],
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
                if (c.busy) ...[
                  const LinearProgressIndicator(),
                  if (c.canCancel)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: c.cancel,
                        child: Text(context.l10n.cancel),
                      ),
                    ),
                ],
                if (c.folder != null) ...[
                  const Divider(height: 32),
                  Text(
                    c.folderPath.isEmpty
                        ? context.l10n.cloudRoot
                        : c.folderPath,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: c.busy || !c.canGoUp ? null : c.up,
                        child: Text(context.l10n.cloudParentFolder),
                      ),
                      OutlinedButton(
                        onPressed: c.busy ? null : c.refresh,
                        child: Text(context.l10n.cloudRefresh),
                      ),
                      OutlinedButton(
                        onPressed: c.busy ? null : _createFolder,
                        child: Text(context.l10n.cloudNewFolder),
                      ),
                      OutlinedButton(
                        onPressed: c.busy ? null : c.useFolder,
                        child: Text(context.l10n.cloudUseFolder),
                      ),
                    ],
                  ),
                  if (c.destination != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      context.l10n.cloudDestination(
                        c.destination!.name.isEmpty
                            ? context.l10n.cloudRoot
                            : c.destination!.name,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        onPressed: c.busy ? null : c.upload,
                        icon: const Icon(Icons.cloud_upload_outlined),
                        label: Text(context.l10n.backupUpload),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (c.listing.folders.isEmpty && c.listing.backups.isEmpty)
                    Text(context.l10n.cloudEmpty),
                  // Only one bounded provider page (at most 100 items) is retained.
                  for (final folder in c.listing.folders)
                    ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(folder.name),
                      onTap: c.busy ? null : () => c.enter(folder),
                    ),
                  for (final backup in c.listing.backups)
                    ListTile(
                      leading: const Icon(Icons.restore),
                      title: Text(backup.name),
                      subtitle: Text(
                        context.l10n.backupFileSize(
                          backup.size / (1024 * 1024),
                        ),
                      ),
                      onTap: c.busy || c.pendingRestore
                          ? null
                          : () => _preview(backup),
                    ),
                  Wrap(
                    spacing: 12,
                    children: [
                      TextButton(
                        onPressed: c.busy || !c.canGoBack
                            ? null
                            : () => c.page(forward: false),
                        child: Text(context.l10n.previousPage),
                      ),
                      TextButton(
                        onPressed: c.busy || c.listing.nextPage == null
                            ? null
                            : () => c.page(forward: true),
                        child: Text(context.l10n.nextPage),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
