import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/tide_surface.dart';
import 'diagnostics_controller.dart';

class DiagnosticsView extends StatefulWidget {
  const DiagnosticsView({super.key, required this.controller});
  final DiagnosticsController controller;
  @override
  State<DiagnosticsView> createState() => _DiagnosticsViewState();
}

class _DiagnosticsViewState extends State<DiagnosticsView> {
  @override
  void initState() {
    super.initState();
    widget.controller.refresh();
  }

  Future<void> _copy(bool path) async {
    final success = await (path
        ? widget.controller.copyPath()
        : widget.controller.copyReport());
    if (success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            path
                ? context.l10n.diagnosticsPathCopied
                : context.l10n.diagnosticsCopied,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.diagnosticsHeading)),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final controller = widget.controller;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(context.l10n.diagnosticsHelp),
                  const SizedBox(height: 16),
                  if (controller.busy) const LinearProgressIndicator(),
                  if (controller.error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        context.message(controller.error!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (!controller.busy && controller.report?.empty == true)
                    Text(context.l10n.diagnosticsEmpty),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton.icon(
                        key: const ValueKey('copy-diagnostics'),
                        onPressed: controller.busy ? null : () => _copy(false),
                        icon: const Icon(Icons.copy_outlined),
                        label: Text(context.l10n.diagnosticsCopy),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('copy-diagnostics-path'),
                        onPressed: controller.busy ? null : () => _copy(true),
                        icon: const Icon(Icons.folder_copy_outlined),
                        label: Text(context.l10n.diagnosticsCopyPath),
                      ),
                      TextButton.icon(
                        onPressed: controller.busy ? null : controller.refresh,
                        icon: const Icon(Icons.refresh),
                        label: Text(context.l10n.diagnosticsRefresh),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n.diagnosticsPath,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    controller.path,
                    key: const ValueKey('diagnostics-path'),
                  ),
                  const SizedBox(height: 12),
                  Text(context.l10n.diagnosticsPrivacy),
                  const Divider(height: 32),
                  if (controller.report != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      context.l10n.diagnosticsPreview,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 12),
                    TidePanel(
                      radius: 16,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(
                          controller.preview,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontFamily: 'monospace'),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
