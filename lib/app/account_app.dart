import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import '../features/session/session_view.dart';
import '../l10n/l10n.dart';
import 'account_runtime.dart';
import 'bplayer_app.dart';
import 'player_theme.dart';
import '../core/preferences.dart';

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
        theme: playerTheme(AppPalette.spotify, Brightness.light),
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
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: SessionView(
                      session: runtime.session,
                      loginOnly: true,
                    ),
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
