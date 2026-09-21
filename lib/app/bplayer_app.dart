import 'dart:async';
import 'dart:ui' show AppExitResponse;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/media.dart';
import '../features/discovery/discovery_hub.dart';
import '../features/downloads/download_view.dart';
import '../features/history/history_view.dart';
import '../features/library/library_view.dart';
import '../features/player/player_view.dart';
import '../features/player/car_player_view.dart';
import '../features/session/session_view.dart';
import '../shared/widgets/common.dart';
import '../shared/widgets/content_width.dart';
import '../l10n/l10n.dart';
import 'services.dart';
import 'player_theme.dart';

enum AppDestination { library, discover, offline, account, history, player }

class BPlayerApp extends StatelessWidget {
  const BPlayerApp({
    super.key,
    required this.services,
    this.initialDestination = AppDestination.library,
    this.themeMode,
  });
  final AppServices services;
  final AppDestination initialDestination;
  final ThemeMode? themeMode;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.settings,
    builder: (context, _) => MaterialApp(
      onGenerateTitle: (context) => context.l10n.appTitle,
      locale: services.settings.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      debugShowCheckedModeBanner: false,
      themeMode: themeMode ?? services.settings.themeMode,
      theme: playerTheme(services.settings.palette, Brightness.light),
      darkTheme: playerTheme(services.settings.palette, Brightness.dark),
      highContrastTheme: playerTheme(
        services.settings.palette,
        Brightness.light,
        highContrast: true,
      ),
      highContrastDarkTheme: playerTheme(
        services.settings.palette,
        Brightness.dark,
        highContrast: true,
      ),
      builder: (context, child) {
        final artwork = services.artwork;
        if (artwork == null || ArtworkScope.maybeOf(context) != null) {
          return child!;
        }
        return ArtworkScope(provider: artwork, child: child!);
      },
      home: AppShell(
        services: services,
        initialDestination: initialDestination,
      ),
    ),
  );
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.services,
    this.initialDestination = AppDestination.library,
  });
  final AppServices services;
  final AppDestination initialDestination;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int section = 0;
  bool playerVisible = false;
  bool carMode = false;
  static const icons = [
    Icons.library_music_outlined,
    Icons.explore_outlined,
    Icons.offline_pin_outlined,
    Icons.person_outline,
    Icons.history,
  ];
  @override
  void initState() {
    super.initState();
    playerVisible = widget.initialDestination == AppDestination.player;
    section = playerVisible ? 0 : widget.initialDestination.index;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.services.session.restore());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(widget.services.player.persist());
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await widget.services.close();
    return AppExitResponse.exit;
  }

  void navigate(int value) {
    setState(() {
      section = value;
      playerVisible = false;
    });
  }

  Future<void> changeCarMode(bool enabled) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(enabled ? context.l10n.carMode : context.l10n.carModeExit),
        content: SingleChildScrollView(
          child: Text(
            enabled
                ? context.l10n.carModeSafety
                : context.l10n.carModeParkFirst,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              enabled ? context.l10n.carModeReady : context.l10n.carModeExit,
            ),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      await perform(context, () async {
        if (enabled) await widget.services.player.setMediaMode(MediaMode.audio);
        if (mounted) setState(() => carMode = enabled);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    final labels = [
      context.l10n.library,
      context.l10n.discover,
      context.l10n.offline,
      context.l10n.account,
      context.l10n.history,
    ];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (FocusManager.instance.primaryFocus?.context?.widget
              is EditableText) {
            return;
          }
          perform(context, services.player.toggle);
        },
        const SingleActivator(
          LogicalKeyboardKey.arrowLeft,
          control: true,
        ): () =>
            perform(context, () => services.player.skip(-15)),
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          control: true,
        ): () =>
            perform(context, () => services.player.skip(15)),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (carMode) {
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) unawaited(changeCarMode(false));
                },
                child: CarPlayerView(
                  player: services.player,
                  onExit: () => changeCarMode(false),
                ),
              );
            }
            final compact = constraints.maxWidth < 600;
            final expanded = constraints.maxWidth >= 1040;
            final content = switch (section) {
              0 => LibraryView(
                library: services.library,
                player: services.player,
                downloads: services.downloads,
                onDiscover: () => navigate(1),
              ),
              1 => DiscoveryHub(
                discovery: services.discovery,
                library: services.library,
                onImported: () => navigate(0),
                onAccount: () => navigate(3),
                following: services.following,
              ),
              2 => DownloadView(
                downloads: services.downloads,
                cache: services.cache,
              ),
              4 => HistoryView(history: services.history),
              _ => SessionView(
                session: services.session,
                settings: services.settings,
              ),
            };
            return ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: ContentWidth(
                maxWidth: 1600,
                child: Scaffold(
                  appBar: AppBar(
                    title: Text(
                      playerVisible
                          ? context.l10n.nowPlaying
                          : context.l10n.appTitle,
                    ),
                    leading: playerVisible
                        ? IconButton(
                            tooltip: context.l10n.closePlayer,
                            onPressed: () =>
                                setState(() => playerVisible = false),
                            icon: const Icon(Icons.keyboard_arrow_down),
                          )
                        : null,
                    actions: [
                      IconButton(
                        tooltip: context.l10n.carModeEnter,
                        onPressed: () => changeCarMode(true),
                        icon: const Icon(Icons.directions_car_outlined),
                      ),
                      if (!compact)
                        Padding(
                          padding: const EdgeInsets.only(right: 20),
                          child: Center(
                            child: Text(
                              context.l10n.tagline,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ),
                    ],
                  ),
                  body: SafeArea(
                    child: Row(
                      children: [
                        if (!compact)
                          NavigationRail(
                            selectedIndex: section,
                            onDestinationSelected: navigate,
                            labelType: NavigationRailLabelType.all,
                            destinations: [
                              for (var i = 0; i < labels.length; i++)
                                NavigationRailDestination(
                                  icon: Icon(icons[i]),
                                  label: Text(labels[i]),
                                ),
                            ],
                          ),
                        if (!compact) const VerticalDivider(width: 1),
                        Expanded(
                          key: const ValueKey('main-content'),
                          child: ContentWidth(
                            child: Column(
                              children: [
                                Expanded(
                                  child: playerVisible && !expanded
                                      ? PlayerView(player: services.player)
                                      : content,
                                ),
                                if (!expanded && !playerVisible)
                                  MiniPlayer(
                                    player: services.player,
                                    onExpand: () =>
                                        setState(() => playerVisible = true),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (expanded) ...[
                          const VerticalDivider(width: 1),
                          SizedBox(
                            width: 350,
                            child: PlayerView(player: services.player),
                          ),
                        ],
                      ],
                    ),
                  ),
                  bottomNavigationBar: compact
                      ? NavigationBar(
                          selectedIndex: section,
                          onDestinationSelected: navigate,
                          destinations: [
                            for (var i = 0; i < labels.length; i++)
                              NavigationDestination(
                                icon: Icon(icons[i]),
                                label: labels[i],
                              ),
                          ],
                        )
                      : null,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
