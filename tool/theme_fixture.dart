import 'dart:io';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/app/player_theme.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/player/car_player_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:flutter/material.dart';
import 'artwork_fixture.dart';
import 'native_capture.dart';

/// Opt-in native visual fixture. Never included in the production entry point.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final palette =
      Platform.environment['BPLAYER_FIXTURE_PALETTE'] ??
      const String.fromEnvironment('BPLAYER_FIXTURE_PALETTE');
  final locale =
      Platform.environment['BPLAYER_FIXTURE_LOCALE'] ??
      const String.fromEnvironment(
        'BPLAYER_FIXTURE_LOCALE',
        defaultValue: 'en',
      );
  final surface =
      Platform.environment['BPLAYER_FIXTURE_SURFACE'] ??
      const String.fromEnvironment(
        'BPLAYER_FIXTURE_SURFACE',
        defaultValue: 'player',
      );
  final dark =
      Platform.environment['BPLAYER_FIXTURE_DARK'] == 'true' ||
      const bool.fromEnvironment('BPLAYER_FIXTURE_DARK');
  final scale =
      double.tryParse(
        Platform.environment['BPLAYER_FIXTURE_TEXT_SCALE'] ?? '1',
      ) ??
      1;
  final fixture = await createArtworkFixture(
    surface: switch (surface) {
      'queue' || 'branding' => surface,
      _ => 'player',
    },
    locale: locale,
    dark: dark,
  );
  final services = fixture.services;
  await services.settings.setAppearance(
    palette: palette == 'bilibili' ? AppPalette.bilibili : AppPalette.spotify,
    brightness: dark ? AppBrightness.dark : AppBrightness.light,
  );
  if (Platform.environment['BPLAYER_FIXTURE_PLAY'] == 'true') {
    await services.player.startAlbum(
      services.library.albums.firstWhere((album) => !album.isLike),
    );
  }
  runApp(
    NativeCapture(
      child: ArtworkScope(
        provider: fixture.artwork,
        child: _Fixture(
          services: services,
          surface: surface,
          textScale: scale.clamp(1, 2),
        ),
      ),
    ),
  );
}

class _Fixture extends StatefulWidget {
  const _Fixture({
    required this.services,
    required this.surface,
    required this.textScale,
  });
  final AppServices services;
  final String surface;
  final double textScale;
  @override
  State<_Fixture> createState() => _FixtureState();
}

class _FixtureState extends State<_Fixture> {
  bool exited = false;
  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQueryData.fromView(
      View.of(context),
    ).copyWith(textScaler: TextScaler.linear(widget.textScale)),
    child: _surface(),
  );

  Widget _surface() {
    if (widget.surface == 'car' && !exited) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: playerTheme(widget.services.settings.palette, Brightness.light),
        darkTheme: playerTheme(
          widget.services.settings.palette,
          Brightness.dark,
        ),
        highContrastTheme: playerTheme(
          widget.services.settings.palette,
          Brightness.light,
          highContrast: true,
        ),
        highContrastDarkTheme: playerTheme(
          widget.services.settings.palette,
          Brightness.dark,
          highContrast: true,
        ),
        themeMode: widget.services.settings.themeMode,
        locale: widget.services.settings.locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CarPlayerView(
          player: widget.services.player,
          onExit: () => setState(() => exited = true),
        ),
      );
    }
    return BPlayerApp(
      services: widget.services,
      initialDestination: switch (widget.surface) {
        'settings' || 'account' || 'branding' => AppDestination.settings,
        'mini' => AppDestination.library,
        'queue' => AppDestination.queue,
        _ => AppDestination.player,
      },
    );
  }
}
