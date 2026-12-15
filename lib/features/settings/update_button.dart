import 'package:flutter/material.dart';

import '../../core/app_update.dart';
import '../../l10n/l10n.dart';

class UpdateButton extends StatefulWidget {
  const UpdateButton({super.key, required this.service});
  final UpdateService service;
  @override
  State<UpdateButton> createState() => _UpdateButtonState();
}

enum _Phase { idle, checking, installing, current, installed, failed }

class _UpdateButtonState extends State<UpdateButton>
    with AutomaticKeepAliveClientMixin {
  _Phase phase = _Phase.idle;
  @override
  bool get wantKeepAlive => true;

  Future<void> _check() async {
    setState(() => phase = _Phase.checking);
    try {
      final service = widget.service;
      final release = await service.check();
      if (!mounted) return;
      if (release == null) {
        setState(() => phase = _Phase.current);
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) {
          final strings = context.l10n;
          return AlertDialog(
            title: Text(strings.updateAvailable(release.version)),
            content: Text(
              service.portableInstall
                  ? strings.updateNotice
                  : strings.updateManual,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(strings.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  service.portableInstall
                      ? strings.installUpdate
                      : strings.updateDownloads,
                ),
              ),
            ],
          );
        },
      );
      if (!mounted) return;
      if (confirmed != true) {
        setState(() => phase = _Phase.idle);
        return;
      }
      setState(() => phase = _Phase.installing);
      await service.install(release);
      if (mounted) {
        setState(
          () =>
              phase = service.portableInstall ? _Phase.installed : _Phase.idle,
        );
      }
    } catch (_) {
      if (mounted) setState(() => phase = _Phase.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final strings = context.l10n;
    final busy = phase == _Phase.checking || phase == _Phase.installing;
    final message = switch (phase) {
      _Phase.idle => null,
      _Phase.checking => strings.checkingUpdates,
      _Phase.installing => strings.installingUpdate,
      _Phase.current => strings.latestInstalled,
      _Phase.installed => strings.updateInstalled,
      _Phase.failed => strings.updateFailed,
    };
    return ListTile(
      leading: const Icon(Icons.system_update_alt),
      title: Text(strings.checkUpdates),
      subtitle: message == null
          ? null
          : Semantics(liveRegion: true, child: Text(message)),
      onTap: busy ? null : _check,
    );
  }
}
