import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/preferences.dart';
import '../../core/app_update.dart';
import '../settings/update_button.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/brand_mark.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_controller.dart';
import 'session_controller.dart';
import '../diagnostics/diagnostics_controller.dart';
import '../diagnostics/diagnostics_view.dart';
import '../backup/backup_controller.dart';
import '../backup/backup_view.dart';

class SessionView extends StatelessWidget {
  const SessionView({
    super.key,
    required this.session,
    this.settings,
    this.backup,
    this.diagnostics,
    this.updates,
    this.loginOnly = false,
  });
  final SessionController session;
  final SettingsController? settings;
  final BackupController? backup;
  final bool loginOnly;
  final DiagnosticsController? diagnostics;
  final UpdateService? updates;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            if (loginOnly) ...[
              const BrandMark(variant: BrandVariant.lockup, width: 108),
              const SizedBox(width: 16),
            ],
            Expanded(
              child: Text(
                loginOnly
                    ? context.l10n.accountLoginHeading
                    : context.l10n.settingsHeading,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (!loginOnly && updates != null) UpdateButton(service: updates!),
        if (diagnostics != null && !loginOnly) ...[
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: Text(context.l10n.diagnosticsHeading),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DiagnosticsView(controller: diagnostics!),
              ),
            ),
          ),
          const Divider(height: 24),
        ],
        if (backup != null) ...[
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: Text(context.l10n.backupHeading),
            subtitle: backup!.startupRestoreFailed
                ? Text(context.l10n.backupRestoreFailed)
                : null,
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BackupView(controller: backup!),
              ),
            ),
          ),
          const Divider(height: 24),
        ],
        if (settings != null) ...[
          Text(
            context.l10n.language,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Text(context.l10n.languageHelp),
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: settings!,
            builder: (context, _) => DropdownButtonFormField<String>(
              key: ValueKey(settings!.locale.languageCode),
              initialValue: settings!.locale.languageCode,
              decoration: InputDecoration(labelText: context.l10n.language),
              items: [
                DropdownMenuItem(
                  value: 'en',
                  child: Text(context.l10n.english),
                ),
                DropdownMenuItem(
                  value: 'zh',
                  child: Text(context.l10n.chinese),
                ),
              ],
              onChanged: settings!.saving
                  ? null
                  : (value) {
                      if (value != null) {
                        perform(context, () => settings!.setLanguage(value));
                      }
                    },
            ),
          ),
          const Divider(height: 36),
          ListenableBuilder(
            listenable: settings!,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.l10n.themeHeading,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AppBrightness>(
                  key: ValueKey(settings!.brightness),
                  initialValue: settings!.brightness,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l10n.themeBrightness,
                  ),
                  items: [
                    for (final brightness in AppBrightness.values)
                      DropdownMenuItem(
                        value: brightness,
                        child: Text(switch (brightness) {
                          AppBrightness.system => context.l10n.themeSystem,
                          AppBrightness.light => context.l10n.themeLight,
                          AppBrightness.dark => context.l10n.themeDark,
                          AppBrightness.sunsetTide =>
                            context.l10n.themeSunsetTide,
                        }),
                      ),
                  ],
                  onChanged: settings!.saving
                      ? null
                      : (value) {
                          if (value != null) {
                            perform(
                              context,
                              () => settings!.setBrightness(value),
                            );
                          }
                        },
                ),
                const SizedBox(height: 24),
                DropdownButtonFormField<MediaLayout>(
                  key: ValueKey(settings!.mediaLayout),
                  initialValue: settings!.mediaLayout,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l10n.mediaLayout,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: MediaLayout.wideList,
                      child: Text(context.l10n.mediaLayoutWideList),
                    ),
                    DropdownMenuItem(
                      value: MediaLayout.gallery,
                      child: Text(context.l10n.mediaLayoutGallery),
                    ),
                  ],
                  onChanged: settings!.saving
                      ? null
                      : (value) {
                          if (value != null) {
                            perform(
                              context,
                              () => settings!.setMediaLayout(value),
                            );
                          }
                        },
                ),
                const SizedBox(height: 24),
                Text(
                  context.l10n.carMode,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(context.l10n.carModeSafety),
              ],
            ),
          ),
          const Divider(height: 36),
        ],
        Text(context.l10n.optionalAccount),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.shield_outlined),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        context.l10n.bilibiliState(
                          context.loginState(session.state),
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                if (session.statusMessage case final message?) ...[
                  const SizedBox(height: 12),
                  Text(context.message(message)),
                ] else if (!session.signedIn) ...[
                  const SizedBox(height: 12),
                  Text(context.l10n.loginHelp),
                ],
                if (session.qrUrl != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Semantics(
                        label: context.l10n.loginQr,
                        child: Container(
                          color: Colors.white,
                          padding: const EdgeInsets.all(10),
                          child: QrImageView(data: session.qrUrl!, size: 200),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => perform(context, session.begin),
                    icon: const Icon(Icons.qr_code),
                    label: Text(context.l10n.newQr),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => perform(context, session.restore),
                        child: Text(
                          context.l10n.checkSession,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    if (!loginOnly)
                      Expanded(
                        child: TextButton(
                          onPressed: () => perform(context, session.logout),
                          child: Text(
                            context.l10n.logout,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(context.l10n.credentialNotice),
        const SizedBox(height: 16),
        Text(context.l10n.renewalNotice),
        const Divider(height: 36),
        Text(
          context.l10n.prototypeBoundaries,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Text(context.l10n.prototypeNotice),
      ],
    ),
  );
}
