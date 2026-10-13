import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/preferences.dart';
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
    this.loginOnly = false,
  });
  final SessionController session;
  final SettingsController? settings;
  final BackupController? backup;
  final bool loginOnly;
  final DiagnosticsController? diagnostics;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            const BrandMark(variant: BrandVariant.stacked, width: 92),
            const SizedBox(width: 16),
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
                DropdownButtonFormField<AppPalette>(
                  key: ValueKey(settings!.palette),
                  initialValue: settings!.palette,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l10n.themePalette,
                  ),
                  items: [
                    for (final palette in AppPalette.values)
                      DropdownMenuItem(
                        value: palette,
                        child: Text(
                          palette == AppPalette.spotify
                              ? context.l10n.themeSpotify
                              : context.l10n.themeBilibili,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: settings!.saving
                      ? null
                      : (value) => perform(
                          context,
                          () => settings!.setAppearance(palette: value),
                        ),
                ),
                const SizedBox(height: 16),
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
                        }),
                      ),
                  ],
                  onChanged: settings!.saving
                      ? null
                      : (value) => perform(
                          context,
                          () => settings!.setAppearance(brightness: value),
                        ),
                ),
                const SizedBox(height: 12),
                Text(context.l10n.themeNotice),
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
                const SizedBox(height: 12),
                Text(
                  session.statusMessage == null
                      ? context.l10n.loginHelp
                      : context.message(session.statusMessage!),
                ),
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
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: () => perform(context, session.begin),
                      icon: const Icon(Icons.qr_code),
                      label: Text(context.l10n.newQr),
                    ),
                    OutlinedButton(
                      onPressed: () => perform(context, session.restore),
                      child: Text(context.l10n.checkSession),
                    ),
                    if (!loginOnly)
                      TextButton(
                        onPressed: () => perform(context, session.logout),
                        child: Text(context.l10n.logout),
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
