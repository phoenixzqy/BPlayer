import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import '../features/session/session_view.dart';
import '../l10n/l10n.dart';
import '../shared/widgets/tide_surface.dart';
import 'account_runtime.dart';
import 'bplayer_app.dart';
import 'player_theme.dart';

class AccountApp extends StatefulWidget {
  const AccountApp({super.key, required this.runtime});
  final AccountRuntime runtime;

  @override
  State<AccountApp> createState() => _AccountAppState();
}

class _AccountAppState extends State<AccountApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.runtime.start());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.runtime.session.maintain());
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await widget.runtime.close();
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime,
    builder: (context, _) {
      final runtime = widget.runtime;
      final services = runtime.services;
      if (services != null) {
        return BPlayerApp(key: ObjectKey(services), services: services);
      }
      // Replace the entire Navigator, including dialogs and pushed routes.
      return MaterialApp(
        key: const ValueKey('account-gate'),
        // No account is open, so no account-scoped language preference exists.
        // Resolve the platform locale against the supported list, which falls
        // back to English when the platform locale is unsupported.
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        debugShowCheckedModeBanner: false,
        theme: playerTheme(Brightness.light),
        darkTheme: playerTheme(Brightness.dark),
        highContrastTheme: playerTheme(Brightness.light, highContrast: true),
        highContrastDarkTheme: playerTheme(Brightness.dark, highContrast: true),
        home: Scaffold(
          body: SafeArea(
            child: Builder(
              builder: (context) {
                if (runtime.failed) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(context.l10n.startupFailed),
                        FilledButton(
                          onPressed: runtime.retry,
                          child: Text(context.l10n.accountRetry),
                        ),
                      ],
                    ),
                  );
                }
                if (runtime.loading) {
                  return const Center(child: CircularProgressIndicator());
                }
                return _AccountLayout(
                  session: SessionView(
                    session: runtime.session,
                    loginOnly: true,
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );
}

class _AccountLayout extends StatelessWidget {
  const _AccountLayout({required this.session});

  final Widget session;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 600;
      final welcome = TideTitle(
        context.l10n.tagline,
        subtitle: context.l10n.librarySubtitle,
      );
      return Padding(
        padding: compact
            ? const EdgeInsets.symmetric(vertical: 16)
            : const EdgeInsets.all(16),
        child: constraints.maxWidth >= 840
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 3, child: welcome),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: TidePanel(child: session)),
                ],
              )
            : Column(
                children: [
                  if (constraints.maxHeight >= 550) ...[
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 16 : 0,
                      ),
                      child: welcome,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Expanded(
                    child: TidePanel(framed: !compact, child: session),
                  ),
                ],
              ),
      );
    },
  );
}
