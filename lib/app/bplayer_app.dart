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
import '../features/player/player_queue.dart';
import '../features/session/session_view.dart';
import '../shared/widgets/common.dart';
import '../shared/widgets/content_width.dart';
import '../shared/widgets/brand_mark.dart';
import '../shared/widgets/tide_navigation_rail.dart';
import '../shared/widgets/tide_surface.dart';
import '../l10n/l10n.dart';
import 'services.dart';
import 'player_theme.dart';

enum AppDestination {
  discover,
  library,
  offline,
  history,
  settings,
  player,
  queue,
}

const browsingDestinations = [
  AppDestination.library,
  AppDestination.discover,
  AppDestination.offline,
  AppDestination.history,
  AppDestination.settings,
];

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
      theme: playerTheme(Brightness.light),
      darkTheme: playerTheme(Brightness.dark),
      highContrastTheme: playerTheme(Brightness.light, highContrast: true),
      highContrastDarkTheme: playerTheme(Brightness.dark, highContrast: true),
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
  AppDestination section = AppDestination.library;
  final List<AppDestination> _browseHistory = [];
  final _discoveryKey = GlobalKey<DiscoveryHubState>();
  bool _libraryOpenedFromImport = false;
  bool playerVisible = false;
  bool queueVisible = false;
  bool carMode = false;
  bool _carAudioPending = false;
  int _carAudioRequest = 0;
  late int _downloadEnqueueRevision;
  final _playerViewKey = GlobalKey();
  IconData icon(AppDestination destination) => switch (destination) {
    AppDestination.discover => Icons.explore_outlined,
    AppDestination.library => Icons.library_music_outlined,
    AppDestination.offline => Icons.offline_pin_outlined,
    AppDestination.history => Icons.history,
    AppDestination.settings => Icons.settings_outlined,
    AppDestination.player => Icons.headphones,
    AppDestination.queue => Icons.queue_music,
  };

  String label(BuildContext context, AppDestination destination) =>
      switch (destination) {
        AppDestination.discover => context.l10n.discover,
        AppDestination.library => context.l10n.library,
        AppDestination.offline => context.l10n.offline,
        AppDestination.history => context.l10n.history,
        AppDestination.settings => context.l10n.settings,
        AppDestination.player => context.l10n.nowPlaying,
        AppDestination.queue => context.l10n.queueHeading,
      };
  @override
  void initState() {
    super.initState();
    queueVisible = widget.initialDestination == AppDestination.queue;
    playerVisible =
        queueVisible || widget.initialDestination == AppDestination.player;
    section = playerVisible
        ? AppDestination.library
        : widget.initialDestination;
    _browseHistory.add(section);
    _downloadEnqueueRevision = widget.services.downloads.enqueueRevision;
    widget.services.downloads.addListener(_showDownloadStarted);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.services.maintainSessions());
      if (mounted && widget.services.backup?.startupRestoreFailed == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.backupRestoreFailed),
            duration: const Duration(seconds: 15),
            action: SnackBarAction(
              label: context.l10n.settings,
              onPressed: () => navigate(AppDestination.settings),
            ),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    widget.services.downloads.removeListener(_showDownloadStarted);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _showDownloadStarted() {
    final downloads = widget.services.downloads;
    if (downloads.enqueueRevision == _downloadEnqueueRevision || !mounted) {
      return;
    }
    _downloadEnqueueRevision = downloads.enqueueRevision;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      AutoDismissActionSnackBar(
        content: Text(
          context.l10n.downloadStarted(downloads.lastEnqueuedCount),
        ),
        actionLabel: context.l10n.viewOffline,
        onAction: () => navigate(AppDestination.offline),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.services.maintainSessions());
    }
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

  void navigate(AppDestination value) {
    setState(() {
      if (section != value) {
        _browseHistory.add(value);
        if (_browseHistory.length > 50) _browseHistory.removeAt(0);
      }
      section = value;
      playerVisible = false;
      queueVisible = false;
    });
  }

  void _openImportedAlbum() {
    setState(() {
      if (section != AppDestination.library) {
        _browseHistory.add(AppDestination.library);
        if (_browseHistory.length > 50) _browseHistory.removeAt(0);
      }
      section = AppDestination.library;
      playerVisible = false;
      queueVisible = false;
      _libraryOpenedFromImport = true;
    });
  }

  void _albumOpened() => setState(() => _libraryOpenedFromImport = false);

  bool get _canBrowseBack =>
      _browseHistory.length > 1 ||
      (section == AppDestination.discover &&
          (_discoveryKey.currentState?.canGoBack ?? false)) ||
      (section == AppDestination.library &&
          widget.services.library.selected != null);

  void _browseBack() {
    if (section == AppDestination.discover &&
        (_discoveryKey.currentState?.canGoBack ?? false)) {
      _discoveryKey.currentState!.goBack();
      setState(() {});
      return;
    }
    if (section == AppDestination.library &&
        widget.services.library.selected != null) {
      if (!_libraryOpenedFromImport) {
        widget.services.library.select(null);
        setState(() {});
        return;
      }
      _libraryOpenedFromImport = false;
    }
    if (_browseHistory.length <= 1) return;
    setState(() {
      _browseHistory.removeLast();
      section = _browseHistory.last;
    });
  }

  void _back() {
    if (queueVisible || playerVisible) {
      closePlaybackPage();
    } else {
      _browseBack();
    }
  }

  void openQueue() => setState(() {
    playerVisible = true;
    queueVisible = true;
  });

  void closePlaybackPage() => setState(() {
    if (queueVisible) {
      queueVisible = false;
    } else {
      playerVisible = false;
    }
  });

  Future<void> changeCarMode(bool enabled) async {
    setState(() => carMode = enabled);
    if (!enabled) return;
    final request = ++_carAudioRequest;
    setState(() => _carAudioPending = true);
    await perform(context, () async {
      try {
        await widget.services.player.setMediaMode(MediaMode.audio);
      } finally {
        if (mounted && request == _carAudioRequest) {
          setState(() => _carAudioPending = false);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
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
                  busy: _carAudioPending,
                  onExit: () => changeCarMode(false),
                ),
              );
            }
            final compact = constraints.maxWidth < 600;
            final expanded = constraints.maxWidth >= 1040;
            final immersive = queueVisible || (playerVisible && !expanded);
            final workspaceWidth = expanded && !immersive
                ? constraints.maxWidth.clamp(0.0, 1632.0)
                : constraints.maxWidth;
            final workspaceInset = (constraints.maxWidth - workspaceWidth) / 2;
            final playerRailWidth = (workspaceWidth * 0.24).clamp(350.0, 480.0);
            final listeningFirst =
                expanded &&
                section == AppDestination.library &&
                services.library.selected == null;
            final playerPane = SizedBox(
              key: const ValueKey('listening-pane'),
              width: listeningFirst
                  ? (workspaceWidth * .44).clamp(440.0, 640.0)
                  : playerRailWidth,
              child: TidePanel(
                child: PlayerView(
                  key: _playerViewKey,
                  library: services.library,
                  allowVideo: !_carAudioPending,
                  player: services.player,
                  onQueue: openQueue,
                  showcase: listeningFirst,
                ),
              ),
            );
            final contents = <Widget>[
              LibraryView(
                library: services.library,
                player: services.player,
                downloads: services.downloads,
                onDiscover: () => navigate(AppDestination.discover),
                onAlbumOpened: _albumOpened,
                onBackFromAlbum: _browseBack,
              ),
              DiscoveryHub(
                key: _discoveryKey,
                active:
                    section == AppDestination.discover &&
                    !playerVisible &&
                    !immersive,
                discovery: services.discovery,
                library: services.library,
                player: services.player,
                onImported: _openImportedAlbum,
                onAccount: () => navigate(AppDestination.settings),
                onNavigationChanged: () {
                  if (mounted) setState(() {});
                },
                following: services.following,
              ),
              DownloadView(
                downloads: services.downloads,
                active:
                    section == AppDestination.offline &&
                    !playerVisible &&
                    !immersive,
                library: services.library,
                cache: services.cache,
                player: services.player,
              ),
              HistoryView(history: services.history),
              SessionView(
                session: services.session,
                settings: services.settings,
                backup: services.backup,
                diagnostics: services.diagnostics,
              ),
            ];
            return PopScope(
              canPop: !playerVisible && !queueVisible && !_canBrowseBack,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) _back();
              },
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: workspaceInset),
                  child: Scaffold(
                    appBar: AppBar(
                      flexibleSpace: compact || immersive
                          ? null
                          : const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 2.5,
                              ),
                              child: TidePanel(
                                key: ValueKey('desktop-header-panel'),
                                radius: 18,
                                child: SizedBox.expand(),
                              ),
                            ),
                      titleSpacing: compact ? 16 : 32,
                      actionsPadding: EdgeInsetsDirectional.only(
                        end: compact || immersive ? 16 : 32,
                      ),
                      title: playerVisible
                          ? Text(
                              queueVisible
                                  ? context.l10n.queueHeading
                                  : context.l10n.nowPlaying,
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const ExcludeSemantics(
                                  child: BrandMark(width: 32),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    context.l10n.appTitle,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                      leading: playerVisible
                          ? IconButton(
                              tooltip: queueVisible
                                  ? context.l10n.backToPlayer
                                  : context.l10n.closePlayer,
                              onPressed: closePlaybackPage,
                              icon: Icon(
                                queueVisible
                                    ? Icons.arrow_back
                                    : Icons.keyboard_arrow_down,
                              ),
                            )
                          : null,
                      actions: [
                        if (!queueVisible)
                          IconButton(
                            key: const ValueKey('open-queue-toolbar'),
                            tooltip: context.l10n.openQueue,
                            onPressed: openQueue,
                            icon: const Icon(Icons.queue_music),
                          ),
                        IconButton(
                          tooltip: context.l10n.carModeEnter,
                          onPressed: () => changeCarMode(true),
                          icon: const Icon(Icons.directions_car_outlined),
                        ),
                        if (expanded && !immersive)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 8),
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
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          compact ? 10 : 16,
                          8,
                          compact ? 10 : 16,
                          8,
                        ),
                        child: Row(
                          children: [
                            if (!compact && !immersive) ...[
                              TidePanel(
                                radius: 18,
                                child: TideNavigationRail(
                                  selectedIndex: browsingDestinations.indexOf(
                                    section,
                                  ),
                                  onDestinationSelected: (index) =>
                                      navigate(browsingDestinations[index]),
                                  destinations: [
                                    for (final destination
                                        in browsingDestinations)
                                      NavigationRailDestination(
                                        icon: Icon(icon(destination)),
                                        label: Text(
                                          label(context, destination),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                            ],
                            if (listeningFirst && !queueVisible) ...[
                              playerPane,
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              key: const ValueKey('main-content'),
                              child: ContentWidth(
                                maxWidth: expanded && !immersive
                                    ? double.infinity
                                    : 1000,
                                child: Column(
                                  children: [
                                    Expanded(
                                      child: TidePanel(
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Visibility(
                                              visible: !immersive,
                                              maintainState: true,
                                              child: IndexedStack(
                                                index: browsingDestinations
                                                    .indexOf(section),
                                                children: contents,
                                              ),
                                            ),
                                            if (queueVisible)
                                              ListenableBuilder(
                                                listenable: services.player,
                                                builder: (context, _) =>
                                                    PlayerQueue(
                                                      tracks:
                                                          services.player.queue,
                                                      currentIndex:
                                                          services.player.index,
                                                      enabled: !services
                                                          .player
                                                          .loading,
                                                      onSelect: (index) =>
                                                          perform(
                                                            context,
                                                            () => services
                                                                .player
                                                                .selectChapter(
                                                                  index,
                                                                ),
                                                          ),
                                                    ),
                                              )
                                            else if (playerVisible && !expanded)
                                              PlayerView(
                                                key: _playerViewKey,
                                                library: services.library,
                                                allowVideo: !_carAudioPending,
                                                player: services.player,
                                                onQueue: openQueue,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (!expanded && !playerVisible)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: MiniPlayer(
                                          library: services.library,
                                          player: services.player,
                                          onExpand: () => setState(
                                            () => playerVisible = true,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (expanded &&
                                !listeningFirst &&
                                !queueVisible) ...[
                              const SizedBox(width: 12),
                              playerPane,
                            ],
                          ],
                        ),
                      ),
                    ),
                    bottomNavigationBar: compact && !immersive
                        ? SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                              child: TidePanel(
                                radius: 18,
                                child: NavigationBar(
                                  selectedIndex: browsingDestinations.indexOf(
                                    section,
                                  ),
                                  onDestinationSelected: (index) =>
                                      navigate(browsingDestinations[index]),
                                  destinations: [
                                    for (final destination
                                        in browsingDestinations)
                                      NavigationDestination(
                                        icon: Icon(icon(destination)),
                                        label: label(context, destination),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
